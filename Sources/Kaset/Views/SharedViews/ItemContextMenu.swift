import SwiftUI

typealias AlbumContextMenu = ItemContextMenu
typealias PlaylistContextMenu = ItemContextMenu
typealias ArtistContextMenu = ItemContextMenu
typealias PodcastShowContextMenu = ItemContextMenu
typealias EpisodeContextMenu = ItemContextMenu
typealias HomeSectionItemContextMenu = ItemContextMenu
typealias SearchResultItemContextMenu = ItemContextMenu

extension Album {
    func detailPlaylist(fallbackThumbnailURL: URL? = nil) -> Playlist {
        Playlist(
            id: self.id,
            title: self.title,
            description: nil,
            thumbnailURL: self.thumbnailURL ?? fallbackThumbnailURL,
            trackCount: self.trackCount,
            author: self.artistsDisplay.isEmpty ? nil : Artist.inline(name: self.artistsDisplay, namespace: "album-artist"),
            libraryTargetId: self.libraryTargetId
        )
    }
}

struct ItemContextMenu: View {
    let item: ContextMenuItem
    let client: (any YTMusicClientProtocol)?
    let play: (() -> Void)?
    let showsViewPodcast: Bool
    let navigate: ContextMenuNavigate?

    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService
    @Environment(\.libraryViewModel) private var libraryViewModel: LibraryViewModel?
    @State private var isUpdatingLibrary = false

    init(
        item: ContextMenuItem,
        client: (any YTMusicClientProtocol)? = nil,
        play: (() -> Void)? = nil,
        showsViewPodcast: Bool = true,
        navigate: ContextMenuNavigate? = nil
    ) {
        self.item = item
        self.client = client
        self.play = play
        self.showsViewPodcast = showsViewPodcast
        self.navigate = navigate
    }

    var body: some View {
        switch self.item {
        case let .song(song):
            SongContextMenu(song: song, client: self.client, play: self.play, navigate: self.navigate)
        case let .album(album), let .audiobook(album):
            self.albumItems(album)
        case let .playlist(playlist) where playlist.resolvedMoodCategoryEndpoint == nil:
            self.playlistItems(playlist)
        case .playlist:
            EmptyView()
        case let .artist(artist):
            let isProfile = artist.profileKind == .profile
            self.browseItems(
                artist,
                title: isProfile ? String(localized: "View Profile") : String(localized: "View Artist"),
                systemImage: isProfile ? "person.crop.circle" : "person"
            )
        case let .podcastShow(show):
            self.browseItems(show, title: String(localized: "View Podcast"), systemImage: "mic.fill")
        case let .episode(episode):
            self.episodeItems(episode)
        }
    }

    @ViewBuilder
    private func browseItems(_ value: some Hashable, title: String, systemImage: String) -> some View {
        ContextMenuNavigationButton(value: value, title: title, systemImage: systemImage, navigate: self.navigate)
        Divider()
        FavoritesContextMenu(item: self.item)
        ShareContextMenu.menuItem(for: self.item)
    }

    @ViewBuilder
    private var playButton: some View {
        if let play {
            Button(action: play) {
                Label(String(localized: "Play"), systemImage: "play.fill")
            }
            Divider()
        }
    }

    @ViewBuilder
    private func albumItems(_ album: Album) -> some View {
        let isAudiobook = if case .audiobook = self.item {
            true
        } else {
            false
        }
        ContextMenuNavigationButton(
            value: album.detailPlaylist(),
            title: isAudiobook ? String(localized: "View Audiobook") : String(localized: "View Album"),
            systemImage: isAudiobook ? "books.vertical" : "square.stack",
            navigate: self.navigate
        )
        Divider()
        if let client {
            Button {
                AlbumPlaybackActions.playAlbum(album, client: client, playerService: self.playerService)
            } label: {
                Label(String(localized: "Play"), systemImage: "play.fill")
            }
            QueueContextMenuButtons(
                playNext: { AlbumPlaybackActions.addAlbumToQueueNext(album, client: client, playerService: self.playerService) },
                addToQueue: { AlbumPlaybackActions.addAlbumToQueueLast(album, client: client, playerService: self.playerService) }
            )
            Divider()
        }
        FavoritesContextMenu(item: self.item)
        ShareContextMenu.menuItem(for: self.item)
    }

    @ViewBuilder
    private func playlistItems(_ playlist: Playlist) -> some View {
        ContextMenuNavigationButton(
            value: playlist,
            title: String(localized: "View Playlist"),
            systemImage: "music.note.list",
            navigate: self.navigate
        )
        Divider()
        if let client, SongActionsHelper.canQuickPlayPlaylist(playlist) {
            Button {
                SongActionsHelper.playPlaylist(playlist, client: client, playerService: self.playerService)
            } label: {
                Label(String(localized: "Play"), systemImage: "play.fill")
            }
            Divider()
        }
        if let client, self.authService.hasPersonalAccount, playlist.supportsLibraryToggle {
            let isInLibrary = self.libraryViewModel?.isInLibrary(playlistId: playlist.id) ?? false
            Button {
                self.setPlaylist(playlist, inLibrary: !isInLibrary, client: client)
            } label: {
                Label(
                    isInLibrary ? String(localized: "Remove from Library") : String(localized: "Add to Library"),
                    systemImage: isInLibrary ? "minus.circle" : "plus.circle"
                )
            }
            .disabled(self.isUpdatingLibrary || LibraryMutationActions.isPlaylistMutationPending(playlistId: playlist.id))
        }
        FavoritesContextMenu(item: self.item)
        ShareContextMenu.menuItem(for: self.item)
    }

    @ViewBuilder
    private func episodeItems(_ episode: PodcastEpisode) -> some View {
        self.playButton
        QueueContextMenuButtons(song: episode.playbackSong, playerService: self.playerService)
        Divider()
        ShareContextMenu.menuItem(for: self.item)
        if self.showsViewPodcast, let showBrowseId = episode.showBrowseId, let showTitle = episode.showTitle {
            Divider()
            ContextMenuNavigationButton(
                value: PodcastShow(
                    id: showBrowseId,
                    title: showTitle,
                    author: nil,
                    description: nil,
                    thumbnailURL: episode.thumbnailURL,
                    episodeCount: nil
                ),
                title: String(localized: "View Podcast"),
                systemImage: "mic.fill",
                navigate: self.navigate
            )
        }
    }

    private func setPlaylist(_ playlist: Playlist, inLibrary: Bool, client: any YTMusicClientProtocol) {
        guard !self.isUpdatingLibrary else { return }
        self.isUpdatingLibrary = true
        let owner = self.playerService.library.accountMutationOwner
        Task {
            defer { self.isUpdatingLibrary = false }
            do {
                try await LibraryMutationActions.setPlaylist(playlist, inLibrary: inLibrary, client: client)
                guard self.playerService.acceptsAccountMutationOwner(owner) else { return }
                HapticService.success()
            } catch is CancellationError {
                return
            } catch {
                guard self.playerService.acceptsAccountMutationOwner(owner) else { return }
                SongActionsHelper.presentLibraryUpdateError(error)
            }
        }
    }
}

extension ItemContextMenu {
    init(album: Album, client: any YTMusicClientProtocol, isAudiobook: Bool = false, navigate: ContextMenuNavigate? = nil) {
        self.init(item: isAudiobook ? ContextMenuItem.audiobook(album) : ContextMenuItem.album(album), client: client, navigate: navigate)
    }

    init(playlist: Playlist, client: any YTMusicClientProtocol, navigate: ContextMenuNavigate? = nil) {
        self.init(item: ContextMenuItem.playlist(playlist), client: client, navigate: navigate)
    }

    init(artist: Artist, navigate: ContextMenuNavigate? = nil) {
        self.init(item: ContextMenuItem.artist(artist), navigate: navigate)
    }

    init(show: PodcastShow, navigate: ContextMenuNavigate? = nil) {
        self.init(item: ContextMenuItem.podcastShow(show), navigate: navigate)
    }

    init(
        episode: PodcastEpisode,
        play: (() -> Void)? = nil,
        showsViewPodcast: Bool = true,
        navigate: ContextMenuNavigate? = nil
    ) {
        self.init(item: ContextMenuItem.episode(episode), play: play, showsViewPodcast: showsViewPodcast, navigate: navigate)
    }

    init(
        item: HomeSectionItem,
        client: any YTMusicClientProtocol,
        play: (() -> Void)? = nil,
        navigate: ContextMenuNavigate? = nil
    ) {
        self.init(item: ContextMenuItem(item), client: client, play: play, navigate: navigate)
    }

    init(
        item: SearchResultItem,
        client: any YTMusicClientProtocol,
        play: (() -> Void)? = nil,
        navigate: ContextMenuNavigate? = nil
    ) {
        self.init(item: ContextMenuItem(item), client: client, play: play, navigate: navigate)
    }

    init(
        item: FavoriteItem,
        client: (any YTMusicClientProtocol)?,
        play: (() -> Void)? = nil,
        navigate: ContextMenuNavigate? = nil
    ) {
        self.init(item: ContextMenuItem(item), client: client, play: play, navigate: navigate)
    }
}
