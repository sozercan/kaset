import Foundation
@testable import Kaset

@MainActor
final class MockPlaybackAPI {
    let failure: MockFailure
    var songResponses: [String: Song] = [:]
    var getSongErrors: [any Error] = []
    var getSongErrorsByCallCount: [Int: any Error] = [:]
    var beforeGetSongReturn: (@Sendable (String) async -> Void)?
    var getSongVideoIds: [String] = []
    var radioQueueSongs: [String: [Song]] = [:]
    var getRadioQueueGate: AsyncGate?
    var getRadioQueueVideoIds: [String] = []
    var mixQueueResult = RadioQueueResult(songs: [], continuationToken: nil)
    var mixQueueContinuationResult = RadioQueueResult(songs: [], continuationToken: nil)
    var mixQueueGate: AsyncGate?
    var mixQueueContinuationGate: AsyncGate?
    var getMixQueueCallCount = 0
    var getMixQueueContinuationCallCount = 0
    var lyricsResponses: [String: Lyrics] = [:]
    var accountsListResponse = AccountsListResponse(googleEmail: "test@gmail.com", accounts: [])
    var accountsListStartedGate: AsyncGate?
    var accountsListReleaseGate: AsyncGate?
    var fetchAccountsListCallCount = 0

    var getRadioQueueCalled: Bool {
        !self.getRadioQueueVideoIds.isEmpty
    }

    init(failure: MockFailure) {
        self.failure = failure
    }

    func getSong(videoId: String) async throws -> Song {
        self.getSongVideoIds.append(videoId)
        let callCount = self.getSongVideoIds.count
        await self.beforeGetSongReturn?(videoId)
        if let error = self.getSongErrorsByCallCount[callCount] {
            throw error
        }
        if !self.getSongErrors.isEmpty {
            throw self.getSongErrors.removeFirst()
        }
        try self.failure.check()
        let fallback = Song(id: videoId, title: "Mock Song", artists: [Artist(id: "mock-artist", name: "Mock Artist")], videoId: videoId)
        return self.songResponses[videoId] ?? fallback
    }

    func getRadioQueue(videoId: String) async throws -> [Song] {
        self.getRadioQueueVideoIds.append(videoId)
        await self.getRadioQueueGate?.wait()
        try self.failure.check()
        return self.radioQueueSongs[videoId] ?? []
    }

    func getMixQueue() async throws -> RadioQueueResult {
        self.getMixQueueCallCount += 1
        await self.mixQueueGate?.wait()
        try self.failure.check()
        return self.mixQueueResult
    }

    func getMixQueueContinuation() async throws -> RadioQueueResult {
        self.getMixQueueContinuationCallCount += 1
        let result = self.mixQueueContinuationResult
        await self.mixQueueContinuationGate?.wait()
        try self.failure.check()
        return result
    }

    func getLyrics(videoId: String) throws -> Lyrics {
        try self.failure.check()
        return self.lyricsResponses[videoId] ?? .unavailable
    }

    func fetchAccountsList() async throws -> AccountsListResponse {
        self.fetchAccountsListCallCount += 1
        await self.accountsListStartedGate?.open()
        await self.accountsListReleaseGate?.wait()
        try self.failure.check()
        return self.accountsListResponse
    }
}
