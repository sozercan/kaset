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
        let playlistId: String
    }

    struct RemoveSongFromPlaylistCall: Equatable {
        let videoId: String
        let setVideoId: String
        let playlistId: String
    }

    let failure: MockFailure
    let playback: MockPlaybackAPI
    let library: MockLibraryAPI
    var playlistDetails: [String: PlaylistDetail] = [:]
    var playlistAllTracks: [String: [Song]] = [:]
    var playlistContinuationTracks: [String: [[Song]]] = [:]
    var forcedPlaylistContinuationResponses: [PlaylistContinuationResponse] = []
    var getPlaylistDelay: Duration?
    var getPlaylistGate: AsyncGate?
    var getPlaylistError: (any Error)?
    var beforeGetPlaylistReturn: (@Sendable (String) async -> Void)?
    var playlistContinuationDelay: Duration?
    var beforePlaylistContinuationReturn: (@Sendable (String) async -> Void)?
    var getPlaylistIds: [String] = []
    var getPlaylistContinuationTokens: [String] = []
    var getPlaylistContinuationRequiresAuthFlags: [Bool] = []
    var getPlaylistContinuationReturnCount = 0
    var createPlaylistCalls: [CreatePlaylistCall] = []
    var beforeCreatePlaylistReturn: (@MainActor () async -> Void)?
    var beforeDeletePlaylistReturn: (@MainActor (String) async -> Void)?
    var addSongToPlaylistCalls: [AddSongToPlaylistCall] = []
    var removeSongFromPlaylistCalls: [RemoveSongFromPlaylistCall] = []
    var deletePlaylistIds: [String] = []
    var removeSongFromPlaylistError: (any Error)?
    var removeSongFromPlaylistHandler: ((String, String, String) async throws -> Void)?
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

    func getPlaylist(id: String) async throws -> PlaylistTracksResponse {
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
        return PlaylistTracksResponse(detail: detail, continuationToken: hasContinuation ? Self.token(id, 0) : nil)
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
        guard parts.count == 3, let index = Int(parts[2]), let pages = self.playlistContinuationTracks[parts[1]], index < pages.count else {
            return PlaylistContinuationResponse(tracks: [], continuationToken: nil)
        }
        let next = index + 1 < pages.count ? Self.token(parts[1], index + 1) : nil
        return PlaylistContinuationResponse(tracks: pages[index], continuationToken: next)
    }

    func getPlaylistAllTracks(playlistId: String) throws -> [Song] {
        try self.failure.check()
        if let tracks = self.playlistAllTracks[playlistId] {
            return tracks
        }
        guard let detail = self.playlistDetails[playlistId] else {
            throw YTMusicError.parseError(message: "Playlist not found: \(playlistId)")
        }
        return detail.tracks + (self.playlistContinuationTracks[playlistId] ?? []).flatMap(\.self)
    }

    func createPlaylist(_ call: CreatePlaylistCall) async throws -> String {
        self.createPlaylistCalls.append(call)
        await self.beforeCreatePlaylistReturn?()
        try self.failure.check()
        return "PLCREATED"
    }

    func addSongToPlaylist(videoId: String, playlistId: String) throws {
        self.addSongToPlaylistCalls.append(AddSongToPlaylistCall(videoId: videoId, playlistId: playlistId))
        try self.failure.check()
        guard self.library.shouldAutoUpdatePlaylistLibraryOnMutation, let song = self.playback.songResponses[videoId] else { return }
        self.updateDetails(of: playlistId) { detail in
            detail.tracks.contains { $0.videoId == videoId } ? nil : (detail.tracks + [song], 1)
        }
    }

    func removeSongFromPlaylist(videoId: String, setVideoId: String, playlistId: String) async throws {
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
            (detail.tracks.filter { $0.playlistSetVideoId != setVideoId }, -1)
        }
    }

    func deletePlaylist(playlistId: String) async throws {
        self.deletePlaylistIds.append(playlistId)
        if let beforeDeletePlaylistReturn {
            await beforeDeletePlaylistReturn(playlistId)
            try Task.checkCancellation()
        }
        try self.failure.check()
        self.library.removePlaylist(playlistId)
        let key = LibraryContentIdentity.playlistKey(for: playlistId)
        self.playlistDetails = self.playlistDetails.filter { entry in
            LibraryContentIdentity.playlistKey(for: entry.key) != key && LibraryContentIdentity.playlistKey(for: entry.value.id) != key
        }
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

    private static func token(_ playlistId: String, _ index: Int) -> String {
        "mock-playlist-continuation|\(playlistId)|\(index)"
    }

    private func updateDetails(of playlistId: String, _ change: (PlaylistDetail) -> ([Song], Int)?) {
        let key = LibraryContentIdentity.playlistKey(for: playlistId)
        for (id, detail) in self.playlistDetails
            where LibraryContentIdentity.playlistKey(for: id) == key || LibraryContentIdentity.playlistKey(for: detail.id) == key
        {
            guard let (tracks, delta) = change(detail) else { continue }
            let playlist = Playlist(
                id: detail.id,
                title: detail.title,
                description: detail.description,
                thumbnailURL: detail.thumbnailURL,
                trackCount: detail.trackCount.map { max(0, $0 + delta) },
                author: detail.author
            )
            self.playlistDetails[id] = PlaylistDetail(playlist: playlist, tracks: tracks, duration: detail.duration)
        }
    }
}
