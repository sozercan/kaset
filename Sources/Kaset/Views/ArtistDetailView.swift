import SwiftUI

struct ArtistDetailView: View {
    let artist: Artist
    @State private var viewModel: ArtistDetailViewModel
    @Environment(PlayerService.self) private var playerService

    init(artist: Artist, viewModel: ArtistDetailViewModel) {
        self.artist = artist
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        FeedStateView(state: self.viewModel.loadingState, requiresConnection: false, retry: self.reload) {
            LoadingView(String(localized: "Loading artist..."))
        } content: {
            if let detail = self.viewModel.artistDetail {
                self.content(detail)
            } else {
                ErrorView(title: String(localized: "Unable to load artist"), message: String(localized: "Artist not found"), retryAction: self.reload)
            }
        }
        .accentBackground(
            from: self.viewModel.artistDetail?.thumbnailURL?.highQualityThumbnailURL,
            preview: self.artist.thumbnailURL?.highQualityThumbnailURL
        )
        .navigationTitle(self.artist.name)
        .toolbarBackgroundVisibility(.hidden, for: .automatic)
        .playerBarInset(hiddenOn: self.viewModel.loadingState)
        .environment(\.playerBarCurrentCreditID, self.artist.id.rawValue)
        .task {
            if self.viewModel.loadingState == .idle {
                await self.viewModel.load()
            }
        }
        .refreshable {
            await self.viewModel.refresh()
        }
    }

    private func reload() {
        Task { await self.viewModel.load() }
    }

    private func content(_ detail: ArtistDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Group {
                    ArtistHeaderView(detail: detail, viewModel: self.viewModel)
                    ArtworkDivider()
                    if !detail.songs.isEmpty {
                        ArtistTopSongsSection(detail: detail, viewModel: self.viewModel)
                    }
                }
                .padding(.horizontal, DetailContentLayout.horizontalInset)
                ForEach(detail.sections) { section in
                    self.section(section)
                }
            }
            .padding(.vertical, 24)
            .deepColorText()
        }
        .topFade(style: .contentMask)
    }

    @ViewBuilder
    private func section(_ section: ArtistDetailSection) -> some View {
        switch section.content {
        case let .episodes(episodes):
            self.episodesShelf(section, episodes: episodes)
        case let .albums(albums):
            self.shelf(section, items: albums) { album in
                NavigationLink(value: MusicDestination.album(album)) {
                    MediaCard(title: album.displayTitle, subtitle: album.year, thumbnailURL: album.thumbnailURL, placeholder: "square.stack")
                }
                .contextMenu { AlbumContextMenu(album: album, client: self.viewModel.client) }
            }
        case let .artists(artists):
            self.shelf(section, items: artists) { artist in
                NavigationLink(value: MusicDestination.artist(artist)) {
                    MediaCard(title: artist.name, subtitle: artist.subtitle, thumbnailURL: artist.thumbnailURL, placeholder: "person.fill", isCircular: true)
                }
                .contextMenu { ArtistContextMenu(artist: artist) }
            }
        case let .playlists(playlists):
            self.shelf(section, items: playlists) { playlist in
                NavigationLink(value: MusicDestination.playlist(playlist)) {
                    MediaCard(title: playlist.displayTitle, subtitle: Self.subtitle(for: playlist), thumbnailURL: playlist.thumbnailURL, placeholder: "music.note.list")
                }
                .contextMenu { PlaylistContextMenu(playlist: playlist, client: self.viewModel.client) }
            }
        case let .podcasts(shows):
            self.shelf(section, items: shows) { show in
                NavigationLink(value: MusicDestination.podcast(show)) {
                    MediaCard(title: show.title, thumbnailURL: show.thumbnailURL, placeholder: "mic")
                }
                .contextMenu { PodcastShowContextMenu(show: show) }
            }
        }
    }

    private func episodesShelf(_ section: ArtistDetailSection, episodes: [ArtistEpisode]) -> some View {
        self.shelf(section, items: episodes) { episode in
            Button {
                let intent = self.playerService.beginMusicPlaybackIntent()
                Task { await self.playerService.playEpisode(episode, intent: intent) }
            } label: {
                MediaCard(
                    title: episode.title,
                    subtitle: episode.subtitle,
                    thumbnailURL: episode.thumbnailURL,
                    placeholder: "play.rectangle",
                    size: CGSize(width: 220, height: 124),
                    isLive: episode.isLive
                )
            }
        }
    }

    private func shelf<Item: Identifiable>(
        _ section: ArtistDetailSection,
        items: [Item],
        @ViewBuilder card: @escaping (Item) -> some View
    ) -> some View {
        CarouselShelfSection(
            accessibilityLabel: String(localized: String.LocalizationValue(section.title)),
            items: items,
            contentInset: DetailContentLayout.horizontalInset
        ) {
            ArtistShelfHeader(title: section.title, more: section.more)
        } itemContent: { item in
            card(item).buttonStyle(.plain)
        }
    }

    private static func subtitle(for playlist: Playlist) -> String? {
        if let author = playlist.author?.name, !author.isEmpty {
            return author
        }
        return playlist.trackCount.map { $0 == 1 ? String(localized: "1 song") : String(localized: "\($0) songs") }
    }
}
