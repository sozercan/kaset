import Foundation

package struct YouTubeAskParsedSuggestion: Sendable {
    package let label: String
    package let command: YouTubeAskContinuationCommand

    package init(label: String, command: YouTubeAskContinuationCommand) {
        self.label = label
        self.command = command
    }
}

package struct YouTubeAskParsedBootstrap: Sendable {
    package let panelCommand: YouTubeAskContinuationCommand?
    package let freeTextCommand: YouTubeAskFreeTextCommand?
    package let suggestions: [YouTubeAskParsedSuggestion]

    package init(panelCommand: YouTubeAskContinuationCommand?, freeTextCommand: YouTubeAskFreeTextCommand?, suggestions: [YouTubeAskParsedSuggestion]) {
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
    package let freeTextCommand: YouTubeAskFreeTextCommand?

    package init(messages: [YouTubeAskParsedMessage], suggestions: [YouTubeAskParsedSuggestion], freeTextCommand: YouTubeAskFreeTextCommand?) {
        self.messages = messages
        self.suggestions = suggestions
        self.freeTextCommand = freeTextCommand
    }
}
