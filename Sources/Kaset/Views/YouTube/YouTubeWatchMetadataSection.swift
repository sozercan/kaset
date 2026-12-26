import SwiftUI

struct YouTubeWatchMetadataSection: View {
    let video: YouTubeVideo
    let viewModel: YouTubeWatchViewModel
    let showsSubscribe: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(self.viewModel.data.videoTitle ?? self.video.title)
                .windowFont(.title2, weight: .bold)
                .lineLimit(3)

            let meta = [
                self.viewModel.data.viewCountText ?? self.video.viewCountText,
                self.viewModel.data.publishedText ?? self.video.publishedText,
            ].compactMap(\.self)
            if !meta.isEmpty {
                Text(meta.joined(separator: " · "))
                    .windowFont(.callout)
                    .foregroundStyle(.artworkSecondary)
            }

            if let channel = self.viewModel.data.channel {
                HStack(spacing: 12) {
                    NavigationLink(value: YouTubeRoute.channel(channelId: channel.channelId)) {
                        YouTubeWatchChannelLabel(channel: channel)
                    }
                    .buttonStyle(.plain)

                    if self.showsSubscribe {
                        YouTubeWatchSubscribeButton(isSubscribed: self.viewModel.isSubscribed) {
                            Task {
                                await self.viewModel.toggleSubscribed()
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }
            }
        }
    }
}
