import SwiftUI

struct YouTubePlaylistDetailView: View {
    @State private var loader: YouTubeLoader<YouTubePlaylistDetail>

    init(playlistId: String, client: any YouTubeClientProtocol) {
        self._loader = State(initialValue: YouTubeLoader { try await client.getPlaylist(playlistId: playlistId) })
    }

    var body: some View {
        YouTubeLoaderView(loader: self.loader) { detail in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(detail.playlist.title)
                            .windowFont(.title, weight: .bold)
                            .lineLimit(2)
                        let meta = [detail.playlist.channelName, detail.playlist.videoCountText].compactMap(\.self)
                        if !meta.isEmpty {
                            Text(meta.joined(separator: " · "))
                                .windowFont(.callout)
                                .foregroundStyle(.artworkSecondary)
                        }
                    }
                    if detail.videos.isEmpty {
                        YouTubeEmptyState(title: String(localized: "No videos"), systemImage: "list.and.film")
                    } else {
                        YouTubeVideoGrid(videos: detail.videos)
                    }
                }
                .padding(.vertical, 20)
                .detailScrollContentInset()
            }
            .topFade(style: .themeOnly)
            .deepColorText()
            .deepColorPage(artwork: detail.colorArtwork)
        }
        .navigationTitle(Text(self.loader.value?.playlist.title ?? ""))
    }
}
