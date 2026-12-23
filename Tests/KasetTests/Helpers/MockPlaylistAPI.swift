import Foundation
@testable import Kaset

@MainActor
final class MockPlaylistAPI {
    struct CreatePlaylistCall: Equatable {
        let title: String
        let description: String?
        let privacyStatus: PlaylistPrivacyStatus
        let videoIds: [String]
    }

    struct AddSongToPlaylistCall: Equatable {
        let videoId: String
        let playlistId: PlaylistID
    }

    struct RemoveSongFromPlaylistCall: Equatable {
        let videoId: String
        let setVideoId: String
        let playlistId: PlaylistID
    }

    let failure: MockFailure
    let playback: MockPlaybackAPI
    let library: MockLibraryAPI
    var playlistDetails: [PlaylistID: TrackCollectionDetail] = [:]
    var playlistAllTracks: [PlaylistID: [Song]] = [:]
    var playlistContinuationTracks: [PlaylistID: [[Song]]] = [:]
    var forcedPlaylistContinuationResponses: [PlaylistContinuationResponse] = []
    var getPlaylistDelay: Duration?
    var getPlaylistGate: AsyncGate?
    var getPlaylistError: (any Error)?
    var beforeGetPlaylistReturn: (@Sendable (PlaylistID) async -> Void)?
    var playlistContinuationDelay: Duration?
    var beforePlaylistContinuationReturn: (@Sendable (String) async -> Void)?
    var getPlaylistIds: [PlaylistID] = []
    var getPlaylistContinuationTokens: [String] = []
    var getPlaylistContinuationRequiresAuthFlags: [Bool] = []
    var getPlaylistContinuationReturnCount = 0
    var createPlaylistCalls: [CreatePlaylistCall] = []
    var beforeCreatePlaylistReturn: (@MainActor () async -> Void)?
    var beforeDeletePlaylistReturn: (@MainActor (PlaylistID) async -> Void)?
    var addSongToPlaylistCalls: [AddSongToPlaylistCall] = []
    var removeSongFromPlaylistCalls: [RemoveSongFromPlaylistCall] = []
    var deletePlaylistIds: [PlaylistID] = []
    var removeSongFromPlaylistError: (any Error)?
    var removeSongFromPlaylistHandler: ((String, String, PlaylistID) async throws -> Void)?
    var shouldWaitForRemoveSongFromPlaylistResponse = false
    private var removeSongWaiters: [CheckedContinuation<Void, Never>] = []

    var deletePlaylistCalled: Bool {
        !self.deletePlaylistIds.isEmpty
    }

    var getPlaylistCalled: Bool {
        !self.getPlaylistIds.isEmpty
    }

    var getPlaylistContinuationCalled: Bool {
        !self.getPlaylistContinuationTokens.isEmpty
    }

    var getPlaylistContinuationCallCount: Int {
        self.getPlaylistContinuationTokens.count
    }

    init(failure: MockFailure, playback: MockPlaybackAPI, library: MockLibraryAPI) {
        self.failure = failure
        self.playback = playback
        self.library = library
    }

    func getCollection(_ collectionID: TrackCollectionID) async throws -> TrackCollectionResponse {
        let id = Self.key(collectionID)
        self.getPlaylistIds.append(id)
        await self.getPlaylistGate?.wait()
        await MockFailure.sleep(self.getPlaylistDelay)
        await self.beforeGetPlaylistReturn?(id)
        if let error = self.getPlaylistError {
            throw error
        }
        try self.failure.check()
        guard let detail = self.playlistDetails[id] else {
            throw YTMusicError.parseError(message: "Playlist not found: \(id)")
        }
        let hasContinuation = self.playlistContinuationTracks[id]?.isEmpty == false
        return TrackCollectionResponse(detail: detail, continuationToken: hasContinuation ? Self.token(id, 0) : nil)
    }

    func getPlaylistContinuation(token: String, requiresAuth: Bool) async throws -> PlaylistContinuationResponse {
        self.getPlaylistContinuationTokens.append(token)
        self.getPlaylistContinuationRequiresAuthFlags.append(requiresAuth)
        defer { self.getPlaylistContinuationReturnCount += 1 }
        await MockFailure.sleep(self.playlistContinuationDelay)
        await self.beforePlaylistContinuationReturn?(token)
        try self.failure.check()
        if !self.forcedPlaylistContinuationResponses.isEmpty {
            return self.forcedPlaylistContinuationResponses.removeFirst()
        }
        let parts = token.split(separator: "|").map(String.init)
        guard parts.count == 3, let index = Int(parts[2]), let pages = self.playlistContinuationTracks[PlaylistID(parts[1])], index < pages.count else {
            return PlaylistContinuationResponse(tracks: [], continuationToken: nil)
        }
        let next = index + 1 < pages.count ? Self.token(PlaylistID(parts[1]), index + 1) : nil
        return PlaylistContinuationResponse(tracks: pages[index], continuationToken: next)
    }

    func getPlaylistAllTracks(playlistId: PlaylistID) throws -> [Song] {
        try self.failure.check()
        if let tracks = self.playlistAllTracks[playlistId] {
            return tracks
        }
        guard let detail = self.playlistDetails[playlistId] else {
            throw YTMusicError.parseError(message: "Playlist not found: \(playlistId)")
        }
        return detail.tracks + (self.playlistContinuationTracks[playlistId] ?? []).flatMap(\.self)
    }

    func createPlaylist(_ call: CreatePlaylistCall) async throws -> PlaylistID {
        self.createPlaylistCalls.append(call)
        await self.beforeCreatePlaylistReturn?()
        try self.failure.check()
        return "PLCREATED"
    }

    func addSongToPlaylist(videoId: String, playlistId: PlaylistID) throws {
        self.addSongToPlaylistCalls.append(AddSongToPlaylistCall(videoId: videoId, playlistId: playlistId))
        try self.failure.check()
        guard self.library.shouldAutoUpdatePlaylistLibraryOnMutation, let song = self.playback.songResponses[videoId] else { return }
        self.updateDetails(of: playlistId) { detail in
            detail.entries.contains { $0.song.videoId == videoId } ? nil : (detail.entries + [PlaylistEntry(song)], 1)
        }
    }

    func removeSongFromPlaylist(videoId: String, setVideoId: String, playlistId: PlaylistID) async throws {
        self.removeSongFromPlaylistCalls.append(RemoveSongFromPlaylistCall(videoId: videoId, setVideoId: setVideoId, playlistId: playlistId))
        if self.shouldWaitForRemoveSongFromPlaylistResponse {
            await withCheckedContinuation { self.removeSongWaiters.append($0) }
        }
        try await self.removeSongFromPlaylistHandler?(videoId, setVideoId, playlistId)
        if let error = self.removeSongFromPlaylistError {
            throw error
        }
        try self.failure.check()
        guard self.library.shouldAutoUpdatePlaylistLibraryOnMutation else { return }
        self.updateDetails(of: playlistId) { detail in
            (detail.entries.filter { $0.setVideoId != setVideoId }, -1)
        }
    }

    func deletePlaylist(playlistId: PlaylistID) async throws {
        self.deletePlaylistIds.append(playlistId)
        if let beforeDeletePlaylistReturn {
            await beforeDeletePlaylistReturn(playlistId)
            try Task.checkCancellation()
        }
        try self.failure.check()
        self.library.removePlaylist(playlistId)
        self.playlistDetails[playlistId] = nil
    }

    func resumeNextRemoveSongFromPlaylistResponse() {
        guard !self.removeSongWaiters.isEmpty else { return }
        self.removeSongWaiters.removeFirst().resume()
    }

    func reset() {
        self.getPlaylistIds = []
        self.getPlaylistDelay = nil
        self.getPlaylistGate = nil
        self.beforeGetPlaylistReturn = nil
        self.beforePlaylistContinuationReturn = nil
        self.getPlaylistContinuationTokens = []
        self.getPlaylistContinuationRequiresAuthFlags = []
        self.playlistAllTracks = [:]
        self.createPlaylistCalls = []
        self.beforeCreatePlaylistReturn = nil
        self.beforeDeletePlaylistReturn = nil
        self.addSongToPlaylistCalls = []
        self.deletePlaylistIds = []
    }

    private static func key(_ id: TrackCollectionID) -> PlaylistID {
        switch id {
        case let .playlist(id): id
        case let .album(id): PlaylistID(id.rawValue)
        case .uploads: PlaylistID(id.browseID)
        }
    }

    private static func token(_ playlistId: PlaylistID, _ index: Int) -> String {
        "mock-playlist-continuation|\(playlistId)|\(index)"
    }

    private func updateDetails(of playlistId: PlaylistID, _ change: (TrackCollectionDetail) -> ([PlaylistEntry], Int)?) {
        guard var detail = self.playlistDetails[playlistId], let (entries, delta) = change(detail) else { return }
        detail.entries = entries
        detail.collection.trackCount = detail.collection.trackCount.map { max(0, $0 + delta) }
        self.playlistDetails[playlistId] = detail
    }
}
