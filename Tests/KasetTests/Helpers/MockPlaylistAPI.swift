import Foundation
@testable import Kaset

@MainActor
final class MockPlaylistAPI {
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
    var addSongToPlaylistCalls: [AddSongToPlaylistCall] = []
    var removeSongFromPlaylistCalls: [RemoveSongFromPlaylistCall] = []
    var deletePlaylistIds: [String] = []
    var removeSongFromPlaylistHandler: ((String, String, String) async throws -> Void)?

    var getPlaylistContinuationCallCount: Int {
        self.getPlaylistContinuationTokens.count
    }

    init(failure: MockFailure, library: MockLibraryAPI) {
        self.failure = failure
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

    func addSongToPlaylist(videoId: String, playlistId: String) throws {
        self.addSongToPlaylistCalls.append(AddSongToPlaylistCall(videoId: videoId, playlistId: playlistId))
        try self.failure.check()
    }

    func removeSongFromPlaylist(videoId: String, setVideoId: String, playlistId: String) async throws {
        self.removeSongFromPlaylistCalls.append(RemoveSongFromPlaylistCall(videoId: videoId, setVideoId: setVideoId, playlistId: playlistId))
        try await self.removeSongFromPlaylistHandler?(videoId, setVideoId, playlistId)
        try self.failure.check()
    }

    func deletePlaylist(playlistId: String) throws {
        self.deletePlaylistIds.append(playlistId)
        try self.failure.check()
        self.library.removePlaylist(playlistId)
    }

    private static func token(_ playlistId: String, _ index: Int) -> String {
        "mock-playlist-continuation|\(playlistId)|\(index)"
    }
}
