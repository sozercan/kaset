import Foundation
import YouTubeAskCore

protocol YouTubeAskRedacted: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {}

extension YouTubeAskRedacted {
    var description: String {
        "<redacted \(type(of: self))>"
    }

    var debugDescription: String {
        self.description
    }

    var customMirror: Mirror {
        Mirror(reflecting: self.description)
    }
}

struct YouTubeAskAccountBinding: Equatable, Sendable, YouTubeAskRedacted {
    fileprivate let scopeID: String

    init(scopeID: String) {
        self.scopeID = scopeID
    }
}

struct YouTubeAskBinding: Equatable, Sendable, YouTubeAskRedacted {
    let videoID: String
    let authenticationGeneration: UInt64
    let account: YouTubeAskAccountBinding
    let session: UUID
}

struct YouTubeAskSuggestion: Identifiable, Sendable {
    let id: UUID
    let text: String
}

struct YouTubeAskMessage: Identifiable, Sendable {
    enum Role: Sendable {
        case user
        case assistant
    }

    var id = UUID()
    let role: Role
    let text: String
    var wasTruncated = false
}

struct YouTubeAskConversation: Identifiable, Sendable, YouTubeAskRedacted {
    private enum Pending: Equatable {
        case none
        case suggestion(UUID)
        case freeText(String)
    }

    let id: UUID
    let revision: Int
    let messages: [YouTubeAskMessage]
    let suggestions: [YouTubeAskSuggestion]
    let binding: YouTubeAskBinding?
    private let commands: [UUID: YouTubeAskOpaqueCommand]
    private let freeTextCommand: YouTubeAskOpaqueCommand?
    private let pending: Pending

    var hasStarted: Bool {
        self.messages.contains { $0.role == .user }
    }

    var hasFreeTextCommand: Bool {
        self.freeTextCommand != nil
    }

    var canSubmitFreeText: Bool {
        self.binding != nil && self.freeTextCommand != nil && self.pending == .none
    }

    init(
        id: UUID = UUID(),
        revision: Int = 0,
        messages: [YouTubeAskMessage] = [],
        suggestions: [YouTubeAskParsedSuggestion] = [],
        freeTextCommand: YouTubeAskOpaqueCommand? = nil,
        binding: YouTubeAskBinding?
    ) {
        let pairs = suggestions.map { (YouTubeAskSuggestion(id: UUID(), text: $0.label), $0.command) }
        self.init(
            id: id, revision: revision, messages: messages, suggestions: pairs.map(\.0), binding: binding,
            commands: Dictionary(uniqueKeysWithValues: pairs.map { ($0.0.id, $0.1) }),
            freeTextCommand: freeTextCommand, pending: .none
        )
    }

    private init(
        id: UUID, revision: Int, messages: [YouTubeAskMessage], suggestions: [YouTubeAskSuggestion],
        binding: YouTubeAskBinding?, commands: [UUID: YouTubeAskOpaqueCommand],
        freeTextCommand: YouTubeAskOpaqueCommand?, pending: Pending
    ) {
        self.id = id
        self.revision = revision
        self.messages = messages
        self.suggestions = suggestions
        self.binding = binding
        self.commands = commands
        self.freeTextCommand = freeTextCommand
        self.pending = pending
    }

    func appendingUserTurn(for suggestionID: UUID) -> YouTubeAskConversation? {
        guard self.pending == .none, let selected = self.suggestions.first(where: { $0.id == suggestionID }) else { return nil }
        return self.pending(.suggestion(suggestionID), userText: selected.text)
    }

    func appendingUserTurn(text: String) -> YouTubeAskConversation? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard self.canSubmitFreeText, Self.isValidInput(trimmed) else { return nil }
        return self.pending(.freeText(trimmed), userText: trimmed)
    }

    func command(for suggestionID: UUID) -> YouTubeAskOpaqueCommand? {
        self.pending == .suggestion(suggestionID) ? self.commands[suggestionID] : nil
    }

    func freeTextSubmission(matching text: String) -> (command: YouTubeAskOpaqueCommand, text: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard self.pending == .freeText(trimmed), let last = self.messages.last, last.role == .user, last.text == trimmed,
              let command = self.freeTextCommand
        else { return nil }
        return (command, trimmed)
    }

    func continued(with parsed: YouTubeAskParsedConversation) -> YouTubeAskConversation? {
        guard let binding = self.binding else { return nil }
        return YouTubeAskConversation(
            id: self.id,
            revision: self.revision + 1,
            messages: self.messages + Self.assistantMessages(parsed),
            suggestions: parsed.suggestions,
            freeTextCommand: parsed.freeTextCommand ?? self.freeTextCommand,
            binding: binding
        )
    }

    func materialized(with parsed: YouTubeAskParsedConversation) -> YouTubeAskConversation? {
        if let bootstrapCommand = self.freeTextCommand, let command = parsed.freeTextCommand, bootstrapCommand != command {
            return nil
        }
        let freeText = parsed.freeTextCommand ?? self.freeTextCommand
        guard parsed.suggestions.isEmpty else {
            return YouTubeAskConversation(
                id: self.id, messages: Self.assistantMessages(parsed), suggestions: parsed.suggestions,
                freeTextCommand: freeText, binding: self.binding
            )
        }
        return YouTubeAskConversation(
            id: self.id, revision: self.revision, messages: Self.assistantMessages(parsed), suggestions: self.suggestions,
            binding: self.binding, commands: self.commands, freeTextCommand: freeText, pending: .none
        )
    }

    func discardingOpaqueState() -> YouTubeAskConversation {
        YouTubeAskConversation(id: self.id, revision: self.revision, messages: self.messages, binding: nil)
    }

    static func isValidInput(_ trimmed: String) -> Bool {
        !trimmed.isEmpty && trimmed.count <= YouTubeAskLimits.maximumUserInputCharacters
            && trimmed.utf8.count <= YouTubeAskLimits.maximumUserInputBytes
    }

    private static func assistantMessages(_ parsed: YouTubeAskParsedConversation) -> [YouTubeAskMessage] {
        parsed.messages.map { YouTubeAskMessage(role: .assistant, text: $0.text, wasTruncated: $0.wasTruncated) }
    }

    private func pending(_ pending: Pending, userText: String) -> YouTubeAskConversation {
        YouTubeAskConversation(
            id: self.id, revision: self.revision, messages: self.messages + [YouTubeAskMessage(role: .user, text: userText)],
            suggestions: self.suggestions, binding: self.binding, commands: self.commands,
            freeTextCommand: self.freeTextCommand, pending: pending
        )
    }
}

struct YouTubeAskBootstrap: Sendable, YouTubeAskRedacted {
    let conversation: YouTubeAskConversation
    let panelCommand: YouTubeAskOpaqueCommand?

    var requiresPanelMaterialization: Bool {
        self.panelCommand != nil && (self.conversation.suggestions.isEmpty || !self.conversation.hasFreeTextCommand)
    }

    init(parsed: YouTubeAskParsedBootstrap, binding: YouTubeAskBinding) {
        self.conversation = YouTubeAskConversation(
            suggestions: parsed.suggestions, freeTextCommand: parsed.freeTextCommand, binding: binding
        )
        self.panelCommand = parsed.panelCommand
    }
}

enum YouTubeAskClientError: Error, Equatable, Sendable {
    case authenticationRequired
    case sessionChanged
    case rateLimited
    case responseTooLarge
    case invalidResponse
    case unavailable
}

enum YouTubeAskPresentationError: Equatable, Sendable {
    case authentication
    case rateLimited
    case preparation
    case restartRequired
}
