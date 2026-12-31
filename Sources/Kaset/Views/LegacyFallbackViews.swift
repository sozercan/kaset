import SwiftUI

struct SimplePlaylistDetailView: View {
    let playlist: Playlist
    @State private var viewModel: PlaylistDetailViewModel
    @Environment(PlayerService.self) private var playerService

    init(playlist: Playlist, viewModel: PlaylistDetailViewModel) {
        self.playlist = playlist
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        let detail = self.viewModel.playlistDetail
        let albumIDs = PlayerBarCurrentRoute.albumIDs(for: self.playlist, detail: detail)
        Group {
            switch self.viewModel.loadingState {
            case .idle, .loading:
                LoadingView(String(localized: "Loading playlist..."))
            case .loaded, .loadingMore:
                if let detail {
                    self.content(detail)
                } else {
                    ErrorView(title: String(localized: "Unable to load playlist"), message: String(localized: "Playlist not found")) {
                        Task { await self.viewModel.load() }
                    }
                }
            case let .error(error):
                ErrorView(error: error) { Task { await self.viewModel.load() } }
            }
        }
        .topFade(style: .themeOnly)
        .deepColorPage(artwork: [detail?.thumbnailURL, self.playlist.thumbnailURL].map { $0?.highQualityThumbnailURL })
        .navigationTitle(detail?.displayTitle(for: self.playlist) ?? self.playlist.title)
        .visibleMusicPage(.album(self.playlist), albumIDs: albumIDs)
        .playerBarSafeArea {
            if !self.viewModel.loadingState.isError {
                PlayerBar()
                    .environment(\.playerBarCurrentAlbumIDs, albumIDs)
            }
        }
        .task(id: self.viewModel.loadingState == .idle) {
            guard self.viewModel.loadingState == .idle else { return }
            await self.viewModel.ensureLoaded()
        }
        .refreshable { await self.viewModel.refresh() }
    }

    private func content(_ detail: PlaylistDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                self.header(detail)
                VStack(spacing: 0) {
                    ForEach(Array(detail.tracks.enumerated()), id: \.offset) { index, track in
                        self.row(track, index: index, in: detail.tracks)
                        Divider().opacity(0.2)
                    }
                    if self.viewModel.loadingState == .loadingMore {
                        ProgressView().controlSize(.small).padding()
                    }
                }
            }
            .padding([.horizontal, .top], 20)
            .padding(.bottom, 100)
            .deepColorText()
        }
    }

    private func header(_ detail: PlaylistDetail) -> some View {
        let playable = detail.tracks.filter(\.isPlayable)
        return HStack(alignment: .top, spacing: 20) {
            Self.artwork(detail.thumbnailURL, size: 220, radius: 8)
            VStack(alignment: .leading, spacing: 8) {
                Text(detail.displayTitle(for: self.playlist)).font(.largeTitle.bold())
                if let author = detail.author?.name {
                    Text(author).foregroundStyle(.artworkSecondary)
                }
                Text(detail.trackCountDisplay).font(.subheadline).foregroundStyle(.artworkSecondary)
                HStack(spacing: 10) {
                    Button(String(localized: "Play"), systemImage: "play.fill") {
                        Task { await self.playerService.playQueue(playable, startingAt: 0) }
                    }
                    .buttonStyle(.borderedProminent)
                    Button(String(localized: "Shuffle"), systemImage: "shuffle") {
                        if !self.playerService.shuffleEnabled {
                            self.playerService.toggleShuffle()
                        }
                        Task { await self.playerService.playQueue(playable, startingAt: 0) }
                    }
                    .buttonStyle(.bordered)
                }
                .disabled(playable.isEmpty)
                .padding(.top, 6)
            }
            Spacer()
        }
    }

    private func row(_ track: Song, index: Int, in tracks: [Song]) -> some View {
        Button {
            self.play(index, in: tracks)
        } label: {
            HStack(spacing: 12) {
                Text("\(index + 1)").font(.callout.monospacedDigit()).foregroundStyle(.artworkSecondary).frame(width: 28, alignment: .trailing)
                Self.artwork(track.thumbnailURL, size: 36, radius: 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).lineLimit(1)
                    Text(track.artistsDisplay).font(.caption).foregroundStyle(.artworkSecondary).lineLimit(1)
                }
                Spacer()
                if track.duration != nil {
                    Text(track.durationDisplay).font(.caption.monospacedDigit()).foregroundStyle(.artworkSecondary)
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!track.isPlayable)
        .opacity(track.isPlayable ? 1 : 0.5)
        .contextMenu {
            if track.isPlayable {
                SongContextMenu(
                    song: track,
                    client: self.viewModel.client,
                    play: { self.play(index, in: tracks) },
                    showsGoToAlbum: self.viewModel.playlistDetail?.isAlbum != true
                )
            }
        }
        .onAppear { self.viewModel.loadMoreIfNeeded(appearingAt: index, of: tracks.count) }
    }

    private func play(_ index: Int, in tracks: [Song]) {
        guard tracks.indices.contains(index), tracks[index].isPlayable else { return }
        let start = tracks[...index].filter(\.isPlayable).count - 1
        Task { await self.playerService.playQueue(tracks.filter(\.isPlayable), startingAt: start) }
    }

    private static func artwork(_ url: URL?, size: CGFloat, radius: CGFloat) -> some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.2) }
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: radius))
    }
}

private extension LoadingState {
    var isError: Bool {
        if case .error = self {
            true
        } else {
            false
        }
    }
}

struct SimpleLyricsView: View {
    @Environment(PlayerService.self) private var playerService
    @Environment(SyncedLyricsService.self) private var syncedLyricsService

    let client: any YTMusicClientProtocol
    var showsHeader = true
    var preferredWidth: CGFloat? = 280
    var showsPanel = true

    @State private var isLoadingFallback = false

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            VStack(spacing: 0) {
                if self.showsHeader {
                    Text(String(localized: "Lyrics")).font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding()
                    Divider().opacity(0.3)
                }
                self.content.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: self.preferredWidth)
            .compatGlass(interactive: true, in: .rect(cornerRadius: 20), isEnabled: self.showsPanel)
        }
        .task(id: self.playerService.currentTrack?.videoId) { await self.loadLyrics() }
        .onChange(of: self.syncedLyricsService.currentLyrics) { _, lyrics in self.updateLyricsTimeline(for: lyrics) }
        .onAppear {
            self.playerService.lyricsTimeline.acquireLease()
            self.updateLyricsTimeline(for: self.syncedLyricsService.currentLyrics)
        }
        .onDisappear { self.playerService.lyricsTimeline.releaseLease() }
        .accessibilityIdentifier(AccessibilityID.Lyrics.fallbackPanel)
    }

    @ViewBuilder
    private var content: some View {
        if self.playerService.currentTrack == nil {
            Self.message("play.circle", String(localized: "No Song Playing"), String(localized: "Play a song to view its lyrics here."))
        } else if self.syncedLyricsService.isLoading || self.isLoadingFallback {
            VStack(spacing: 16) {
                ProgressView().frame(width: 20, height: 20)
                Text(String(localized: "Loading lyrics...")).font(.subheadline).foregroundStyle(.artworkSecondary)
            }
        } else {
            switch self.syncedLyricsService.currentLyrics {
            case let .synced(synced):
                SyncedLyricsDisplayView(
                    lyrics: synced,
                    currentLineIndex: self.playerService.currentLyricsLineIndex,
                    displayTimeMs: self.playerService.currentLyricsDisplayTimeMs
                ) { timeMs in
                    Task { await self.playerService.seek(to: Double(timeMs) / 1000.0) }
                }
            case let .plain(plain):
                Self.plainLyrics(plain)
            case .unavailable:
                Self.message("music.note", String(localized: "No Lyrics Available"), String(localized: "There aren't any lyrics available for this song."))
            }
        }
    }

    private static func plainLyrics(_ lyrics: Lyrics) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(lyrics.text).font(.system(size: 15, weight: .medium)).lineSpacing(8).textSelection(.enabled).padding(.vertical, 20)
                if let source = lyrics.source {
                    Divider()
                    Text(source).font(.caption).foregroundStyle(.artworkTertiary).padding(.vertical, 12)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private static func message(_ icon: String, _ title: String, _ detail: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(.artworkTertiary)
            Text(title).font(.headline).foregroundStyle(.artworkSecondary)
            Text(detail).font(.subheadline).foregroundStyle(.artworkTertiary).multilineTextAlignment(.center).padding(.horizontal, 24)
        }
    }

    private func updateLyricsTimeline(for result: LyricResult) {
        self.playerService.currentLyricsLineIndex = nil
        self.playerService.currentLyricsDisplayTimeMs = nil
        if case let .synced(synced) = result {
            self.playerService.lyricsTimeline.start(lineRanges: synced.lineRanges)
        } else {
            self.playerService.lyricsTimeline.stop()
        }
    }

    private func loadLyrics() async {
        self.isLoadingFallback = false
        guard let track = self.playerService.currentTrack else { return }
        if SettingsManager.shared.syncedLyricsEnabled {
            await self.syncedLyricsService.fetchLyrics(for: LyricsSearchInfo(
                title: track.title, artist: track.artistsDisplay, album: track.album?.title, duration: track.duration, videoId: track.videoId
            ))
        } else {
            self.syncedLyricsService.currentLyrics = .unavailable
        }
        guard !Task.isCancelled, case .unavailable = self.syncedLyricsService.currentLyrics else { return }
        self.isLoadingFallback = true
        defer {
            if !Task.isCancelled {
                self.isLoadingFallback = false
            }
        }
        do {
            let lyrics = try await self.client.getLyrics(videoId: track.videoId)
            guard !Task.isCancelled else { return }
            self.syncedLyricsService.fallbackToPlainLyrics(lyrics, videoId: track.videoId)
        } catch {
            DiagnosticsLogger.api.error("Failed to load plain lyrics fallback: \(error.localizedDescription)")
        }
    }
}
