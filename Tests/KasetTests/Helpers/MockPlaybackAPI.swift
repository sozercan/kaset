import Foundation
@testable import Kaset

@MainActor
final class MockPlaybackAPI {
    let failure: MockFailure
    var songResponses: [String: Song] = [:]
    var songLikeStatuses: [String: LikeStatus] = [:]
    var songLibraryStates: [String: SongLibraryState] = [:]
    var getSongDelay: Duration?
    var getSongErrors: [any Error] = []
    var getSongErrorsByCallCount: [Int: any Error] = [:]
    var beforeGetSongReturn: (@Sendable (String) async -> Void)?
    var getSongVideoIds: [String] = []
    var radioQueueSongs: [String: [Song]] = [:]
    var radioQueueErrors: [String: any Error] = [:]
    var getRadioQueueDelay: Duration?
    var getRadioQueueGate: AsyncGate?
    var beforeRadioQueueReturn: (@Sendable (String) async -> Void)?
    var getRadioQueueVideoIds: [String] = []
    var mixQueueResult = RadioQueueResult(songs: [], continuationToken: nil)
    var mixQueueContinuationResult = RadioQueueResult(songs: [], continuationToken: nil)
    var mixQueueContinuationResults: [RadioQueueResult] = []
    var mixQueueDelay: Duration?
    var mixQueueGate: AsyncGate?
    var mixQueueContinuationGate: AsyncGate?
    var beforeMixQueueReturn: (@Sendable (PlaylistID, String?) async -> Void)?
    var beforeMixQueueContinuationReturn: (@Sendable (String) async -> Void)?
    var getMixQueueCallCount = 0
    var getMixQueueContinuationCallCount = 0
    var lyricsResponses: [String: Lyrics] = [:]
    var accountsListResponse = AccountsListResponse(googleEmail: "test@gmail.com", accounts: [], selectedAccountID: nil)
    var accountsListStartedGate: AsyncGate?
    var accountsListReleaseGate: AsyncGate?
    var fetchAccountsListCallCount = 0

    var getSongCalled: Bool {
        !self.getSongVideoIds.isEmpty
    }

    var getRadioQueueCalled: Bool {
        !self.getRadioQueueVideoIds.isEmpty
    }

    init(failure: MockFailure) {
        self.failure = failure
    }

    func getSong(videoId: String) async throws -> SongDetails {
        self.getSongVideoIds.append(videoId)
        let callCount = self.getSongVideoIds.count
        await MockFailure.sleep(self.getSongDelay)
        await self.beforeGetSongReturn?(videoId)
        if let error = self.getSongErrorsByCallCount[callCount] {
            throw error
        }
        if !self.getSongErrors.isEmpty {
            throw self.getSongErrors.removeFirst()
        }
        try self.failure.check()
        let fallback = Song(id: videoId, title: "Mock Song", artists: [.text("Mock Artist")], videoId: videoId)
        return SongDetails(
            song: self.songResponses[videoId] ?? fallback,
            likeStatus: self.songLikeStatuses[videoId],
            library: self.songLibraryStates[videoId] ?? SongLibraryState()
        )
    }

    func getRadioQueue(videoId: String) async throws -> [Song] {
        self.getRadioQueueVideoIds.append(videoId)
        await self.getRadioQueueGate?.wait()
        await MockFailure.sleep(self.getRadioQueueDelay)
        try self.failure.check()
        if let error = self.radioQueueErrors[videoId] {
            throw error
        }
        await self.beforeRadioQueueReturn?(videoId)
        return self.radioQueueSongs[videoId] ?? []
    }

    func getMixQueue(playlistId: PlaylistID, startVideoId: String?) async throws -> RadioQueueResult {
        self.getMixQueueCallCount += 1
        await self.mixQueueGate?.wait()
        await MockFailure.sleep(self.mixQueueDelay)
        try self.failure.check()
        await self.beforeMixQueueReturn?(playlistId, startVideoId)
        return self.mixQueueResult
    }

    func getMixQueueContinuation(continuationToken: String) async throws -> RadioQueueResult {
        self.getMixQueueContinuationCallCount += 1
        let result = self.mixQueueContinuationResults.isEmpty ? self.mixQueueContinuationResult : self.mixQueueContinuationResults.removeFirst()
        await self.mixQueueContinuationGate?.wait()
        try self.failure.check()
        await self.beforeMixQueueContinuationReturn?(continuationToken)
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

    func reset() {
        self.getSongDelay = nil
        self.getSongErrors = []
        self.beforeGetSongReturn = nil
        self.getRadioQueueDelay = nil
        self.getRadioQueueGate = nil
        self.beforeRadioQueueReturn = nil
        self.getRadioQueueVideoIds = []
        self.mixQueueResult = RadioQueueResult(songs: [], continuationToken: nil)
        self.mixQueueContinuationResult = RadioQueueResult(songs: [], continuationToken: nil)
        self.mixQueueContinuationResults = []
        self.mixQueueDelay = nil
        self.mixQueueGate = nil
        self.mixQueueContinuationGate = nil
        self.beforeMixQueueReturn = nil
        self.beforeMixQueueContinuationReturn = nil
        self.getMixQueueCallCount = 0
        self.getMixQueueContinuationCallCount = 0
        self.accountsListStartedGate = nil
        self.accountsListReleaseGate = nil
        self.fetchAccountsListCallCount = 0
    }
}
