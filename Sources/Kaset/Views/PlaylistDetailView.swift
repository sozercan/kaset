import SwiftUI

@available(macOS 26.0, *)
struct PlaylistDetailView: View {
    struct RefinementRemovalOutcome: Equatable {
        let remainingRemovals: [String]
        let removedAny: Bool
        let cancelled: Bool
        let errorMessage: String?
    }

    @State private var viewModel: PlaylistDetailViewModel
    @State private var showRefineSheet = false
    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService
    @Environment(\.libraryViewModel) private var libraryViewModel: LibraryViewModel?

    init(viewModel: PlaylistDetailViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        let detail = self.viewModel.playlistDetail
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
            from: detail?.collection.thumbnailURL?.highQualityThumbnailURL,
            preview: self.viewModel.collection.thumbnailURL?.highQualityThumbnailURL
        )
        .navigationTitle(self.viewModel.collection.title)
        .toolbarBackgroundVisibility(.hidden, for: .automatic)
        .playerBarSafeArea {
            switch self.viewModel.loadingState {
            case .error:
                EmptyView()
            default:
                PlayerBar()
                    .environment(
                        \.playerBarCurrentAlbumIDs,
                        PlayerBarCurrentRoute.albumIDs(for: self.viewModel.collection, detail: detail)
                    )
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
                RefinePlaylistSheet(tracks: detail.tracks, canApplyRemovals: detail.collection.canDelete) { removals in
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
        detail: TrackCollectionDetail,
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
        guard detail.collection.canDelete else { return failure(String(localized: "This playlist cannot be edited.")) }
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

    private func contentView(_ detail: TrackCollectionDetail) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PlaylistDetailHeader(
                    detail: detail,
                    client: self.viewModel.client,
                    playableTracks: QueueSongMetadata.playableSongs(detail.tracks, in: detail.collection),
                    onPlay: {
                        self.playAndLoadFullPlaylist(detail.tracks, startingAt: detail.tracks.firstIndex(where: \.isPlayable) ?? 0, detail: detail)
                    },
                    onRefine: { self.showRefineSheet = true }
                )
                .padding(.bottom, 28)
                self.trackRows(detail)
            }
            .padding(.vertical, 24)
            .detailScrollContentInset()
            .deepColorText()
        }
        .topFade(style: .contentMask)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    @ViewBuilder
    private func trackRows(_ detail: TrackCollectionDetail) -> some View {
        let isAlbum = detail.collection.album != nil
        let author = TrackArtistSubtitle.cleaned(detail.collection.artists.first)
        let albumArtists = author.flatMap { isAlbum && $0.hasNavigableId ? [$0.name] : nil } ?? []
        let canRemove = !self.viewModel.isRemovingTrack && detail.collection.canDelete
        ForEach(Array(detail.tracks.enumerated()), id: \.offset) { index, track in
            let artists = TrackArtistSubtitle.unique(track.artists)
            let fallbackName = author?.name
            let names = artists.isEmpty ? [fallbackName].compactMap(\.self) : artists.map(\.name)
            let linkedAuthor = author.flatMap { $0.hasNavigableId && $0.name == fallbackName ? [$0] : nil }
            let play = { self.playAndLoadFullPlaylist(detail.tracks, startingAt: index, detail: detail) }
            VStack(spacing: 0) {
                PlaylistTrackRow(
                    track: track,
                    index: index,
                    isAlbum: isAlbum,
                    subtitle: names.isEmpty ? nil : names.joined(separator: ", "),
                    artists: artists.isEmpty ? linkedAuthor ?? [] : artists,
                    showsArtists: !(isAlbum && TrackArtistSubtitle.isRedundant(trackArtists: names, albumArtists: albumArtists)),
                    allowsLikeActions: self.authService.hasPersonalAccount,
                    onPlay: play
                ) {
                    self.trackContextMenu(track, detail: detail, canRemove: canRemove, play: play)
                }
                .staggeredAppearance(index: min(index, 10))
                if index < detail.tracks.count - 1 {
                    ArtworkDivider().padding(.leading, isAlbum ? 40 : 96)
                }
            }
            .onAppear { self.viewModel.loadMoreIfNeeded(appearingAt: index, of: detail.tracks.count) }
        }
        if self.viewModel.loadingState == .loadingMore {
            ProgressView().controlSize(.small).padding().frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func trackContextMenu(_ track: Song, detail: TrackCollectionDetail, canRemove: Bool, play: @escaping () -> Void) -> some View {
        if track.isPlayable {
            SongContextMenu(song: track, client: self.viewModel.client, play: play, showsGoToAlbum: detail.collection.album == nil)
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

    private func playAndLoadFullPlaylist(_ tracks: [Song], startingAt index: Int, detail: TrackCollectionDetail) {
        guard tracks.indices.contains(index), tracks[index].isPlayable else { return }
        let initial = QueueSongMetadata.playableSongs(tracks, in: detail.collection)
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
            let fullTracks = QueueSongMetadata.playableSongs(self.viewModel.playlistDetail?.tracks ?? [], in: detail.collection)
            self.playerService.queueLoader.appendOriginalTracks(PlaylistPlaybackActions.remainingTracks(after: initial, in: fullTracks))
            await self.playerService.queueLoader.endQueueLoading(loadGeneration)
        }
    }
}
