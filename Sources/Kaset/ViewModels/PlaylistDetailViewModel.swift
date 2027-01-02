import Foundation
import Observation

@MainActor
@Observable
final class PlaylistDetailViewModel {
    private(set) var loadingState: LoadingState = .idle
    private var loaded: PlaylistDetail?
    private var continuationToken: String?
    private(set) var paginationInterrupted = false
    private var removedSetVideoIDs: Set<String> = []
    private var pendingRemoval: String?
    let client: any YTMusicClientProtocol
    private let playlist: Playlist
    private let likeStatusManager: SongLikeStatusManager
    private let logger = DiagnosticsLogger.api
    @ObservationIgnored private var seenTokens: Set<String> = []
    @ObservationIgnored private var refreshPages = false
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var pageTask: Task<Void, Never>?
    @ObservationIgnored private var fullLoadTask: Task<Void, Never>?
    @ObservationIgnored private var removalWaiters: [CheckedContinuation<Void, Never>] = []

    init(playlist: Playlist, client: any YTMusicClientProtocol, likeStatusManager: SongLikeStatusManager = .shared) {
        self.playlist = playlist
        self.client = client
        self.likeStatusManager = likeStatusManager
    }

    deinit {
        self.loadTask?.cancel()
        self.pageTask?.cancel()
        self.fullLoadTask?.cancel()
    }

    var playlistID: String {
        self.playlist.id
    }

    var hasMore: Bool {
        self.continuationToken != nil
    }

    var needsQueueContinuation: Bool {
        self.hasMore || self.paginationInterrupted
    }

    var isRemovingTrack: Bool {
        self.pendingRemoval != nil
    }

    var playlistDetail: PlaylistDetail? {
        guard let loaded else { return nil }
        let hidden = self.removedSetVideoIDs.union([self.pendingRemoval].compactMap(\.self))
        let source = self.isLikedMusic ? self.likeStatusManager.likedMusicTracks(from: loaded.tracks) : loaded.tracks
        let tracks = source.filter { track in track.playlistSetVideoId.map { !hidden.contains($0) } ?? true }
        let delta = tracks.count - loaded.tracks.count
        return PlaylistDetailComposer.detail(loaded, tracks: tracks, trackCount: loaded.trackCount.map { max(tracks.count, $0 + delta) })
    }

    private var isLikedMusic: Bool {
        LikedMusicPlaylist.matches(id: self.playlist.id)
    }

    func load(forceRefresh: Bool = false) async {
        guard self.loadingState != .loading, self.loadingState != .loadingMore else { return }
        await self.startLoad(forceRefresh: forceRefresh)
    }

    func ensureLoaded() async {
        await self.loadTask?.value
        guard self.loadingState == .idle else { return }
        await self.startLoad()
    }

    @discardableResult
    func refresh() async -> Bool {
        guard !self.isRemovingTrack else { return false }
        self.loaded = nil
        await self.startLoad()
        return self.loadingState == .loaded && self.loaded != nil
    }

    func loadMoreIfNeeded(appearingAt index: Int, of count: Int) {
        guard self.hasMore, index >= count - 3 else { return }
        Task { await self.loadMore() }
    }

    func loadMore() async {
        if let pageTask {
            await pageTask.value
            if self.pageTask == pageTask { self.pageTask = nil }
            return
        }
        guard self.loadingState == .loaded, let token = self.continuationToken, let loaded else { return }
        guard !self.seenTokens.contains(token) else {
            self.logger.warning("Stopping playlist pagination after a repeated continuation cursor")
            self.paginationInterrupted = true
            self.continuationToken = nil
            return
        }
        self.loadingState = .loadingMore
        let task = Task { await self.fetchPage(token, requiresAuth: loaded.requiresPersonalAccountForContinuations) }
        self.pageTask = task
        await task.value
        if self.pageTask == task {
            self.pageTask = nil
        }
    }

    func loadSearchPages() async {
        let load = self.loadTask
        for _ in 0 ..< 3 {
            guard !Task.isCancelled, self.loadTask == load, self.fullLoadTask == nil, let token = self.continuationToken else { return }
            await self.loadMore()
            guard self.continuationToken != token else { return }
        }
    }

    func loadAllRemaining() async {
        await self.ensureLoaded()
        let task = self.fullLoadTask ?? Task {
            var stalls = 0
            while self.hasMore, stalls < 8, !Task.isCancelled {
                let before = self.loaded?.tracks.count ?? 0
                await self.loadMore()
                if (self.loaded?.tracks.count ?? 0) > before {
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
    func removeTrack(_ song: Song) async throws -> Bool {
        guard let setVideoId = song.playlistSetVideoId else {
            self.logger.error("Cannot remove '\(song.title)' from playlist: missing setVideoId")
            HapticService.error()
            return false
        }
        guard self.pendingRemoval == nil, !self.removedSetVideoIDs.contains(setVideoId) else { return false }
        self.pendingRemoval = setVideoId
        defer { self.finishRemoval() }
        let client = self.client
        let playlistId = self.playlist.id
        do {
            try await LibraryMutationActions.withAccountBoundaryTracking {
                try await client.removeSongFromPlaylist(videoId: song.videoId, setVideoId: setVideoId, playlistId: playlistId)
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

    private func startLoad(forceRefresh: Bool = false) async {
        [self.loadTask, self.pageTask, self.fullLoadTask].forEach { $0?.cancel() }
        self.pageTask = nil
        self.fullLoadTask = nil
        self.continuationToken = nil
        self.seenTokens = []
        self.refreshPages = forceRefresh
        self.paginationInterrupted = false
        self.loadingState = .loading
        self.logger.info("Loading playlist: \(self.playlist.title), ID: \(self.playlist.id)")
        let task = Task { await self.fetchInitial() }
        self.loadTask = task
        await task.value
    }

    private func fetchInitial() async {
        do {
            if self.isLikedMusic {
                self.likeStatusManager.beginLikedMusicLoad()
            }
            let response = try await self.client.getPlaylist(id: self.playlist.id, forceRefresh: self.refreshPages)
            var detail = response.detail
            var token = response.continuationToken
            let allTracks = try await self.radioTracks()
            if allTracks.count > detail.tracks.count {
                detail = PlaylistDetailComposer.replacingRadioTracks(in: detail, with: allTracks, original: self.playlist)
                token = nil
            }
            try Task.checkCancellation()
            detail = PlaylistDetailComposer.mergingOriginalMetadata(into: detail, original: self.playlist)
            if self.isLikedMusic {
                detail = PlaylistDetailComposer.detail(detail, tracks: PlaylistDetailComposer.uniqueByVideoId(detail.tracks), trackCount: detail.trackCount)
                self.likeStatusManager.recordLikedTracks(detail.tracks)
            }
            self.loaded = detail
            self.continuationToken = token
            self.loadingState = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            self.logger.error("Failed to load playlist: \(error.localizedDescription)")
            self.loadingState = error is CancellationError ? .idle : .error(LoadingError(from: error))
        }
    }

    private func fetchPage(_ token: String, requiresAuth: Bool) async {
        defer {
            if self.loadingState == .loadingMore {
                self.loadingState = .loaded
            }
        }
        do {
            let response = try await self.client.getPlaylistContinuation(token: token, requiresAuth: requiresAuth, forceRefresh: self.refreshPages)
            guard self.continuationToken == token, let current = self.loaded else { return }
            self.seenTokens.insert(token)
            let known = Set(current.tracks.map(\.videoId))
            let newTracks = response.tracks.filter { !known.contains($0.videoId) }
            if self.isLikedMusic {
                self.likeStatusManager.recordLikedTracks(newTracks)
            }
            self.loaded = PlaylistDetailComposer.detail(current, tracks: current.tracks + newTracks, trackCount: current.trackCount)
            self.continuationToken = response.continuationToken
        } catch {
            self.logger.error("Failed to load more playlist tracks: \(error.localizedDescription)")
        }
    }

    private func radioTracks() async throws -> [Song] {
        let playlistID = self.playlist.id
        guard playlistID.contains("RDCLAK") || playlistID.hasPrefix("RD") else { return [] }
        do {
            return try await self.client.getPlaylistAllTracks(playlistId: playlistID)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            self.logger.warning("Queue API failed, using browse results: \(error.localizedDescription)")
            return []
        }
    }
}
