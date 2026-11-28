import Foundation

enum CommentReplyDraft {
    static func prefill(for comment: YouTubeComment?) -> String {
        guard let mention = comment?.replyMention else { return "" }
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
        if !newPrefill.isEmpty, draft.hasPrefix(newPrefill) {
            return draft
        }
        guard let oldMention = old?.replyMention else {
            return newPrefill + draft
        }
        guard draft.hasPrefix(oldMention) else {
            return draft
        }
        let rest = draft.dropFirst(oldMention.count)
        guard let separator = rest.first, separator.isWhitespace else {
            return draft
        }
        guard let newMention = new.replyMention else {
            return String(rest.drop(while: \.isWhitespace))
        }
        return newMention + rest
    }
}
