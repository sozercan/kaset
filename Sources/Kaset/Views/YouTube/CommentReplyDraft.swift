import Foundation

enum CommentReplyDraft {
    static func prefill(for comment: YouTubeComment?) -> String {
        guard let mention = comment?.actions.replyMention else { return "" }
        return mention + " "
    }

    static func canPost(_ draft: String, replyingTo comment: YouTubeComment?) -> Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let mention = Self.prefill(for: comment).trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && text != mention
    }

    static func isUntouched(_ draft: String, replyingTo comment: YouTubeComment?) -> Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || text == Self.prefill(for: comment).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func moving(_ draft: String, from old: YouTubeComment?, to new: YouTubeComment) -> String {
        let newPrefill = Self.prefill(for: new)
        if Self.isUntouched(draft, replyingTo: old) {
            return newPrefill
        }
        if let newMention = new.actions.replyMention, Self.draft(draft, startsWithMention: newMention) {
            return draft
        }
        guard let oldMention = old?.actions.replyMention else {
            return newPrefill + draft
        }
        guard Self.draft(draft, startsWithMention: oldMention) else {
            return draft
        }
        let rest = draft.dropFirst(oldMention.count)
        guard let newMention = new.actions.replyMention else {
            return String(rest.drop(while: \.isWhitespace))
        }
        return newMention + rest
    }

    private static func draft(_ draft: String, startsWithMention mention: String) -> Bool {
        guard draft.hasPrefix(mention) else { return false }
        return draft.dropFirst(mention.count).first?.isWhitespace ?? true
    }
}
