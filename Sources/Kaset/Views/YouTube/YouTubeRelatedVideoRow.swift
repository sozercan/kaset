import SwiftUI

struct YouTubeRelatedVideoRow: View {
    @Environment(\.mainWindowScale) private var scale
    let video: YouTubeVideo

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VideoThumbnailView(video: self.video)
                .frame(width: self.scale.scaled(140))

            VStack(alignment: .leading, spacing: 3) {
                Text(self.video.title)
                    .windowFont(size: 12, weight: .semibold)
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.video.channelName {
                    Text(channelName)
                        .windowFont(size: 11)
                        .foregroundStyle(.artworkSecondary)
                        .lineLimit(1)
                }

                if let viewCountText = self.video.viewCountText {
                    Text(viewCountText)
                        .windowFont(size: 11)
                        .foregroundStyle(.artworkTertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
