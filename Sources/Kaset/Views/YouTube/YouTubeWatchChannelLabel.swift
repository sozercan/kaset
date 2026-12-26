import SwiftUI

struct YouTubeWatchChannelLabel: View {
    @Environment(\.mainWindowScale) private var scale
    let channel: YouTubeChannel

    var body: some View {
        HStack(spacing: 10) {
            CachedAsyncImage(
                url: self.channel.thumbnailURL,
                targetSize: CGSize(width: self.scale.scaled(36), height: self.scale.scaled(36))
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                Circle().fill(.quaternary)
            }
            .frame(width: self.scale.scaled(36), height: self.scale.scaled(36))
            .clipShape(.circle)

            VStack(alignment: .leading, spacing: 2) {
                Text(self.channel.name)
                    .windowFont(size: 13, weight: .semibold)
                    .foregroundStyle(.artworkPrimary)
                if let subscriberCountText = self.channel.subscriberCountText {
                    Text(subscriberCountText)
                        .windowFont(size: 11)
                        .foregroundStyle(.artworkSecondary)
                }
            }
        }
        .contentShape(Rectangle())
    }
}
