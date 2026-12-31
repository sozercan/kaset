import SwiftUI

struct ArtistDetailView: View {
    let artist: Artist
    @State private var viewModel: ArtistDetailViewModel
    @Environment(PlayerService.self) private var playerService

    init(artist: Artist, viewModel: ArtistDetailViewModel) {
        self.artist = artist
        self._viewModel = State(initialValue: viewModel)
    }

    private var navigationName: String {
        let name = self.viewModel.artistDetail?.name ?? self.artist.name
        return name == "Unknown Artist" ? String(localized: "Unknown Artist") : name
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
        .navigationTitle(self.navigationName)
        .toolbarBackgroundVisibility(.hidden, for: .automatic)
        .playerBarInset(hiddenOn: self.viewModel.loadingState)
        .environment(\.playerBarCurrentArtistID, self.artist.id)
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
                if !detail.episodes.isEmpty {
                    self.episodesShelf(detail)
                }
                ForEach(detail.orderedSections) { section in
                    self.section(section, detail: detail)
                }
                if !detail.podcasts.isEmpty {
                    self.shelf(detail, title: "Podcasts", kind: .podcasts, items: detail.podcasts) { show in
                        NavigationLink(value: show) {
                            MediaCard(title: show.title, thumbnailURL: show.thumbnailURL, placeholder: "mic")
                        }
                        .contextMenu { PodcastShowContextMenu(show: show) }
                    }
                }
            }
            .padding(.vertical, 24)
            .deepColorText()
        }
        .topFade(style: .contentMask)
    }

    private func episodesShelf(_ detail: ArtistDetail) -> some View {
        self.shelf(detail, title: "Latest episodes", kind: .episodes, items: detail.episodes) { episode in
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

    @ViewBuilder
    private func section(_ section: ArtistDetailSection, detail: ArtistDetail) -> some View {
        switch section.content {
        case let .albums(albums):
            self.shelf(detail, title: section.title, kind: Self.albumShelfKind(for: section.title), items: albums) { album in
                NavigationLink(value: album.detailPlaylist()) {
                    MediaCard(title: album.title, subtitle: album.year, thumbnailURL: album.thumbnailURL, placeholder: "square.stack")
                }
                .contextMenu { AlbumContextMenu(album: album, client: self.viewModel.client) }
            }
        case let .artists(artists):
            self.shelf(detail, title: section.title, kind: .relatedArtists, items: artists) { artist in
                NavigationLink(value: artist) {
                    MediaCard(title: artist.name, subtitle: artist.subtitle, thumbnailURL: artist.thumbnailURL, placeholder: "person.fill", isCircular: true)
                }
                .contextMenu { ArtistContextMenu(artist: artist) }
            }
        case let .playlists(playlists):
            self.shelf(detail, title: section.title, kind: .playlistsByArtist, items: playlists) { playlist in
                NavigationLink(value: playlist) {
                    MediaCard(title: playlist.title, subtitle: Self.subtitle(for: playlist), thumbnailURL: playlist.thumbnailURL, placeholder: "music.note.list")
                }
                .contextMenu { PlaylistContextMenu(playlist: playlist, client: self.viewModel.client) }
            }
        }
    }

    private func shelf<Item: Identifiable>(
        _ detail: ArtistDetail,
        title: String,
        kind: ArtistShelfKind,
        items: [Item],
        @ViewBuilder card: @escaping (Item) -> some View
    ) -> some View {
        CarouselShelfSection(accessibilityLabel: String(localized: String.LocalizationValue(title)), items: items, contentInset: DetailContentLayout.horizontalInset) {
            ArtistShelfHeader(title: title, artistName: detail.name, more: detail.moreEndpoints[kind])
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

    private static func albumShelfKind(for title: String) -> ArtistShelfKind {
        let title = title.lowercased()
        return title.contains("single") || title.contains(" ep") || title.hasPrefix("ep") ? .singles : .albums
    }
}
