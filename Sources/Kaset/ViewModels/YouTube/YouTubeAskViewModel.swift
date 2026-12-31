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

    let videoID: String
    let client: any YouTubeClientProtocol
    private(set) var isAvailable = false
    private(set) var isExpanded = false
    private(set) var activity: Activity = .idle
    private(set) var conversation: YouTubeAskConversation?
    private(set) var presentationError: YouTubeAskPresentationError?
    private(set) var requiresNewChat = false
    private(set) var accessibilityAnnouncement: Announcement?
    var inputText = ""
    private var bootstrap: YouTubeAskBootstrap?
    @ObservationIgnored private var requestTask: Task<Void, Never>?

    init(videoID: String, client: any YouTubeClientProtocol) {
        self.videoID = videoID
        self.client = client
    }

    var messages: [YouTubeAskMessage] {
        self.conversation?.messages ?? []
    }

    var suggestions: [YouTubeAskSuggestion] {
        self.conversation?.suggestions ?? []
    }

    var isBusy: Bool {
        self.activity != .idle
    }

    var hasStarted: Bool {
        self.conversation?.hasStarted == true
    }

    var canStartNewChat: Bool {
        self.isAvailable && (self.hasStarted || self.requiresNewChat)
    }

    var acceptsFreeTextInput: Bool {
        !self.isBusy && !self.requiresNewChat && self.conversation?.canSubmitFreeText == true
    }

    var canSubmitInput: Bool {
        self.acceptsFreeTextInput && YouTubeAskConversation.isValidInput(self.inputText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func seed(_ bootstrap: YouTubeAskBootstrap?) {
        self.cancelAndDiscard()
        self.bootstrap = bootstrap
        self.isAvailable = bootstrap != nil
    }

    func cancelAndDiscard() {
        self.requestTask?.cancel()
        self.requestTask = nil
        (self.bootstrap, self.conversation, self.presentationError, self.accessibilityAnnouncement) = (nil, nil, nil, nil)
        (self.isAvailable, self.isExpanded, self.requiresNewChat, self.activity, self.inputText) = (false, false, false, .idle, "")
    }

    func toggleExpanded() {
        self.setExpanded(!self.isExpanded)
    }

    func setExpanded(_ expanded: Bool) {
        guard self.isAvailable else { return }
        self.isExpanded = expanded
        guard expanded, self.conversation == nil, !self.isBusy, let bootstrap = self.bootstrap else { return }
        self.run(.preparing) {
            try await self.client.loadAskConversation(from: bootstrap)
        } onSuccess: { conversation in
            self.bootstrap = nil
            self.conversation = conversation
        } onFailure: { error in
            (self.bootstrap, self.conversation, self.requiresNewChat) = (nil, nil, true)
            self.presentationError = Self.presentation(error, preparing: true)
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
        self.run(.preparing) {
            guard let bootstrap = try await self.client.getWatchPage(videoId: self.videoID).askBootstrap else {
                throw YouTubeAskClientError.unavailable
            }
            return try await self.client.loadAskConversation(from: bootstrap)
        } onSuccess: { conversation in
            (self.bootstrap, self.conversation, self.isAvailable, self.inputText) = (nil, conversation, true, "")
            self.accessibilityAnnouncement = Announcement(kind: .newChatReady)
        } onFailure: { error in
            if Self.invalidatesSession(error) {
                (self.bootstrap, self.requiresNewChat) = (nil, true)
                self.conversation = self.conversation?.discardingOpaqueState()
            }
            self.presentationError = Self.presentation(error, preparing: true)
        }
    }

    private func beginTurn(_ append: (YouTubeAskConversation) -> YouTubeAskConversation?) -> YouTubeAskConversation? {
        guard !self.isBusy, !self.requiresNewChat, let pending = self.conversation.flatMap(append) else { return nil }
        self.inputText = ""
        self.conversation = pending
        return pending
    }

    private func send(_ pending: YouTubeAskConversation, _ work: @escaping @MainActor () async throws -> YouTubeAskConversation) {
        self.run(.sending, work) { conversation in
            self.conversation = conversation
            self.accessibilityAnnouncement = Announcement(kind: .responseReady)
        } onFailure: { error in
            (self.bootstrap, self.requiresNewChat) = (nil, true)
            self.conversation = pending.discardingOpaqueState()
            self.presentationError = Self.presentation(error, preparing: false)
        }
    }

    private func run(
        _ activity: Activity,
        _ work: @escaping @MainActor () async throws -> YouTubeAskConversation,
        onSuccess: @escaping @MainActor (YouTubeAskConversation) -> Void,
        onFailure: @escaping @MainActor (any Error) -> Void
    ) {
        self.requestTask?.cancel()
        self.presentationError = nil
        self.activity = activity
        self.requestTask = Task {
            do {
                let conversation = try await work()
                guard !Task.isCancelled else { return }
                self.requiresNewChat = false
                onSuccess(conversation)
            } catch {
                guard !Task.isCancelled else { return }
                onFailure(error is CancellationError ? YouTubeAskClientError.sessionChanged : error)
            }
            self.activity = .idle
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
