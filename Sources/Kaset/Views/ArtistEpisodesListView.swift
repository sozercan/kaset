import SwiftUI

struct ArtistEpisodesListView: View {
    @State private var viewModel: PagedViewModel<ArtistEpisode>
    @Environment(PlayerService.self) private var playerService
    @Environment(\.mainWindowScale) private var scale

    init(viewModel: PagedViewModel<ArtistEpisode>) {
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        PagedDetailPage(viewModel: self.viewModel, loadingMessage: String(localized: "Loading...")) { episodes in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(episodes) { episode in
                        self.row(episode)
                        ArtworkDivider().padding(.leading, 24)
                    }
                }
                .padding(.vertical, 16)
                .detailScrollContentInset()
            }
        }
    }

    private func row(_ episode: ArtistEpisode) -> some View {
        Button {
            Task { await self.playerService.playEpisode(episode) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                self.thumbnail(episode)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if episode.isLive {
                            LiveBadge()
                        }
                        Text(episode.title)
                            .windowFont(size: 14, weight: .medium)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                    }
                    if let subtitle = episode.subtitle {
                        Text(subtitle)
                    }
                    if let description = episode.description {
                        Text(description).lineLimit(3)
                    }
                }
                .windowFont(size: 12)
                .foregroundStyle(.artworkSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func thumbnail(_ episode: ArtistEpisode) -> some View {
        let size = self.scale.scaled(CGSize(width: 160, height: 90))
        return CachedAsyncImage(url: episode.thumbnailURL?.highQualityThumbnailURL, targetSize: size) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay { Image(systemName: "play.rectangle").windowFont(.largeTitle).foregroundStyle(.artworkSecondary) }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: 6))
    }
}
