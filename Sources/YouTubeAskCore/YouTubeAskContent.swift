import Foundation

struct YouTubeAskContent {
    private static let getPanelRequest = "CONTINUATION_REQUEST_TYPE_GET_PANEL"

    var continuations: [String] = []
    var suggestions: [YouTubeAskParsedSuggestion] = []
    var freeTextCommands: [YouTubeAskOpaqueCommand] = []
    var messages: [YouTubeAskParsedMessage] = []

    mutating func collectBootstrap(in value: YouTubeAskJSONValue, insideUserQuery: Bool) throws {
        for nested in value.array {
            try self.collectBootstrap(in: nested, insideUserQuery: insideUserQuery)
        }
        guard case let .object(object) = value else { return }
        if !insideUserQuery, object["request"]?.stringValue == Self.getPanelRequest,
           let token = object["token"]?.commandToken
        {
            self.continuations.append(token)
        }
        for key in object.keys.sorted() {
            guard let nested = object[key] else { continue }
            if key == "youChatItemViewModel", let chips = nested["chipsData"] {
                try self.suggestions += Self.chips(chips)
            }
            if key == "youChatItemViewModel" || key == "chatInputViewModel", let command = nested["sendUserQueryCommand"] {
                try self.freeTextCommands.append(Self.freeTextCommand(command))
            }
            try self.collectBootstrap(in: nested, insideUserQuery: insideUserQuery || key == "sendUserQueryCommand")
        }
    }

    mutating func collectItem(_ value: YouTubeAskJSONValue) throws {
        let textMessage = value["youChatTextMessageViewModel"]
        let item = value["youChatItemViewModel"]
        guard textMessage == nil || item == nil else { throw YouTubeAskCoreError.malformedWireResponse }
        if let textMessage {
            try self.messages.append(Self.message(textMessage))
        }
        guard let item, item.isObject else { return }
        if let chips = item["chipsData"] {
            try self.suggestions += Self.chips(chips)
        }
        if let command = item["sendUserQueryCommand"] {
            try self.freeTextCommands.append(Self.freeTextCommand(command))
        }
        if item["chipsData"] == nil, item["text"] != nil {
            try self.messages.append(Self.message(item))
        }
    }

    static func deduplicated(_ suggestions: [YouTubeAskParsedSuggestion]) throws -> [YouTubeAskParsedSuggestion] {
        var commandsByLabel: [String: YouTubeAskOpaqueCommand] = [:]
        return try suggestions.filter { suggestion in
            guard let existing = commandsByLabel[suggestion.label] else {
                commandsByLabel[suggestion.label] = suggestion.command
                return true
            }
            guard existing.continuation == suggestion.command.continuation else {
                throw YouTubeAskCoreError.malformedChip
            }
            return false
        }
    }

    static func unambiguous(_ commands: [YouTubeAskOpaqueCommand]) throws -> YouTubeAskOpaqueCommand? {
        guard commands.allSatisfy({ $0 == commands.first }) else { throw YouTubeAskCoreError.ambiguousBootstrap }
        return commands.first
    }

    static func visibleText(from value: YouTubeAskJSONValue, error: YouTubeAskCoreError) throws -> String {
        if let string = value.stringValue {
            return string
        }
        let keys = ["content", "simpleText", "runs"].filter { value[$0] != nil }
        guard keys.count == 1, let key = keys.first, let field = value[key] else { throw error }
        if let text = field.stringValue, key != "runs" {
            return text
        }
        guard key == "runs", !field.array.isEmpty else { throw error }
        return try field.array.map { run in
            guard let text = run["text"]?.stringValue else { throw error }
            return text
        }.joined()
    }

    private static func chips(_ value: YouTubeAskJSONValue) throws -> [YouTubeAskParsedSuggestion] {
        guard let chips = value["chipData"], chips.isArray else { throw YouTubeAskCoreError.malformedChip }
        return try chips.array.map { chip in
            guard let continuation = chip["continuation"]?.commandToken, let textValue = chip["text"] else {
                throw YouTubeAskCoreError.malformedChip
            }
            let text = try Self.visibleText(from: textValue, error: .malformedChip)
            if YouTubeAskChipDecorators.containsUnsupported(chip, label: text) {
                throw YouTubeAskCoreError.unsupportedChipDecorator
            }
            guard let label = YouTubeAskVisibleTextSanitizer.sanitizeChipLabel(text) else {
                throw YouTubeAskCoreError.malformedChip
            }
            return YouTubeAskParsedSuggestion(label: label.text, command: YouTubeAskOpaqueCommand(continuation))
        }
    }

    private static func message(_ value: YouTubeAskJSONValue) throws -> YouTubeAskParsedMessage {
        guard let textValue = value["text"] else { throw YouTubeAskCoreError.malformedMessage }
        let text = try Self.visibleText(from: textValue, error: .malformedMessage)
        guard let message = YouTubeAskVisibleTextSanitizer.sanitizeAnswer(text) else {
            throw YouTubeAskCoreError.malformedMessage
        }
        return YouTubeAskParsedMessage(text: message.text, wasTruncated: message.wasTruncated)
    }

    private static func freeTextCommand(_ value: YouTubeAskJSONValue) throws -> YouTubeAskOpaqueCommand {
        guard let innertube = value.exactly(["innertubeCommand"])?["innertubeCommand"]?
            .exactly(["clickTrackingParams", "continuationCommand"]),
            let clickTracking = innertube["clickTrackingParams"]?.commandToken,
            let continuation = innertube["continuationCommand"]?.exactly(["request", "token"]),
            continuation["request"]?.stringValue == getPanelRequest,
            let token = continuation["token"]?.commandToken
        else { throw YouTubeAskCoreError.malformedChip }
        return YouTubeAskOpaqueCommand(continuation: token, clickTrackingParams: clickTracking)
    }
}
