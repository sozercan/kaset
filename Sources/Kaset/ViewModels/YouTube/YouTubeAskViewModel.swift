import Foundation
import Observation

@MainActor
@Observable
final class YouTubeAskViewModel {
    enum Activity: Equatable {
        case idle
        case preparing
        case sending
    }

    struct Announcement: Equatable {
        enum Kind: Equatable {
            case responseReady
            case newChatReady
        }

        let kind: Kind
        var id = UUID()
    }

    private enum Phase {
        case unavailable
        case offered(YouTubeAskBootstrap)
        indirect case preparing(from: Phase)
        case ready(YouTubeAskConversation, error: YouTubeAskPresentationError? = nil)
        case sending(YouTubeAskConversation)
        case ended([YouTubeAskMessage], error: YouTubeAskPresentationError)

        var conversation: YouTubeAskConversation? {
            switch self {
            case let .ready(conversation, _), let .sending(conversation): conversation
            case let .preparing(previous): previous.conversation
            case .unavailable, .offered, .ended: nil
            }
        }

        var messages: [YouTubeAskMessage] {
            switch self {
            case let .ended(messages, _): messages
            case let .preparing(previous): previous.messages
            case .unavailable, .offered, .ready, .sending: self.conversation?.messages ?? []
            }
        }

        var hasEnded: Bool {
            switch self {
            case .ended: true
            case let .preparing(previous): previous.hasEnded
            case .unavailable, .offered, .ready, .sending: false
            }
        }

        func failingToRestart(_ error: YouTubeAskPresentationError, endsConversation: Bool) -> Phase {
            guard let conversation = self.conversation, !endsConversation else { return .ended(self.messages, error: error) }
            return .ready(conversation, error: error)
        }
    }

    let videoID: String
    let client: any YouTubeClientProtocol
    private var phase = Phase.unavailable
    private(set) var isExpanded = false
    private(set) var accessibilityAnnouncement: Announcement?
    var inputText = ""
    @ObservationIgnored private var requestTask: Task<Void, Never>?

    init(videoID: String, client: any YouTubeClientProtocol) {
        self.videoID = videoID
        self.client = client
    }

    var isAvailable: Bool {
        if case .unavailable = self.phase {
            return false
        }
        return true
    }

    var activity: Activity {
        switch self.phase {
        case .preparing: .preparing
        case .sending: .sending
        case .unavailable, .offered, .ready, .ended: .idle
        }
    }

    var presentationError: YouTubeAskPresentationError? {
        switch self.phase {
        case let .ready(_, error): error
        case let .ended(_, error): error
        case .unavailable, .offered, .preparing, .sending: nil
        }
    }

    var messages: [YouTubeAskMessage] {
        self.phase.messages
    }

    var suggestions: [YouTubeAskSuggestion] {
        self.phase.conversation?.suggestions ?? []
    }

    var isBusy: Bool {
        self.activity != .idle
    }

    var hasStarted: Bool {
        self.messages.contains { $0.role == .user }
    }

    var canStartNewChat: Bool {
        self.hasStarted || self.phase.hasEnded
    }

    var acceptsFreeTextInput: Bool {
        guard case let .ready(conversation, _) = self.phase else { return false }
        return conversation.canSubmitFreeText
    }

    var canSubmitInput: Bool {
        self.acceptsFreeTextInput && YouTubeAskConversation.isValidInput(self.inputText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func seed(_ bootstrap: YouTubeAskBootstrap?) {
        self.cancelAndDiscard()
        self.phase = bootstrap.map(Phase.offered) ?? .unavailable
    }

    func cancelAndDiscard() {
        self.requestTask?.cancel()
        self.requestTask = nil
        (self.phase, self.isExpanded, self.accessibilityAnnouncement, self.inputText) = (.unavailable, false, nil, "")
    }

    func toggleExpanded() {
        self.setExpanded(!self.isExpanded)
    }

    func setExpanded(_ expanded: Bool) {
        guard self.isAvailable else { return }
        self.isExpanded = expanded
        guard expanded, case let .offered(bootstrap) = self.phase else { return }
        self.run(.preparing(from: self.phase)) {
            try await self.client.loadAskConversation(from: bootstrap)
        } onFailure: { error in
            .ended([], error: Self.presentation(error, preparing: true))
        }
    }

    func selectSuggestion(id: UUID) {
        guard let pending = self.beginTurn({ $0.appendingUserTurn(for: id) }) else { return }
        self.send(pending) { try await self.client.continueAskConversation(pending, selecting: id) }
    }

    func submitInput(playerOffsetMilliseconds: Int64) {
        guard let pending = self.beginTurn({ $0.appendingUserTurn(text: self.inputText) }), let text = pending.messages.last?.text else { return }
        self.send(pending) {
            try await self.client.continueAskConversation(pending, submitting: text, playerOffsetMilliseconds: playerOffsetMilliseconds)
        }
    }

    func startNewChat() {
        guard self.canStartNewChat, !self.isBusy else { return }
        let previous = self.phase
        self.run(.preparing(from: previous), announcing: .newChatReady) {
            guard let bootstrap = try await self.client.getWatchPage(videoId: self.videoID).askBootstrap else {
                throw YouTubeAskClientError.unavailable
            }
            return try await self.client.loadAskConversation(from: bootstrap)
        } onFailure: { error in
            previous.failingToRestart(Self.presentation(error, preparing: true), endsConversation: Self.invalidatesSession(error))
        }
    }

    private func beginTurn(_ append: (YouTubeAskConversation) -> YouTubeAskConversation?) -> YouTubeAskConversation? {
        guard case let .ready(conversation, _) = self.phase, let pending = append(conversation) else { return nil }
        self.inputText = ""
        return pending
    }

    private func send(_ pending: YouTubeAskConversation, _ work: @escaping @MainActor () async throws -> YouTubeAskConversation) {
        self.run(.sending(pending), announcing: .responseReady, work) { error in
            .ended(pending.messages, error: Self.presentation(error, preparing: false))
        }
    }

    private func run(
        _ phase: Phase,
        announcing announcement: Announcement.Kind? = nil,
        _ work: @escaping @MainActor () async throws -> YouTubeAskConversation,
        onFailure: @escaping @MainActor (any Error) -> Phase
    ) {
        self.requestTask?.cancel()
        self.phase = phase
        self.requestTask = Task {
            do {
                let conversation = try await work()
                guard !Task.isCancelled else { return }
                self.phase = .ready(conversation)
                if announcement == .newChatReady {
                    self.inputText = ""
                }
                self.accessibilityAnnouncement = announcement.map { Announcement(kind: $0) } ?? self.accessibilityAnnouncement
            } catch {
                guard !Task.isCancelled else { return }
                self.phase = onFailure(error is CancellationError ? YouTubeAskClientError.sessionChanged : error)
            }
            self.requestTask = nil
        }
    }

    private static func presentation(_ error: any Error, preparing: Bool) -> YouTubeAskPresentationError {
        if self.isAuthentication(error) {
            return .authentication
        }
        if error as? YouTubeAskClientError == .rateLimited {
            return .rateLimited
        }
        return preparing ? .preparation : .restartRequired
    }

    private static func invalidatesSession(_ error: any Error) -> Bool {
        self.isAuthentication(error) || error as? YouTubeAskClientError == .sessionChanged
    }

    private static func isAuthentication(_ error: any Error) -> Bool {
        switch error {
        case YouTubeAskClientError.authenticationRequired, YTMusicError.authExpired, YTMusicError.notAuthenticated: true
        default: false
        }
    }
}
