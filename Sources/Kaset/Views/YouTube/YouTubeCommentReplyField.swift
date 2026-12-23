import SwiftUI

struct YouTubeCommentReplyField: View {
    @Binding var draft: String
    let avatarURL: URL?
    let isPosting: Bool
    let canPost: Bool
    let onCancel: () -> Void
    let onPost: () -> Void

    @FocusState private var isFocused: Bool
    @State private var selection: TextSelection?

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            YouTubeCommentAvatar(url: self.avatarURL, size: 24, iconSize: 10)
                .padding(.bottom, 3)

            self.textField

            Button(action: self.onCancel) {
                Text("Cancel")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.artworkSecondary)
                    .padding(.horizontal, 8)
                    .frame(height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(self.isPosting)

            Button(action: self.onPost) {
                YouTubeCommentSendIcon(isPosting: self.isPosting, isReady: self.canPost, isTinted: self.canPost)
            }
            .buttonStyle(.plain)
            .disabled(!self.canPost || self.isPosting)
            .accessibilityLabel(String(localized: "Post reply"))
        }
        .task {
            await Task.yield()
            guard !Task.isCancelled else { return }
            self.isFocused = true
            await Task.yield()
            guard !Task.isCancelled else { return }
            self.selection = TextSelection(insertionPoint: self.draft.endIndex)
        }
    }

    private var textField: some View {
        TextField(String(localized: "Add a reply…"), text: self.$draft, selection: self.$selection, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .lineLimit(1 ... 6)
            .focused(self.$isFocused)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .onSubmit(self.onPost)
            .onExitCommand {
                if !self.isPosting {
                    self.onCancel()
                }
            }
            .disabled(self.isPosting)
            .accessibilityLabel(String(localized: "Add a reply…"))
    }
}
