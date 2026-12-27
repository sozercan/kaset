import SwiftUI

struct YouTubeChannelView: View {
    @State private var loader: YouTubeLoader<YouTubeChannelDetail>
    @Environment(\.mainWindowScale) private var scale

    init(channelId: String, client: any YouTubeClientProtocol) {
        self._loader = State(initialValue: YouTubeLoader { try await client.getChannel(channelId: channelId) })
    }

    var body: some View {
        YouTubeLoaderView(loader: self.loader) { detail in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    self.header(for: detail.channel)
                    if detail.videos.isEmpty {
                        YouTubeEmptyState(title: String(localized: "No videos"), systemImage: "play.rectangle")
                    } else {
                        YouTubeVideoGrid(videos: detail.videos)
                    }
                }
                .padding(.vertical, 20)
                .detailScrollContentInset()
            }
            .topFade(style: .themeOnly)
            .deepColorText()
            .deepColorPage(artwork: [detail.channel.thumbnailURL, detail.videos.first?.thumbnailURL])
        }
        .navigationTitle(Text(self.loader.value?.channel.name ?? ""))
    }

    private func header(for channel: YouTubeChannel) -> some View {
        HStack(spacing: 16) {
            YouTubeChannelAvatar(url: channel.thumbnailURL, size: self.scale.scaled(80))
            VStack(alignment: .leading, spacing: 4) {
                Text(channel.name)
                    .windowFont(.title, weight: .bold)
                    .lineLimit(1)
                let meta = [channel.handle, channel.subscriberCountText].compactMap(\.self)
                if !meta.isEmpty {
                    Text(meta.joined(separator: " · "))
                        .windowFont(.callout)
                        .foregroundStyle(.artworkSecondary)
                }
                if let description = channel.descriptionSnippet, !description.isEmpty {
                    Text(description)
                        .windowFont(.callout)
                        .foregroundStyle(.artworkTertiary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
