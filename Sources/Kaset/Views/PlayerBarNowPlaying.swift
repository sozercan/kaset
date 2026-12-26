import SwiftUI

struct PlayerBarNowPlaying: View {
    let isCompact: Bool

    @Environment(\.mainWindowScale) private var scale
    @Environment(AuthService.self) private var authService
    @Environment(PlayerService.self) private var playerService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.deepColorTheme) private var theme
    @Environment(\.playerBarNavigationAction) private var navigation
    @Environment(\.playerBarCurrentAlbumIDs) private var routeAlbumIDs
    @Environment(\.playerBarCurrentArtistID) private var routeArtistID

    @State private var settings = SettingsManager.shared
    @State private var links = NowPlayingLinks(track: nil)
    @State private var pending: NowPlayingLinks.Kind?

    var body: some View {
        HStack(spacing: self.scale.scaled(8)) {
            self.artwork
            if self.isCompact {
                PlayerBarIconButton(
                    action: self.openFullScreenPlayer,
                    accessibilityID: AccessibilityID.PlayerBar.nowPlayingButton,
                    accessibilityLabel: String(localized: "Now Playing")
                ) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").windowFont(size: 14)
                }
                .disabled(self.track == nil)
            } else {
                self.details.frame(width: self.scale.scaled(110), alignment: .leading)
            }
            self.ratingButtons
        }
        .padding(.leading, self.scale.scaled(14))
        .padding(.vertical, self.scale.scaled(10))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contextMenu {
            if let track = self.track {
                self.songMenu(for: track)
            }
        }
        .task(id: self.track?.videoId) { await self.prefetchLinks() }
        .task(id: self.pending) { await self.openPending() }
        .onChange(of: self.playerService.artistNavigationRequest) { _, request in
            guard let request, self.playerService.presentation.consumeArtistNavigationRequest(request) else { return }
            self.open(.artist)
        }
    }

    private var track: Song? {
        self.playerService.currentTrack
    }

    private var artwork: some View {
        let canOpen = self.canOpen(.album)
        return PlayerBarArtworkView(
            width: self.scale.scaled(32),
            height: self.scale.scaled(32),
            cornerRadius: self.scale.scaled(6),
            showsHoverOverlay: self.track != nil && (canOpen || self.isOnAlbumRoute),
            isLoading: self.pending == .album
        ) {
            if let track = self.track {
                SongThumbnailView(song: track, size: self.scale.scaled(32), cornerRadius: self.scale.scaled(6))
            } else {
                RoundedRectangle(cornerRadius: self.scale.scaled(6), style: .continuous)
                    .fill(.quaternary)
                    .overlay { CassetteIcon(size: self.scale.scaled(18)).foregroundStyle(.artworkSecondary) }
            }
        }
        .onTapGesture { self.open(.album) }
        .accessibilityAddTraits(canOpen ? .isButton : [])
        .accessibilityAction { self.open(.album) }
        .playerBarAccessibility(id: AccessibilityID.PlayerBar.thumbnail, label: canOpen ? String(localized: "Go to Album") : nil)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: self.scale.scaled(4)) {
            PlayerBarMarqueeText(
                text: self.track?.title ?? String(localized: "Not Playing"),
                font: .systemFont(ofSize: self.scale.scaled(13), weight: self.theme == nil ? .regular : .semibold),
                color: self.theme?.accent.nsColor ?? .labelColor,
                height: self.scale.scaled(13),
                reduceMotion: self.reduceMotion
            )
            .id(self.track.map { "\($0.videoId)|\($0.title)" })
            .overlay {
                Button(action: self.openFullScreenPlayer) {
                    Color.clear.contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(self.track == nil)
                .accessibilityLabel(String(localized: "Now Playing"))
                .help(String(localized: "Now Playing"))
            }
            .accessibilityIdentifier(AccessibilityID.PlayerBar.trackTitle)

            PlayerBarMetadataButton(
                text: self.artistName,
                isEnabled: self.canOpen(.artist),
                isLoading: self.pending == .artist,
                accessibilityIdentifier: AccessibilityID.PlayerBar.trackArtist
            ) { self.open(.artist) }
        }
        .frame(height: self.scale.scaled(29), alignment: .leading)
    }

    @ViewBuilder
    private var ratingButtons: some View {
        let showsLike = !self.settings.hiddenPlayerBarControls.contains(.like)
        let showsDislike = !self.settings.hiddenPlayerBarControls.contains(.dislike)
        if self.authService.hasPersonalAccount, showsLike || showsDislike {
            HStack(spacing: self.scale.scaled(6)) {
                if showsLike {
                    PlayerControlButton(control: .like(self.playerService))
                        .accessibilityIdentifier(AccessibilityID.PlayerBar.likeButton)
                }
                if showsDislike {
                    PlayerControlButton(control: .dislike(self.playerService))
                        .accessibilityIdentifier(AccessibilityID.PlayerBar.dislikeButton)
                }
            }
            .contextMenu {
                PlayerBarCustomizationMenu(hiddenControls: self.$settings.hiddenPlayerBarControls)
            }
        }
    }

    private var artistName: String {
        guard let track = self.track else { return String(localized: "Kaset") }
        return track.artistsDisplay.isEmpty ? String(localized: "Unknown Artist") : track.artistsDisplay
    }

    private var isOnAlbumRoute: Bool {
        guard let album = self.links.album else { return !self.routeAlbumIDs.isEmpty }
        return PlayerBarCurrentRoute.isAlbum(album, in: self.routeAlbumIDs)
    }

    private func isOnRoute(_ kind: NowPlayingLinks.Kind) -> Bool {
        switch kind {
        case .artist: self.links.artist.map { PlayerBarCurrentRoute.isArtist($0, routeArtistID: self.routeArtistID) } ?? false
        case .album: self.isOnAlbumRoute
        }
    }

    private func canOpen(_ kind: NowPlayingLinks.Kind) -> Bool {
        guard let track = self.track, self.isNavigable(kind), !self.isOnRoute(kind) else { return false }
        let known = kind == .artist ? self.links.artist != nil : self.links.album != nil
        return known || (NowPlayingLinks.primaryArtistName(of: track) != nil && self.playerService.ytMusicClient != nil)
    }

    private func isNavigable(_ kind: NowPlayingLinks.Kind) -> Bool {
        kind == .artist ? self.navigation.openArtist != nil : self.navigation.openAlbum != nil
    }

    private func open(_ kind: NowPlayingLinks.Kind) {
        guard self.canOpen(kind), self.pending == nil else { return }
        HapticService.toggle()
        self.pending = kind
    }

    private func openPending() async {
        guard let kind = self.pending, let track = self.track else { return }
        defer { self.pending = nil }
        var resolved = self.links
        if kind == .artist, resolved.artist == nil, let client = self.playerService.ytMusicClient {
            resolved.artist = await NowPlayingLinks.resolveArtist(for: track, client: client)
        } else if kind == .album, resolved.album == nil, let client = self.playerService.ytMusicClient {
            resolved.album = await NowPlayingLinks.resolveAlbum(for: track, client: client)
        }
        guard !Task.isCancelled, resolved.videoId == track.videoId, self.links.videoId == track.videoId else { return }
        self.links.artist = self.links.artist ?? resolved.artist
        self.links.album = self.links.album ?? resolved.album
        guard !self.isOnRoute(kind) else { return }
        switch kind {
        case .artist: self.links.artist.map { self.navigation.openArtist?($0) }
        case .album: self.links.album.map { self.navigation.openAlbum?($0) }
        }
    }

    private func prefetchLinks() async {
        var links = NowPlayingLinks(track: self.track)
        self.links = links
        guard let track = self.track, let client = self.playerService.ytMusicClient,
              NowPlayingLinks.primaryArtistName(of: track) != nil
        else { return }
        if links.artist == nil, self.isNavigable(.artist) {
            links.artist = await NowPlayingLinks.resolveArtist(for: track, client: client)
        }
        if links.album == nil, self.isNavigable(.album) {
            links.album = await NowPlayingLinks.resolveAlbum(for: track, client: client)
        }
        guard !Task.isCancelled else { return }
        self.links = links
    }

    private func songMenu(for track: Song) -> some View {
        SongContextMenu(
            song: track,
            client: self.playerService.ytMusicClient,
            libraryToggle: SongLibraryToggle(
                isInLibrary: self.playerService.currentTrackInLibrary,
                toggle: { self.playerService.library.toggleLibraryStatus() }
            ),
            showsGoToArtist: self.navigation.openArtist != nil
                && !(track.artists.first(where: \.hasNavigableId).map { PlayerBarCurrentRoute.isArtist($0, routeArtistID: self.routeArtistID) } ?? false),
            showsGoToAlbum: self.navigation.openAlbum != nil
                && !(track.album.map { PlayerBarCurrentRoute.isAlbum($0.detailPlaylist(), in: self.routeAlbumIDs) } ?? false),
            navigate: { destination in
                HapticService.toggle()
                if let artist = destination as? Artist {
                    self.navigation.openArtist?(artist)
                } else if let album = destination as? Playlist {
                    self.navigation.openAlbum?(album)
                }
            }
        )
    }

    private func openFullScreenPlayer() {
        guard self.track != nil else { return }
        HapticService.toggle()
        withAnimation(AppAnimation.standard) {
            self.playerService.showFullScreenPlayer = true
        }
    }
}
