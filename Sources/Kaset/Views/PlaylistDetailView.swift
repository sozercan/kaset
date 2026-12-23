import SwiftUI

@available(macOS 26.0, *)
struct PlaylistDetailView: View {
    struct RefinementRemovalOutcome: Equatable {
        var failed: Set<PlaylistEntry.Occurrence> = []
        var cancelled = false
        var errorMessage: String?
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
        .navigationTitle(self.viewModel.collection.displayTitle)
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
                RefinePlaylistSheet(entries: detail.entries, canApplyRemovals: detail.collection.canDelete) { removals in
                    await Self.applyPlaylistRefinementRemovals(
                        removals,
                        canEdit: detail.collection.canDelete,
                        viewModel: self.viewModel,
                        libraryViewModel: self.libraryViewModel
                    )
                }
                .withoutDeepColor()
            }
        }
    }

    static func applyPlaylistRefinementRemovals(
        _ removals: [PlaylistEntry],
        canEdit: Bool,
        viewModel: PlaylistDetailViewModel,
        libraryViewModel: LibraryViewModel?
    ) async -> RefinementRemovalOutcome {
        guard canEdit else {
            return RefinementRemovalOutcome(failed: Set(removals.map(\.occurrence)), errorMessage: String(localized: "This playlist cannot be edited."))
        }
        var failed: Set<PlaylistEntry.Occurrence> = []
        for entry in removals {
            do {
                if try await !viewModel.remove(entry) {
                    failed.insert(entry.occurrence)
                }
            } catch {
                return RefinementRemovalOutcome(cancelled: true)
            }
        }
        if failed.count < removals.count {
            libraryViewModel?.markNeedsReloadOnActivation()
        }
        return RefinementRemovalOutcome(
            failed: failed,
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
                        self.playAndLoadFullPlaylist(detail, startingAt: detail.entries.firstIndex(where: \.song.isPlayable) ?? 0)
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
        let author = detail.collection.artists.first
        let albumArtists = isAlbum && author?.linkID != nil ? [author?.name].compactMap(\.self) : []
        let canRemove = !self.viewModel.isRemovingTrack && detail.collection.canDelete
        ForEach(Array(detail.entries.enumerated()), id: \.offset) { index, entry in
            let track = entry.song
            let artists = track.artists.isEmpty ? [author].compactMap(\.self) : track.artists.unique
            let names = artists.map(\.name)
            let play = { self.playAndLoadFullPlaylist(detail, startingAt: index) }
            VStack(spacing: 0) {
                PlaylistTrackRow(
                    track: track,
                    index: index,
                    isAlbum: isAlbum,
                    subtitle: names.isEmpty ? nil : names.joined(separator: ", "),
                    artists: artists,
                    showsArtists: !(isAlbum && TrackArtistSubtitle.isRedundant(trackArtists: names, albumArtists: albumArtists)),
                    allowsLikeActions: self.authService.hasPersonalAccount,
                    onPlay: play
                ) {
                    self.trackContextMenu(entry, detail: detail, canRemove: canRemove, play: play)
                }
                .staggeredAppearance(index: min(index, 10))
                if index < detail.entries.count - 1 {
                    ArtworkDivider().padding(.leading, isAlbum ? 40 : 96)
                }
            }
            .onAppear { self.viewModel.loadMoreIfNeeded(appearingAt: index, of: detail.entries.count) }
        }
        if self.viewModel.loadingState == .loadingMore {
            ProgressView().controlSize(.small).padding().frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func trackContextMenu(_ entry: PlaylistEntry, detail: TrackCollectionDetail, canRemove: Bool, play: @escaping () -> Void) -> some View {
        let track = entry.song
        if track.isPlayable {
            SongContextMenu(song: track, client: self.viewModel.client, play: play, showsGoToAlbum: detail.collection.album == nil)
        }
        if canRemove, entry.setVideoId != nil {
            if track.isPlayable {
                Divider()
            }
            Button(role: .destructive) {
                Task { try? await self.viewModel.remove(entry) }
            } label: {
                Label(String(localized: "Remove from Playlist"), systemImage: "minus.circle")
            }
        }
    }

    private func playAndLoadFullPlaylist(_ detail: TrackCollectionDetail, startingAt index: Int) {
        guard detail.entries.indices.contains(index), detail.entries[index].song.isPlayable else { return }
        let startIndex = detail.entries[...index].filter(\.song.isPlayable).count - 1
        let intent = self.playerService.beginMusicPlaybackIntent()
        Task {
            guard let loadGeneration = await self.playerService.playQueue(
                QueueSongMetadata.playableSongs(detail.tracks, in: detail.collection),
                startingAt: startIndex,
                deferringSmartShuffleFill: self.viewModel.hasMore,
                intent: intent
            ) else { return }
            await self.viewModel.loadAllRemaining()
            await self.viewModel.waitForTrackRemovalToFinish()
            guard self.playerService.queueLoader.isCurrentQueueLoad(loadGeneration) else { return }
            let remaining = (self.viewModel.playlistDetail?.entries ?? []).remaining(after: detail.entries)
            self.playerService.queueLoader.appendOriginalTracks(QueueSongMetadata.playableSongs(remaining.map(\.song), in: detail.collection))
            await self.playerService.queueLoader.endQueueLoading(loadGeneration)
        }
    }
}
