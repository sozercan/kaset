import SwiftUI

struct LikeButton: View {
    let song: Song
    let isRowHovered: Bool
    var allowsActions = true
    var isNestedInButton = true
    @Environment(SongLikeStatusManager.self) private var likeStatusManager

    var body: some View {
        if self.allowsActions {
            let isLiked = self.likeStatusManager.isLiked(self.song)
            let title = isLiked ? String(localized: "Unlike") : String(localized: "Like")
            self.styled(Button {
                HapticService.success()
                self.likeStatusManager.enqueueRating(self.song, status: isLiked ? .indifferent : .like)
            } label: {
                Image(systemName: isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.system(size: 13))
                    .foregroundStyle(isLiked ? AnyShapeStyle(.artworkAccent) : AnyShapeStyle(.artworkSecondary))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            })
            .opacity(isLiked || self.isRowHovered ? 1 : 0)
            .animation(.easeInOut(duration: 0.12), value: isLiked)
            .animation(.easeInOut(duration: 0.12), value: self.isRowHovered)
            .accessibilityLabel(Text(title))
            .help(title)
        } else {
            Color.clear
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func styled(_ button: some View) -> some View {
        if self.isNestedInButton {
            button.buttonStyle(.borderless)
        } else {
            button.buttonStyle(.plain)
        }
    }
}
