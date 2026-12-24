import Foundation
import Observation

@MainActor
@Observable
final class PlaylistDetailViewModel {
    private var loaded = Loadable<TrackCollectionDetail>.idle
    private var continuationToken: String?
    private var loadedAccountID: String?
    private var removedSetVideoIDs: Set<String> = []
    private var pendingRemoval: String?
    let client: any YTMusicClientProtocol
    let collection: TrackCollection
    private let likeStatusManager: SongLikeStatusManager
    private let logger = DiagnosticsLogger.api
    @ObservationIgnored private var seenTokens: Set<String> = []
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var pageTask: Task<Void, Never>?
    @ObservationIgnored private var fullLoadTask: Task<Void, Never>?
    @ObservationIgnored private var removalWaiters: [CheckedContinuation<Void, Never>] = []

    init(collection: TrackCollection, client: any YTMusicClientProtocol, likeStatusManager: SongLikeStatusManager = .shared) {
        self.collection = collection
        self.client = client
        self.likeStatusManager = likeStatusManager
    }

    deinit {
        self.loadTask?.cancel()
        self.pageTask?.cancel()
        self.fullLoadTask?.cancel()
    }

    var hasMore: Bool {
        self.continuationToken != nil
    }

    var isRemovingTrack: Bool {
        self.pendingRemoval != nil
    }

    var loadingState: LoadingState {
        self.loaded.state
    }

    var detail: Loadable<TrackCollectionDetail> {
        self.loaded.map(self.presented)
    }

    var playlistDetail: TrackCollectionDetail? {
        self.detail.value
    }

    private func presented(_ loaded: TrackCollectionDetail) -> TrackCollectionDetail {
        var detail = loaded
        let hidden = self.removedSetVideoIDs.union([self.pendingRemoval].compactMap(\.self))
        let source = self.isLikedMusic ? self.likeStatusManager.likedMusicTracks(from: detail.tracks).map { PlaylistEntry($0) } : detail.entries
        let entries = source.filter { entry in entry.setVideoId.map { !hidden.contains($0) } ?? true }
        let delta = entries.count - detail.entries.count
        detail.collection.trackCount = detail.collection.trackCount.map { max(entries.count, $0 + delta) }
        detail.entries = entries
        return detail
    }

    private var isLikedMusic: Bool {
        self.collection.playlist.map { $0.id == .likedMusic } ?? false
    }

    func load() async {
        guard self.loadingState != .loading, self.loadingState != .loadingMore else { return }
        await self.startLoad()
    }

    func ensureLoaded() async {
        await self.loadTask?.value
        if !self.belongsToActiveAccount() {
            self.discard()
        }
        guard self.loadingState == .idle else { return }
        await self.startLoad()
    }

    @discardableResult
    func refresh() async -> Bool {
        guard !self.isRemovingTrack else { return false }
        await self.startLoad()
        return self.loadingState == .loaded
    }

    func loadMoreIfNeeded(appearingAt index: Int, of count: Int) {
        guard self.hasMore, index >= count - 3 else { return }
        Task { await self.loadMore() }
    }

    func loadMore() async {
        if let pageTask {
            await pageTask.value
            return
        }
        guard case let .loaded(loaded) = self.loaded, let token = self.continuationToken else { return }
        guard !self.seenTokens.contains(token) else {
            self.logger.warning("Stopping playlist pagination after a repeated continuation cursor")
            self.continuationToken = nil
            return
        }
        self.loaded = .loadingMore(loaded)
        let task = Task { await self.fetchPage(token, requiresAuth: loaded.collection.requiresPersonalAccountForContinuations) }
        self.pageTask = task
        await task.value
        if self.pageTask == task {
            self.pageTask = nil
        }
    }

    func loadAllRemaining() async {
        await self.ensureLoaded()
        let task = self.fullLoadTask ?? Task {
            var stalls = 0
            while self.hasMore, stalls < 8, !Task.isCancelled {
                let before = self.loaded.value?.entries.count ?? 0
                await self.loadMore()
                if (self.loaded.value?.entries.count ?? 0) > before {
                    stalls = 0
                } else {
                    stalls += 1
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
        }
        self.fullLoadTask = task
        await task.value
        if self.fullLoadTask == task {
            self.fullLoadTask = nil
        }
    }

    @discardableResult
    func remove(_ entry: PlaylistEntry) async throws -> Bool {
        guard let playlistId = self.collection.playlist?.id, let setVideoId = entry.setVideoId else {
            self.logger.error("Cannot remove '\(entry.song.displayTitle)' from playlist: missing setVideoId")
            HapticService.error()
            return false
        }
        guard self.pendingRemoval == nil, !self.removedSetVideoIDs.contains(setVideoId) else { return false }
        self.pendingRemoval = setVideoId
        defer { self.finishRemoval() }
        let client = self.client
        do {
            try await LibraryMutationActions.withAccountBoundaryTracking {
                try await client.removeSongFromPlaylist(videoId: entry.song.videoId, setVideoId: setVideoId, playlistId: playlistId)
                try Task.checkCancellation()
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            HapticService.error()
            self.logger.error("Failed to remove song from playlist: \(error.localizedDescription)")
            return false
        }
        self.removedSetVideoIDs.insert(setVideoId)
        LibraryMutationActions.invalidateResponseCaches()
        HapticService.success()
        return true
    }

    func waitForTrackRemovalToFinish() async {
        guard self.isRemovingTrack else { return }
        await withCheckedContinuation { self.removalWaiters.append($0) }
    }

    private func finishRemoval() {
        self.pendingRemoval = nil
        let waiters = self.removalWaiters
        self.removalWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    private func startLoad() async {
        [self.loadTask, self.pageTask, self.fullLoadTask].forEach { $0?.cancel() }
        self.pageTask = nil
        self.fullLoadTask = nil
        self.continuationToken = nil
        self.seenTokens = []
        self.loaded = .loading
        self.logger.info("Loading playlist: \(self.collection.displayTitle), ID: \(self.collection.id.browseID)")
        let task = Task { await self.fetchInitial() }
        self.loadTask = task
        await task.value
    }

    private func fetchInitial() async {
        self.loadedAccountID = self.likeStatusManager.activeAccountID
        do {
            if self.isLikedMusic {
                self.likeStatusManager.beginLikedMusicLoad()
            }
            let response = try await self.client.getCollection(self.collection.id)
            var detail = response.detail
            var token = response.continuationToken
            let allTracks = try await self.radioTracks()
            if allTracks.count > detail.entries.count {
                detail = PlaylistDetailComposer.replacingRadioTracks(in: detail, with: allTracks)
                token = nil
            }
            try Task.checkCancellation()
            guard self.belongsToActiveAccount() else {
                self.discard()
                return
            }
            detail = PlaylistDetailComposer.mergingOriginalMetadata(into: detail, original: self.collection)
            if self.isLikedMusic {
                detail.entries = PlaylistDetailComposer.uniqueByVideoId(detail.entries)
                self.likeStatusManager.recordLikedTracks(detail.tracks)
            }
            self.loaded = .loaded(detail)
            self.continuationToken = token
        } catch {
            guard !Task.isCancelled else { return }
            self.logger.error("Failed to load playlist: \(error.localizedDescription)")
            self.loaded = Loadable(failure: error)
        }
    }

    private func belongsToActiveAccount() -> Bool {
        !self.isLikedMusic || self.likeStatusManager.activeAccountID == self.loadedAccountID
    }

    private func discard() {
        self.continuationToken = nil
        self.loaded = .idle
    }

    private func fetchPage(_ token: String, requiresAuth: Bool) async {
        guard self.belongsToActiveAccount() else {
            self.discard()
            return
        }
        defer {
            if case let .loadingMore(detail) = self.loaded {
                self.loaded = .loaded(detail)
            }
        }
        do {
            let response = try await self.client.getPlaylistContinuation(token: token, requiresAuth: requiresAuth)
            guard self.belongsToActiveAccount() else {
                self.discard()
                return
            }
            guard self.continuationToken == token, var current = self.loaded.value else { return }
            self.seenTokens.insert(token)
            current.entries = current.entries.adding(response.entries)
            if self.isLikedMusic {
                current.entries = PlaylistDetailComposer.uniqueByVideoId(current.entries)
                self.likeStatusManager.recordLikedTracks(response.entries.map(\.song))
            }
            self.loaded = .loaded(current)
            self.continuationToken = response.continuationToken
        } catch {
            self.logger.error("Failed to load more playlist tracks: \(error.localizedDescription)")
        }
    }

    private func radioTracks() async throws -> [Song] {
        guard let playlist = self.collection.playlist, playlist.id.isRadio else { return [] }
        do {
            return try await self.client.getPlaylistAllTracks(playlistId: playlist.id)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            self.logger.warning("Queue API failed, using browse results: \(error.localizedDescription)")
            return []
        }
    }
}
