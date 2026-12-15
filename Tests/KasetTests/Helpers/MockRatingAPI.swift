import Foundation
@testable import Kaset

@MainActor
final class MockRatingAPI {
    let failure: MockFailure
    var rateSongDelay: Duration?
    var rateSongErrors: [(any Error)?] = []
    var beforeRateSongReturn: (@Sendable (String, LikeStatus) async -> Void)?
    var rateSongVideoIds: [String] = []
    var rateSongRatings: [LikeStatus] = []
    var appliedRateSongRatings: [LikeStatus] = []
    var editSongLibraryStatusResponseDelays: [Duration] = []
    var editSongLibraryStatusErrors: [(any Error)?] = []
    var beforeEditSongLibraryStatusReturn: (@Sendable ([String]) async -> Void)?
    var editSongLibraryStatusTokens: [[String]] = []
    var appliedEditSongLibraryStatusTokens: [[String]] = []

    var rateSongCalled: Bool {
        !self.rateSongVideoIds.isEmpty
    }

    var editSongLibraryStatusCalled: Bool {
        !self.editSongLibraryStatusTokens.isEmpty
    }

    init(failure: MockFailure) {
        self.failure = failure
    }

    func rateSong(videoId: String, rating: LikeStatus) async throws {
        self.rateSongVideoIds.append(videoId)
        self.rateSongRatings.append(rating)
        await MockFailure.sleep(self.rateSongDelay)
        await self.beforeRateSongReturn?(videoId, rating)
        if !self.rateSongErrors.isEmpty, let error = self.rateSongErrors.removeFirst() {
            throw error
        }
        try self.failure.check()
        self.appliedRateSongRatings.append(rating)
    }

    func editSongLibraryStatus(feedbackTokens: [String]) async throws {
        self.editSongLibraryStatusTokens.append(feedbackTokens)
        if !self.editSongLibraryStatusResponseDelays.isEmpty {
            await MockFailure.sleep(self.editSongLibraryStatusResponseDelays.removeFirst())
        }
        await self.beforeEditSongLibraryStatusReturn?(feedbackTokens)
        if !self.editSongLibraryStatusErrors.isEmpty, let error = self.editSongLibraryStatusErrors.removeFirst() {
            throw error
        }
        try self.failure.check()
        self.appliedEditSongLibraryStatusTokens.append(feedbackTokens)
    }

    func reset() {
        self.rateSongDelay = nil
        self.rateSongErrors = []
        self.beforeRateSongReturn = nil
        self.rateSongVideoIds = []
        self.rateSongRatings = []
        self.appliedRateSongRatings = []
        self.editSongLibraryStatusResponseDelays = []
        self.editSongLibraryStatusErrors = []
        self.beforeEditSongLibraryStatusReturn = nil
        self.editSongLibraryStatusTokens = []
        self.appliedEditSongLibraryStatusTokens = []
    }
}
