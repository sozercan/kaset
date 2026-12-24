import SwiftUI

struct YouTubePlayerBarRatingButton: View {
    let rating: YouTubeRating

    @Environment(YouTubePlayerService.self) private var youtubePlayer

    var body: some View {
        PlayerBarIconButton(
            action: {
                Task {
                    await self.youtubePlayer.options.toggleRating(self.rating)
                }
            },
            isSelected: self.isSelected,
            accessibilityID: self.rating == .like
                ? AccessibilityID.YouTubeContent.watchLikeButton
                : AccessibilityID.YouTubeContent.watchDislikeButton,
            accessibilityLabel: self.rating == .like ? String(localized: "Like") : String(localized: "Dislike"),
            icon: {
                Image(systemName: self.systemImage)
                    .font(.system(size: 16, weight: .regular))
                    .frame(width: 10, height: 16)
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
}
