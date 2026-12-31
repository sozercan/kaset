import SwiftUI

@available(macOS 26.0, *)
struct PlaylistDetailView: View {
    struct RefinementRemovalOutcome: Equatable {
        let remainingRemovals: [String]
        let removedAny: Bool
        let cancelled: Bool
        let errorMessage: String?
    }

    let playlist: Playlist
    @State private var viewModel: PlaylistDetailViewModel
    @State private var showRefineSheet = false
    @State private var showsSearch = false
    @State private var searchQuery = ""
    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService
    @Environment(\.libraryViewModel) private var libraryViewModel: LibraryViewModel?

    init(playlist: Playlist, viewModel: PlaylistDetailViewModel) {
        self.playlist = playlist
        _viewModel = State(initialValue: viewModel)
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
                    self.contentView(detail)
                } else {
                    ErrorView(title: String(localized: "Unable to load playlist"), message: String(localized: "Playlist not found")) {
                        Task { await self.viewModel.load() }
                    }
                }
            case let .error(error):
                ErrorView(error: error) {
                    Task { await self.viewModel.load() }
                }
            }
        }
        .accentBackground(
            from: detail?.thumbnailURL?.highQualityThumbnailURL,
            preview: self.playlist.thumbnailURL?.highQualityThumbnailURL
        )
        .navigationTitle(detail?.displayTitle(for: self.playlist) ?? self.playlist.title)
        .visibleMusicPage(.album(self.playlist), albumIDs: albumIDs)
        .toolbarBackgroundVisibility(.hidden, for: .automatic)
        .playerBarSafeArea {
            switch self.viewModel.loadingState {
            case .error:
                EmptyView()
            default:
                PlayerBar()
                    .environment(\.playerBarCurrentAlbumIDs, albumIDs)
            }
        }
        .task(id: self.viewModel.loadingState == .idle) {
            guard self.viewModel.loadingState == .idle else { return }
            await self.viewModel.ensureLoaded()
        }
        .refreshable {
            await self.viewModel.refresh()
        }
        .sheet(isPresented: self.$showRefineSheet) {
            if let detail = self.viewModel.playlistDetail {
                RefinePlaylistSheet(tracks: detail.tracks, canApplyRemovals: detail.canDelete) { removals in
                    await Self.applyPlaylistRefinementRemovals(
                        removals,
                        detail: detail,
                        viewModel: self.viewModel,
                        libraryViewModel: self.libraryViewModel
                    )
                }
                .withoutDeepColor()
            }
        }
    }

    static func applyPlaylistRefinementRemovals(
        _ removalVideoIDs: [String],
        detail: PlaylistDetail,
        viewModel: PlaylistDetailViewModel,
        libraryViewModel: LibraryViewModel?
    ) async -> RefinementRemovalOutcome {
        var counts = removalVideoIDs.reduce(into: [:]) { $0[$1, default: 0] += 1 }
        let removable = detail.tracks.filter { track in
            guard track.playlistSetVideoId != nil, let count = counts[track.videoId], count > 0 else { return false }
            counts[track.videoId] = count - 1
            return true
        }
        let failure = { (message: String) in
            RefinementRemovalOutcome(remainingRemovals: removalVideoIDs, removedAny: false, cancelled: false, errorMessage: message)
        }
        guard detail.canDelete else { return failure(String(localized: "This playlist cannot be edited.")) }
        guard !removable.isEmpty else { return failure(String(localized: "Selected tracks cannot be removed from this playlist.")) }
        var failed: [String] = []
        for track in removable {
            do {
                if try await !viewModel.removeTrack(track) {
                    failed.append(track.videoId)
                }
            } catch {
                return RefinementRemovalOutcome(remainingRemovals: [], removedAny: false, cancelled: true, errorMessage: nil)
            }
        }
        let removedAny = failed.count < removable.count
        if removedAny {
            libraryViewModel?.markNeedsReloadOnActivation()
        }
        return RefinementRemovalOutcome(
            remainingRemovals: failed,
            removedAny: removedAny,
            cancelled: false,
            errorMessage: failed.isEmpty ? nil : String(localized: "Could not remove all suggested tracks from the playlist.")
        )
    }

    static func fallbackAlbum(_ detail: PlaylistDetail) -> Album {
        Album(
            id: detail.id,
            title: detail.title,
            artists: detail.author.map { [$0] } ?? [],
            thumbnailURL: detail.thumbnailURL,
            year: nil,
            trackCount: detail.trackCount ?? detail.tracks.count,
            libraryTargetId: detail.libraryTargetId
        )
    }

    private func contentView(_ detail: PlaylistDetail) -> some View {
        PlaylistTrackSearch(
            source: PlaylistTrackFilter.Source(tracks: detail.tracks, fallbackArtist: detail.author?.name, fallbackAlbum: detail.isAlbum ? detail.title : nil),
            model: self.viewModel, query: self.$searchQuery,
            header: { rows, ready in
                self.header(detail, rows: rows, ready: ready) { index in
                    self.playAndLoadFullPlaylist(detail.tracks, startingAt: index, detail: detail)
                }
                .padding(.bottom, 28)
            },
            rows: { self.trackRows(detail, rows: $0) }
        )
        .topFade(style: .contentMask)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    func header(_ detail: PlaylistDetail, rows: PlaylistRows = .all, ready: Bool = true, play: @escaping (Int) -> Void) -> PlaylistDetailHeader {
        let firstPlayableIndex: Int? = switch rows {
        case .all: detail.tracks.firstIndex(where: \.isPlayable)
        case let .matches(indices): indices.firstIndex { detail.tracks[$0].isPlayable }
        }
        return PlaylistDetailHeader(
            playlist: self.playlist,
            detail: detail,
            client: self.viewModel.client,
            hasPlayableTracks: ready && firstPlayableIndex != nil,
            playableTracks: {
                switch rows {
                case .all: self.playableTracks(detail.tracks, detail: detail)
                case let .matches(indices): self.playableTracks(indices.map { detail.tracks[$0] }, detail: detail)
                }
            },
            onPlay: {
                guard let firstPlayableIndex else { return }
                switch rows {
                case .all: play(firstPlayableIndex)
                case let .matches(indices): self.playMatches(indices, at: firstPlayableIndex, detail: detail)
                }
            },
            onShuffle: {
                if case let .matches(indices) = rows {
                    guard let firstPlayableIndex else { return }
                    self.playMatches(indices, at: firstPlayableIndex, detail: detail, shuffled: true)
                    return
                }
                PlaylistPlaybackActions.shuffleLoadedPlaylist(self.viewModel, playerService: self.playerService) {
                    self.playableTracks($0.tracks, detail: $0)
                }
            },
            onRefine: { self.showRefineSheet = true },
            matchCount: rows.matchCount,
            editingSearch: self.$showsSearch,
            searchQuery: self.$searchQuery
        )
    }
}

@available(macOS 26.0, *)
extension PlaylistDetailView {
    @ViewBuilder
    private func trackRows(_ detail: PlaylistDetail, rows: PlaylistRows) -> some View {
        switch rows {
        case .all:
            ForEach(detail.tracks.enumerated(), id: \.offset) { index, _ in
                self.row(detail, index: index, divider: index < detail.tracks.count - 1) {
                    self.playAndLoadFullPlaylist(detail.tracks, startingAt: index, detail: detail)
                }
                .onAppear { self.viewModel.loadMoreIfNeeded(appearingAt: index, of: detail.tracks.count) }
            }
        case let .matches(matches):
            ForEach(matches.enumerated(), id: \.element) { position, index in
                self.row(detail, index: index, divider: position < matches.count - 1) {
                    self.playMatches(matches, at: position, detail: detail)
                }
            }
        }
        if self.viewModel.loadingState == .loadingMore {
            ProgressView().controlSize(.small).padding().frame(maxWidth: .infinity)
        }
    }

    private func row(_ detail: PlaylistDetail, index: Int, divider: Bool, play: @escaping () -> Void) -> some View {
        let albumArtists = TrackArtistSubtitle.cleaned(detail.author).flatMap { detail.isAlbum && $0.hasNavigableId ? [$0.name] : nil } ?? []
        let author = TrackArtistSubtitle.cleaned(detail.author)
        let canRemove = !self.viewModel.isRemovingTrack && detail.canDelete && !detail.isAlbum && !detail.isUploadedSongs
        let track = detail.tracks[index]
        let artists = TrackArtistSubtitle.unique(track.artists)
        let fallbackName = TrackArtistSubtitle.cleanedName(detail.author?.name)
        let names = artists.isEmpty ? [fallbackName].compactMap(\.self) : artists.map(\.name)
        let linkedAuthor = author.flatMap { $0.hasNavigableId && $0.name == fallbackName ? [$0] : nil }
        return VStack(spacing: 0) {
            PlaylistTrackRow(
                track: track,
                index: index,
                isAlbum: detail.isAlbum,
                subtitle: names.isEmpty ? nil : names.joined(separator: ", "),
                artists: artists.isEmpty ? linkedAuthor ?? [] : artists,
                showsArtists: !(detail.isAlbum && TrackArtistSubtitle.isRedundant(trackArtists: names, albumArtists: albumArtists)),
                allowsLikeActions: self.authService.hasPersonalAccount,
                onPlay: play
            ) {
                self.trackContextMenu(track, detail: detail, canRemove: canRemove, play: play)
            }
            .staggeredAppearance(index: min(index, 10))
            if divider {
                ArtworkDivider().padding(.leading, detail.isAlbum ? 40 : 96)
            }
        }
    }

    private func playMatches(_ matches: [Int], at position: Int, detail: PlaylistDetail, shuffled: Bool = false) {
        let tracks = matches.map { detail.tracks[$0] }
        guard tracks[position].isPlayable else { return }
        let start = tracks.prefix(position).filter(\.isPlayable).count
        let songs = self.playableTracks(tracks, detail: detail)
        PlaylistPlaybackActions.playMatches(songs, startingAt: start, shuffled: shuffled, playerService: self.playerService)
    }

    @ViewBuilder
    private func trackContextMenu(_ track: Song, detail: PlaylistDetail, canRemove: Bool, play: @escaping () -> Void) -> some View {
        if track.isPlayable {
            SongContextMenu(song: track, client: self.viewModel.client, play: play, showsGoToAlbum: !detail.isAlbum)
        }
        if canRemove, track.playlistSetVideoId != nil {
            if track.isPlayable {
                Divider()
            }
            Button(role: .destructive) {
                Task { try? await self.viewModel.removeTrack(track) }
            } label: {
                Label(String(localized: "Remove from Playlist"), systemImage: "minus.circle")
            }
        }
    }

    func playableTracks(_ tracks: [Song], fallbackArtist: String?, fallbackAlbum: Album? = nil) -> [Song] {
        QueueSongMetadata.songsForQueue(tracks.filter(\.isPlayable), fallbackArtist: fallbackArtist, fallbackAlbum: fallbackAlbum)
    }

    private func playableTracks(_ tracks: [Song], detail: PlaylistDetail) -> [Song] {
        self.playableTracks(tracks, fallbackArtist: detail.author?.name, fallbackAlbum: Self.fallbackAlbum(detail))
    }

    private func playAndLoadFullPlaylist(_ tracks: [Song], startingAt index: Int, detail: PlaylistDetail) {
        guard tracks.indices.contains(index), tracks[index].isPlayable else { return }
        let initial = self.playableTracks(tracks, detail: detail)
        let startIndex = tracks[...index].filter(\.isPlayable).count - 1
        let intent = self.playerService.beginMusicPlaybackIntent()
        Task {
            guard let loadGeneration = await self.playerService.playQueue(
                initial,
                startingAt: startIndex,
                deferringSmartShuffleFill: self.viewModel.hasMore,
                intent: intent
            ) else { return }
            await self.viewModel.loadAllRemaining()
            await self.viewModel.waitForTrackRemovalToFinish()
            guard self.playerService.queueLoader.isCurrentQueueLoad(loadGeneration) else { return }
            let fullTracks = self.playableTracks(self.viewModel.playlistDetail?.tracks ?? [], detail: detail)
            self.playerService.queueLoader.appendOriginalTracks(PlaylistPlaybackActions.remainingTracks(after: initial, in: fullTracks))
            await self.playerService.queueLoader.endQueueLoading(loadGeneration)
        }
    }
}
