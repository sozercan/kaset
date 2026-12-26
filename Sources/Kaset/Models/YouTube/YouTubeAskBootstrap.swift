import Foundation
import YouTubeAskCore

struct YouTubeAskBootstrap: Sendable, YouTubeAskRedacted {
    let conversation: YouTubeAskConversation
    let panelCommand: YouTubeAskContinuationCommand?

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
