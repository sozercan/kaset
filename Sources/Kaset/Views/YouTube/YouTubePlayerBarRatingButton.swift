import SwiftUI

struct YouTubePlayerBarRatingButton: View {
    let rating: YouTubeRating

    @Environment(\.mainWindowScale) private var scale
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    var body: some View {
        PlayerBarIconButton(
            action: {
                Task {
                    await self.toggle()
                }
            },
            isSelected: self.isSelected,
            accessibilityID: self.rating == .like
                ? AccessibilityID.YouTubeContent.watchLikeButton
                : AccessibilityID.YouTubeContent.watchDislikeButton,
            accessibilityLabel: self.rating == .like ? String(localized: "Like") : String(localized: "Dislike"),
            icon: {
                Image(systemName: self.systemImage)
                    .windowFont(size: 16, weight: .regular)
                    .frame(width: self.scale.scaled(10), height: self.scale.scaled(16))
                    .foregroundStyle(self.isSelected ? .artworkAccent : .artwork(.primary, else: .primary))
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .symbolEffect(.bounce, value: self.isSelected)
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var isSelected: Bool {
        self.youtubePlayer.options.rating == self.rating
    }

    private var systemImage: String {
        let base = self.rating == .like ? "hand.thumbsup" : "hand.thumbsdown"
        return self.isSelected ? "\(base).fill" : base
    }

    private func toggle() async {
        if self.rating == .like {
            await self.youtubePlayer.options.toggleLike()
        } else {
            await self.youtubePlayer.options.toggleDislike()
        }
    }
}
