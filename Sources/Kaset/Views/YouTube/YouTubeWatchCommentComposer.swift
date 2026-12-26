import SwiftUI

struct YouTubeWatchCommentComposer: View {
    let comments: YouTubeCommentsModel
    let author: YouTubeCommentAuthor
    let hasPersonalAccount: Bool

    @State private var draft = ""

    private var canComment: Bool {
        self.hasPersonalAccount && self.comments.canComment
    }

    private var hasDraft: Bool {
        !self.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 10) {
            TextField(
                self.canComment
                    ? String(localized: "Add a comment…")
                    : String(localized: "Sign in to comment"),
                text: self.$draft
            )
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(.quaternary.opacity(0.5), in: Capsule())
            .disabled(!self.canComment)
            .onSubmit(self.submit)
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.commentField)

            Button(action: self.submit) {
                YouTubeCommentSendIcon(
                    isPosting: self.comments.isPosting,
                    isReady: self.hasDraft,
                    isTinted: self.hasDraft && self.comments.canComment
                )
            }
            .buttonStyle(.plain)
            .disabled(!self.canComment || self.comments.isPosting || !self.hasDraft)
            .accessibilityLabel(String(localized: "Post comment"))
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.commentPostButton)
        }
    }

    private func submit() {
        let draft = self.draft
        Task {
            if await self.comments.post(text: draft, author: self.author) {
                self.draft = ""
            }
        }
    }
}
