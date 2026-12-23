import SwiftUI

struct YouTubePlayerBarVideoDetails<CustomizationMenu: View>: View {
    let usesCompactDetails: Bool
    let chapterPreviewMarker: PlayerBarProgressMarker?
    let showsLike: Bool
    let showsDislike: Bool
    @ViewBuilder let customizationMenu: () -> CustomizationMenu

    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @Environment(YouTubeViewModelStore.self) private var youtubeStore: YouTubeViewModelStore?
    @Environment(\.deepColorTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            YouTubePlayerBarArtwork(video: self.youtubePlayer.currentVideo)

            if !self.usesCompactDetails {
                self.titleAndChannel
            }

            if self.showsLike || self.showsDislike {
                HStack(spacing: 6) {
                    if self.showsLike {
                        YouTubePlayerBarRatingButton(rating: .like)
                    }
                    if self.showsDislike {
                        YouTubePlayerBarRatingButton(rating: .dislike)
                    }
                }
                .contextMenu {
                    self.customizationMenu()
                }
            }
        }
        .padding(.leading, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var titleAndChannel: some View {
        VStack(alignment: .leading, spacing: 4) {
            PlayerBarMarqueeText(
                text: self.title,
                font: .systemFont(ofSize: 13, weight: self.theme == nil ? .regular : .semibold),
                color: self.theme?.accent.nsColor ?? .labelColor,
                height: 13,
                reduceMotion: self.reduceMotion
            )
            .id(self.titleIdentity)

            if self.chapterPreviewMarker?.title != nil {
                Spacer()
                    .frame(height: 11)
            } else {
                PlayerBarMetadataButton(
                    text: self.youtubePlayer.currentVideo?.channelName ?? String(localized: "YouTube"),
                    isEnabled: self.youtubeStore != nil && self.channelId != nil,
                    action: self.openChannel
                )
            }
        }
        .frame(maxWidth: .infinity, minHeight: 29, maxHeight: 29, alignment: .leading)
    }

    private var titleIdentity: String {
        [
            self.youtubePlayer.currentVideo?.id ?? "none",
            self.youtubePlayer.currentVideo?.title ?? "none",
            self.chapterPreviewMarker?.id ?? "none",
        ].joined(separator: "|")
    }

    private var title: String {
        guard let chapterPreviewMarker, let title = chapterPreviewMarker.title else {
            return self.youtubePlayer.currentVideo?.title ?? String(localized: "Not Playing")
        }
        if let subtitle = chapterPreviewMarker.subtitle {
            return "\(subtitle) · \(title)"
        }
        return title
    }

    private var channelId: String? {
        guard let channelId = self.youtubePlayer.currentVideo?.channelId, !channelId.isEmpty else {
            return nil
        }
        return channelId
    }

    private func openChannel() {
        guard let channelId = self.channelId else { return }
        self.youtubeStore?.navigationPath.append(YouTubeRoute.channel(channelId: channelId))
    }
}
