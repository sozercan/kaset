import Foundation
import Observation

@MainActor
final class CurrentTrackLibrary {
    private struct PendingMutation {
        let id: UUID
        var revert: SongLibraryState
    }

    private unowned let player: PlayerService
    private var tails: [String: Task<Bool, Never>] = [:]
    private var latestMutation: [String: PendingMutation] = [:]
    private var confirmed: [String: SongLibraryState] = [:]

    init(player: PlayerService) {
        self.player = player
    }

    private var manager: SongLikeStatusManager {
        self.player.songLikeStatusManager
    }

    func needsPlaybackMetadata(_ track: Song) -> Bool {
        self.manager.library(for: track.videoId)?.tokens == nil || self.manager.status(for: track) == nil || (track.videoAvailability == .unresolved && track.musicVideoType?.hasVideoContent != true)
    }

    var principal: Principal {
        self.player.authService?.principal ?? .nobody
    }

    var canPerformAccountMutation: Bool {
        self.principal.channel != nil
    }

    var hasPendingMutations: Bool {
        !self.latestMutation.isEmpty
    }

    func forgetAccount() {
        self.latestMutation.removeAll()
        self.confirmed.removeAll()
        self.manager.clearCache()
    }

    func applyWebMetadata(_ state: MusicWebState) {
        let player = self.player
        guard let track = player.currentTrack, !state.title.isEmpty, QueueSongMetadata.needsEnrichment(track) else { return }
        let artists = track.artists.isEmpty && !state.artist.isEmpty ? [.text(state.artist)] : track.artists
        player.currentTrack = track.replacingDisplayMetadata(
            title: track.title ?? state.title,
            artists: artists,
            thumbnailURL: track.thumbnailURL ?? state.thumbnailURL
        )
    }

    func likeCurrentTrack() {
        self.rateCurrentTrack(self.player.currentTrackLikeStatus == .like ? .indifferent : .like)
    }

    func dislikeCurrentTrack() {
        self.rateCurrentTrack(self.player.currentTrackLikeStatus == .dislike ? .indifferent : .dislike)
    }

    @discardableResult
    func rateCurrentTrack(_ status: LikeStatus) -> Task<LikeStatus, Never>? {
        guard self.canPerformAccountMutation, let track = self.player.currentTrack else { return nil }
        return self.manager.enqueueRating(track, status: status, client: self.player.ytMusicClient)
    }

    func toggleLibraryStatus() {
        guard self.canPerformAccountMutation, let track = self.player.currentTrack else { return }
        let baseline = self.manager.library(for: track.videoId) ?? SongLibraryState()
        guard let token = baseline.isSaved ? baseline.tokens?.remove : baseline.tokens?.add else { return }
        let target = SongLibraryState(isSaved: !baseline.isSaved, tokens: baseline.tokens)
        self.mutate(track.videoId, to: target, from: baseline) { client in
            try await client.editSongLibraryStatus(feedbackTokens: [token])
            return target
        }
    }

    @discardableResult
    func addToLibrary(song: Song) -> Task<Void, Never> {
        let addition = self.startAddition(song)
        return Task { _ = await addition?.value }
    }

    private func startAddition(_ song: Song) -> Task<Bool, Never>? {
        let player = self.player
        guard self.canPerformAccountMutation, player.ytMusicClient != nil else { return nil }
        let key = self.key(song.videoId)
        let principal = self.principal
        let baseline = self.manager.library(for: song.videoId) ?? self.confirmed[key] ?? SongLibraryState()
        return self.mutate(song.videoId, to: SongLibraryState(isSaved: true, tokens: baseline.tokens), from: baseline) { client in
            let prior = self.confirmed[key]
            let fetched = try await client.getSong(videoId: song.videoId)
            guard principal == self.principal else { throw CancellationError() }
            if !fetched.library.isSaved || prior?.isSaved == false {
                guard let token = fetched.library.tokens?.add ?? prior?.tokens?.add else {
                    throw YTMusicError.parseError(message: "Song library token is unavailable")
                }
                try await client.editSongLibraryStatus(feedbackTokens: [token])
            }
            return SongLibraryState(isSaved: true, tokens: fetched.library.tokens ?? prior?.tokens)
        }
    }

    @discardableResult
    func fetchSongMetadata(videoId: String) async -> SongDetails? {
        let player = self.player
        guard let client = player.ytMusicClient else { return nil }
        let accountID = self.manager.activeAccountID
        let ratingRevision = self.manager.ratingRevision(for: videoId, accountID: accountID)
        let principal = self.principal
        let key = self.key(videoId)
        let mutation = self.latestMutation[key]
        guard let fetched = try? await client.getSong(videoId: videoId),
              self.manager.activeAccountID == accountID, let track = player.currentTrack, track.videoId == videoId
        else { return nil }
        if let likeStatus = fetched.likeStatus, ratingRevision == self.manager.ratingRevision(for: videoId, accountID: accountID) {
            self.manager.setStatus(likeStatus, for: videoId)
        }
        if principal == self.principal, mutation == nil, self.latestMutation[key] == nil {
            self.manager.setLibrary(fetched.library, for: videoId)
        }
        let merged = QueueSongMetadata.mergingFetched(fetched.song, into: track)
        player.currentTrack = merged
        player.updateVideoAvailability(hasVideo: merged.hasVideoContent)
        self.applyVideoMetadata(from: fetched.song, videoId: videoId)
        if let owner = player.queueEntryIDOwningCurrentPlayback {
            player.playbackQueue.updateSong(id: owner) { song in
                var merged = QueueSongMetadata.needsEnrichment(song) ? QueueSongMetadata.merging(current: song, response: fetched.song) : song
                merged.artists = QueueSongMetadata.resolvedArtists(existing: merged.artists, fetched: fetched.song.artists)
                return merged
            }
        }
        player.transport.syncVideoRecording()
        player.session.saveSoon()
        return fetched
    }

    func saveQueueAsPlaylist(title: String, songs: [Song], owner: Principal) async throws -> Playlist {
        guard let client = self.player.ytMusicClient else { throw YTMusicError.parseError(message: "YouTube Music client is unavailable") }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw YTMusicError.parseError(message: "Playlist name is required") }
        let isValid = { !Task.isCancelled && self.principal == owner }
        guard isValid() else { throw CancellationError() }
        return try await LibraryMutationActions.withAccountBoundaryTracking {
            let id = try await client.createPlaylist(title: trimmed, description: nil, privacyStatus: .private, videoIds: songs.map(\.videoId))
            guard isValid() else { throw CancellationError() }
            let playlist = Playlist(id: id, title: trimmed, description: nil, thumbnailURL: songs.first?.thumbnailURL, trackCount: songs.count)
            SongActionsHelper.invalidateLibraryResponseCaches()
            LibraryMutationBroadcaster.shared.playlistCreated(playlist)
            try? await Task.sleep(for: .milliseconds(500))
            SongActionsHelper.invalidateLibraryResponseCaches()
            let reconciled = isValid() ? await LibraryMutationBroadcaster.shared.reconcileCreatedPlaylist(playlist, whileValid: isValid) : false
            guard reconciled, isValid() else {
                LibraryMutationBroadcaster.shared.discardCreatedPlaylist(playlist)
                throw CancellationError()
            }
            SongActionsHelper.invalidateLibraryResponseCaches()
            return playlist
        }
    }
}

private extension CurrentTrackLibrary {
    func key(_ videoId: String) -> String {
        self.principal.scopeID + "\u{0}" + videoId
    }

    @discardableResult
    func mutate(
        _ videoId: String,
        to target: SongLibraryState,
        from baseline: SongLibraryState,
        request: @escaping @MainActor (any YTMusicClientProtocol) async throws -> SongLibraryState
    ) -> Task<Bool, Never> {
        let key = self.key(videoId)
        let id = UUID()
        let principal = self.principal
        let predecessor = self.tails[key]
        self.latestMutation[key] = PendingMutation(id: id, revert: self.latestMutation[key]?.revert ?? baseline)
        self.manager.setLibrary(target, for: videoId)
        let task = Task { [player = self.player] () -> Bool in
            _ = await predecessor?.value
            guard principal == self.principal, let client = player.ytMusicClient else { return self.abandonMutation(id: id, key: key) }
            let state = try? await request(client)
            guard principal == self.principal else { return self.abandonMutation(id: id, key: key) }
            if let state {
                self.confirmed[key] = state
                self.latestMutation[key]?.revert = state
            }
            await self.finishMutation(id: id, videoId: videoId, confirmedState: state)
            return state != nil
        }
        self.tails[key] = task
        return task
    }

    func abandonMutation(id: UUID, key: String) -> Bool {
        if self.latestMutation[key]?.id == id {
            self.latestMutation[key] = nil
        }
        return false
    }

    func finishMutation(id: UUID, videoId: String, confirmedState: SongLibraryState?) async {
        let key = self.key(videoId)
        guard let pending = self.latestMutation[key], pending.id == id else { return }
        guard let confirmedState else {
            self.latestMutation[key] = nil
            self.manager.setLibrary(pending.revert, for: videoId)
            return
        }
        self.manager.setLibrary(confirmedState, for: videoId)
        try? await Task.sleep(for: .milliseconds(500))
        guard self.latestMutation[key]?.id == id else { return }
        let fetched = self.player.currentTrack?.videoId == videoId ? await self.fetchSongMetadata(videoId: videoId) : nil
        guard self.latestMutation[key]?.id == id else { return }
        self.latestMutation[key] = nil
        if let fetched, fetched.library.isSaved == confirmedState.isSaved {
            self.manager.setLibrary(fetched.library, for: videoId)
        }
    }

    func applyVideoMetadata(from fetched: Song, videoId: String) {
        self.player.playbackQueue.mapSongs { song in
            guard song.videoId == videoId else { return song }
            var updated = song
            updated.musicVideoType = fetched.musicVideoType ?? song.musicVideoType
            updated.videoAvailability = fetched.videoAvailability.resolved(or: song.videoAvailability)
            updated.videoCounterpartId = fetched.videoCounterpartId ?? song.videoCounterpartId
            return updated
        }
    }
}
