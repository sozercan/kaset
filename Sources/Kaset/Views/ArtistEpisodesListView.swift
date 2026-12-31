import SwiftUI

struct ArtistEpisodesListView: View {
    @State private var viewModel: PagedViewModel<ArtistEpisode>
    @Environment(PlayerService.self) private var playerService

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
                Self.thumbnail(episode)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if episode.isLive {
                            LiveBadge()
                        }
                        Text(episode.title)
                            .font(.system(size: 14, weight: .medium))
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
                .font(.system(size: 12))
                .foregroundStyle(.artworkSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private static func thumbnail(_ episode: ArtistEpisode) -> some View {
        CachedAsyncImage(url: episode.thumbnailURL?.highQualityThumbnailURL, targetSize: CGSize(width: 160, height: 90)) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay { Image(systemName: "play.rectangle").font(.largeTitle).foregroundStyle(.artworkSecondary) }
        }
        .frame(width: 160, height: 90)
        .clipShape(.rect(cornerRadius: 6))
    }
}
