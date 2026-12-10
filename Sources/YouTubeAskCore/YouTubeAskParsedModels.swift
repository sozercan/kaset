import Foundation

package struct YouTubeAskParsedSuggestion: Sendable {
    package let label: String
    package let command: YouTubeAskOpaqueCommand

    package init(label: String, command: YouTubeAskOpaqueCommand) {
        self.label = label
        self.command = command
    }
}

package struct YouTubeAskParsedBootstrap: Sendable {
    package let panelCommand: YouTubeAskOpaqueCommand?
    package let freeTextCommand: YouTubeAskOpaqueCommand?
    package let suggestions: [YouTubeAskParsedSuggestion]

    package init(panelCommand: YouTubeAskOpaqueCommand?, freeTextCommand: YouTubeAskOpaqueCommand?, suggestions: [YouTubeAskParsedSuggestion]) {
        self.panelCommand = panelCommand
        self.freeTextCommand = freeTextCommand
        self.suggestions = suggestions
    }
}

package struct YouTubeAskParsedMessage: Sendable {
    package let text: String
    package let wasTruncated: Bool

    package init(text: String, wasTruncated: Bool = false) {
        self.text = text
        self.wasTruncated = wasTruncated
    }
}

package struct YouTubeAskParsedConversation: Sendable {
    package let messages: [YouTubeAskParsedMessage]
    package let suggestions: [YouTubeAskParsedSuggestion]
    package let freeTextCommand: YouTubeAskOpaqueCommand?

    package init(messages: [YouTubeAskParsedMessage], suggestions: [YouTubeAskParsedSuggestion], freeTextCommand: YouTubeAskOpaqueCommand?) {
        self.messages = messages
        self.suggestions = suggestions
        self.freeTextCommand = freeTextCommand
    }
}
