import SwiftUI

struct YouTubeWatchChannelLabel: View {
    let channel: YouTubeChannel

    var body: some View {
        HStack(spacing: 10) {
            CachedAsyncImage(
                url: self.channel.thumbnailURL,
                targetSize: CGSize(width: 36, height: 36)
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                Circle().fill(.quaternary)
            }
            .frame(width: 36, height: 36)
            .clipShape(.circle)

            VStack(alignment: .leading, spacing: 2) {
                Text(self.channel.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.artworkPrimary)
                if let subscriberCountText = self.channel.subscriberCountText {
                    Text(subscriberCountText)
                        .font(.system(size: 11))
                        .foregroundStyle(.artworkSecondary)
                }
            }
        }
        .contentShape(Rectangle())
    }
}
