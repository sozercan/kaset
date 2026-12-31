import Foundation
import Observation

@MainActor
final class CurrentTrackLibrary {
    struct LibraryState {
        let inLibrary: Bool
        let tokens: FeedbackTokens?
    }

    private struct PendingMutation {
        let id: UUID
        var revert: LibraryState
    }

    private unowned let player: PlayerService
    private var accountSession = UUID()
    private var tails: [String: Task<Bool, Never>] = [:]
    private var latestMutation: [String: PendingMutation] = [:]
    private var confirmed: [String: LibraryState] = [:]

    init(player: PlayerService) {
        self.player = player
    }

    private var manager: SongLikeStatusManager {
        self.player.songLikeStatusManager
    }

    func needsPlaybackMetadata(_ track: Song) -> Bool {
        track.feedbackTokens == nil || self.manager.status(for: track) == nil || (track.videoAvailability == .unresolved && track.musicVideoType?.hasVideoContent != true)
    }

    var canPerformAccountMutation: Bool {
        self.player.authService?.hasPersonalAccount ?? false
    }

    var accountMutationOwner: MusicAccountMutationOwner {
        MusicAccountMutationOwner(accountID: self.manager.activeAccountID, session: self.accountSession)
    }

    var hasPendingMutations: Bool {
        !self.latestMutation.isEmpty
    }

    func observeLikeCache() {
        withObservationTracking {
            _ = self.player.currentTrack?.videoId
            _ = self.manager.statuses
        } onChange: { [weak player = self.player] in
            Task { @MainActor [weak player] in
                guard let player else { return }
                let library = player.library
                if let videoId = player.currentTrack?.videoId, let cached = library.manager.status(for: videoId) {
                    player.currentTrackLikeStatus = cached
                }
                library.observeLikeCache()
            }
        }
    }

    func trackDidChange(_ song: Song?) {
        self.player.currentTrackInLibrary = song?.feedbackTokens == nil ? false : song?.libraryMembership.isSaved ?? false
        self.player.currentTrackFeedbackTokens = song?.feedbackTokens
        self.player.currentTrackLikeStatus = song.flatMap { self.manager.status(for: $0) ?? $0.likeStatus } ?? .indifferent
    }

    func resetTrackStatus() {
        self.player.currentTrackLikeStatus = .indifferent
        self.player.currentTrackInLibrary = false
        self.player.currentTrackFeedbackTokens = nil
    }

    func resetAccountSession(invalidatesLikeSession: Bool, clearsActiveCache: Bool) {
        self.accountSession = UUID()
        self.latestMutation.removeAll()
        self.confirmed.removeAll()
        if invalidatesLikeSession {
            self.manager.invalidateSession(clearsActiveCache: clearsActiveCache)
        }
    }

    func applyWebMetadata(_ state: MusicWebState) {
        let player = self.player
        guard let track = player.currentTrack, !state.title.isEmpty, QueueSongMetadata.needsEnrichment(track) else { return }
        let artists = track.artists.isEmpty && !state.artist.isEmpty ? [Artist(id: "unknown", name: state.artist)] : track.artists
        player.currentTrack = track.replacingDisplayMetadata(
            title: track.title == "Loading..." ? state.title : track.title,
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
        let accountID = self.manager.activeAccountID
        let request = self.manager.enqueueRating(
            track, status: status, accountID: accountID, client: self.player.ytMusicClient,
            visibleBaseline: self.player.currentTrackLikeStatus
        )
        self.player.currentTrackLikeStatus = status
        return Task { [player = self.player] in
            let final = await request.value
            if player.currentTrack?.videoId == track.videoId {
                player.currentTrackLikeStatus = self.manager.activeAccountID == accountID
                    ? final : self.manager.status(for: track.videoId) ?? .indifferent
            }
            return final
        }
    }

    func toggleLibraryStatus() {
        let player = self.player
        guard self.canPerformAccountMutation, let track = player.currentTrack else { return }
        let baseline = LibraryState(inLibrary: player.currentTrackInLibrary, tokens: player.currentTrackFeedbackTokens)
        guard let token = baseline.inLibrary ? baseline.tokens?.remove : baseline.tokens?.add else { return }
        self.mutate(track.videoId, to: !baseline.inLibrary, baseline: baseline) { client in
            try await client.editSongLibraryStatus(feedbackTokens: [token])
            return LibraryState(inLibrary: !baseline.inLibrary, tokens: baseline.tokens)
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
        let session = self.accountSession
        return self.mutate(song.videoId, to: true, baseline: self.knownState(of: song)) { client in
            let prior = self.confirmed[key]
            let fetched = try await client.getSong(videoId: song.videoId)
            guard session == self.accountSession, self.canPerformAccountMutation else { throw CancellationError() }
            if fetched.libraryMembership != .saved || prior?.inLibrary == false {
                guard let token = fetched.feedbackTokens?.add ?? prior?.tokens?.add else {
                    throw YTMusicError.parseError(message: "Song library token is unavailable")
                }
                try await client.editSongLibraryStatus(feedbackTokens: [token])
            }
            return LibraryState(inLibrary: true, tokens: fetched.feedbackTokens ?? prior?.tokens)
        }
    }

    private func knownState(of song: Song) -> LibraryState {
        let player = self.player
        if player.currentTrack?.videoId == song.videoId {
            return LibraryState(inLibrary: player.currentTrackInLibrary, tokens: player.currentTrackFeedbackTokens)
        }
        let queued = player.playbackQueue.entries.first {
            $0.song.videoId == song.videoId && ($0.song.libraryMembership != .unknown || $0.song.feedbackTokens != nil)
        }?.song
        let confirmed = self.confirmed[self.key(song.videoId)]
        return LibraryState(
            inLibrary: (queued?.libraryMembership ?? .unknown)
                .resolved(or: confirmed.map { LibraryMembership($0.inLibrary) } ?? .unknown)
                .resolved(or: song.libraryMembership).isSaved,
            tokens: queued?.feedbackTokens ?? confirmed?.tokens ?? song.feedbackTokens
        )
    }

    @discardableResult
    func fetchSongMetadata(videoId: String) async -> Song? {
        let player = self.player
        guard let client = player.ytMusicClient else { return nil }
        let accountID = self.manager.activeAccountID
        let ratingRevision = self.manager.ratingRevision(for: videoId, accountID: accountID)
        let session = self.accountSession
        let key = self.key(videoId)
        let mutation = self.latestMutation[key]
        guard let fetched = try? await client.getSong(videoId: videoId),
              self.manager.activeAccountID == accountID, var track = player.currentTrack, track.videoId == videoId
        else { return nil }
        let libraryIsCurrent = session == self.accountSession && mutation == nil && self.latestMutation[key] == nil
        let likeStatus = self.resolvedLikeStatus(fetched.likeStatus, videoId: videoId, ratingIsCurrent: ratingRevision == self.manager.ratingRevision(for: videoId, accountID: accountID))
        track = QueueSongMetadata.mergingFetched(fetched, into: track, likeStatus: likeStatus, includesLibrary: libraryIsCurrent)
        player.currentTrack = track
        player.currentTrackLikeStatus = likeStatus ?? player.currentTrackLikeStatus
        if libraryIsCurrent {
            self.applyLibraryState(videoId: videoId, inLibrary: fetched.libraryMembership.isSaved, tokens: fetched.feedbackTokens)
        }
        player.updateVideoAvailability(hasVideo: track.hasVideoContent)
        self.applyVideoMetadata(from: fetched, videoId: videoId)
        if let owner = player.queueEntryIDOwningCurrentPlayback {
            player.playbackQueue.updateSong(id: owner) { song in
                var merged = QueueSongMetadata.needsEnrichment(song)
                    ? QueueSongMetadata.merging(current: song, response: fetched, includesAccountMetadata: true) : song
                merged = merged.replacingDisplayMetadata(
                    title: merged.title, artists: QueueSongMetadata.resolvedArtists(existing: merged.artists, fetched: fetched.artists),
                    thumbnailURL: merged.thumbnailURL
                )
                merged.likeStatus = likeStatus ?? merged.likeStatus
                merged.libraryMembership = LibraryMembership(player.currentTrackInLibrary)
                merged.feedbackTokens = player.currentTrackFeedbackTokens
                return merged
            }
        }
        player.transport.syncVideoRecording()
        player.session.saveSoon()
        return fetched
    }

    func saveQueueAsPlaylist(title: String, songs: [Song], owner: MusicAccountMutationOwner) async throws -> Playlist {
        guard let client = self.player.ytMusicClient else { throw YTMusicError.parseError(message: "YouTube Music client is unavailable") }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw YTMusicError.parseError(message: "Playlist name is required") }
        let isValid = { !Task.isCancelled && self.accountMutationOwner == owner }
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
        self.manager.activeAccountID + "\u{0}" + videoId
    }

    func resolvedLikeStatus(_ fetched: LikeStatus?, videoId: String, ratingIsCurrent: Bool) -> LikeStatus? {
        let fallback = self.manager.status(for: videoId)
        guard ratingIsCurrent, let fetched else { return fallback ?? self.player.currentTrack?.likeStatus }
        return self.manager.setStatus(fetched, for: videoId) ? fetched : fallback
    }

    @discardableResult
    func mutate(
        _ videoId: String,
        to inLibrary: Bool,
        baseline: LibraryState,
        request: @escaping @MainActor (any YTMusicClientProtocol) async throws -> LibraryState
    ) -> Task<Bool, Never> {
        let key = self.key(videoId)
        let id = UUID()
        let session = self.accountSession
        let predecessor = self.tails[key]
        self.latestMutation[key] = PendingMutation(id: id, revert: self.latestMutation[key]?.revert ?? baseline)
        self.applyLibraryState(videoId: videoId, inLibrary: inLibrary, tokens: baseline.tokens)
        let task = Task { [player = self.player] () -> Bool in
            _ = await predecessor?.value
            guard let client = player.ytMusicClient, session == self.accountSession else { return false }
            let state = try? await request(client)
            if let state, session == self.accountSession {
                self.confirmed[key] = state
                self.latestMutation[key]?.revert = state
            }
            await self.finishMutation(id: id, videoId: videoId, confirmedState: state)
            return state != nil
        }
        self.tails[key] = task
        return task
    }

    func finishMutation(id: UUID, videoId: String, confirmedState: LibraryState?) async {
        let key = self.key(videoId)
        guard let pending = self.latestMutation[key], pending.id == id else { return }
        guard let confirmedState else {
            let revert = pending.revert
            self.latestMutation[key] = nil
            self.applyLibraryState(videoId: videoId, inLibrary: revert.inLibrary, tokens: revert.tokens)
            return
        }
        let expected = confirmedState.inLibrary
        self.applyLibraryState(videoId: videoId, inLibrary: expected, tokens: confirmedState.tokens)
        try? await Task.sleep(for: .milliseconds(500))
        guard self.latestMutation[key]?.id == id else { return }
        let fetched = self.player.currentTrack?.videoId == videoId ? await self.fetchSongMetadata(videoId: videoId) : nil
        guard self.latestMutation[key]?.id == id else { return }
        self.latestMutation[key] = nil
        if let fetched, fetched.libraryMembership == LibraryMembership(expected) {
            self.applyLibraryState(videoId: videoId, inLibrary: expected, tokens: fetched.feedbackTokens)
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

    func applyLibraryState(videoId: String, inLibrary: Bool, tokens: FeedbackTokens?) {
        let player = self.player
        if var track = player.currentTrack, track.videoId == videoId {
            player.currentTrackInLibrary = inLibrary
            player.currentTrackFeedbackTokens = tokens
            track.libraryMembership = LibraryMembership(inLibrary)
            track.feedbackTokens = tokens
            player.currentTrack = track
        }
        player.playbackQueue.mapSongs { song in
            guard song.videoId == videoId else { return song }
            var updated = song
            updated.libraryMembership = LibraryMembership(inLibrary)
            updated.feedbackTokens = tokens
            return updated
        }
        player.session.saveSoon()
    }
}
