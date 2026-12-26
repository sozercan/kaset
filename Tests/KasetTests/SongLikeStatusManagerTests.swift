import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.service), .timeLimit(.minutes(1)))
@MainActor
struct SongLikeStatusManagerTests {
    let client = MockYTMusicClient()
    let manager = SongLikeStatusManager()

    init() {
        self.manager.setClient(self.client)
    }

    private func song(_ id: String, title: String = "Song") -> Song {
        Song(id: id, title: title, artists: [.artist(Artist(id: "UC1", name: "Artist"))], videoId: id)
    }

    @Test("Statuses read from a page fill in unknown songs and never replace a known status")
    func pageStatusesFillGaps() {
        self.manager.setStatus(.indifferent, for: "known")
        self.manager.fill(["known": .like, "new": .dislike])
        #expect(self.manager.status(for: "known") == .indifferent)
        #expect(self.manager.isDisliked(self.song("new")))
    }

    @Test("A song saved while it was liked does not bring the old like back")
    func savedSongCarriesNoLike() throws {
        let saved = #"{"id": "v1", "title": "Song", "artists": [], "videoId": "v1", "likeStatus": "LIKE", "isInLibrary": true}"#
        let song = try JSONDecoder().decode(Song.self, from: Data(saved.utf8))
        #expect(!self.manager.isLiked(song))
        self.manager.setStatus(.indifferent, for: "v1")
        #expect(!self.manager.isLiked(song))
        let encoded = try JSON(data: JSONEncoder().encode(song))
        #expect(!encoded["likeStatus"].exists)
    }

    @Test("Ratings apply optimistically, publish an event, and call the API", arguments: [LikeStatus.like, .dislike, .indifferent])
    func ratingSucceeds(status: LikeStatus) async {
        let song = self.song("v1")
        let task = self.manager.enqueueRating(song, status: status)
        #expect(self.manager.status(for: "v1") == status)
        #expect(self.manager.hasPendingRating(for: "v1"))
        #expect(self.manager.lastLikeEvent?.status == status)

        #expect(await task.value == status)
        #expect(!self.manager.hasPendingRating(for: "v1"))
        #expect(self.client.rateSongRatings == [status])
    }

    @Test("A failed rating rolls back to the confirmed status")
    func ratingFailureRollsBack() async {
        self.manager.setStatus(.dislike, for: "v1")
        self.client.rateSongErrors = [URLError(.notConnectedToInternet)]
        let result = await self.manager.enqueueRating(self.song("v1"), status: .like).value

        #expect(result == .dislike)
        #expect(self.manager.status(for: "v1") == .dislike)
        #expect(self.manager.lastLikeEventBatch?.events.last?.status == .dislike)
    }

    @Test("Queued ratings run in order and a failure rolls back to the last confirmed one")
    func queuedRatings() async {
        let song = self.song("v1")
        self.client.rateSongErrors = [nil, URLError(.notConnectedToInternet)]
        let first = self.manager.enqueueRating(song, status: .like)
        let second = self.manager.enqueueRating(song, status: .indifferent)
        let revision = self.manager.ratingRevision(for: "v1")

        _ = await first.value
        #expect(await second.value == .like)
        #expect(self.client.rateSongRatings == [.like, .indifferent])
        #expect(self.manager.status(for: "v1") == .like)
        #expect(revision != nil)
    }

    @Test("Seeding a status is ignored while a rating is pending")
    func setStatusIgnoredWhilePending() async {
        let gate = AsyncGate()
        self.client.beforeRateSongReturn = { _, _ in await gate.wait() }
        let task = self.manager.enqueueRating(self.song("v1"), status: .like)
        #expect(!self.manager.setStatus(.indifferent, for: "v1"))
        await gate.open()
        _ = await task.value
        #expect(self.manager.setStatus(.indifferent, for: "v1"))
    }

    @Test("Ratings for another account are rejected and switching accounts clears the cache")
    func accountScope() async {
        self.manager.setActiveAccountID("a")
        self.manager.setStatus(.like, for: "v1")
        let rejected = await self.manager.enqueueRating(self.song("v2"), status: .like, accountID: "b").value
        #expect(rejected == .indifferent)
        #expect(!self.client.rateSongCalled)

        self.manager.setActiveAccountID("b")
        #expect(self.manager.status(for: "v1") == nil)
    }

    @Test("Liked Music tracks reflect local likes and unlikes until the next load")
    func likedMusicOverlay() async {
        let kept = self.song("kept")
        let removed = self.song("removed")
        self.manager.recordLikedTracks([kept, removed])
        #expect(self.manager.isLiked(kept))

        _ = await self.manager.enqueueRating(self.song("new"), status: .like).value
        _ = await self.manager.enqueueRating(removed, status: .indifferent).value
        #expect(self.manager.likedMusicTracks(from: [kept, removed]).map(\.videoId) == ["new", "kept"])

        self.manager.beginLikedMusicLoad()
        #expect(self.manager.likedMusicTracks(from: [kept]).map(\.videoId) == ["kept"])
    }

    @Test("Liking a placeholder song fetches its metadata before it joins Liked Music")
    func placeholderMetadata() async {
        let placeholder = Song(id: "v1", title: "", artists: [], videoId: "v1")
        self.client.songResponses["v1"] = self.song("v1", title: "Full Title")
        _ = await self.manager.enqueueRating(placeholder, status: .like).value

        #expect(self.client.getSongVideoIds == ["v1"])
        #expect(self.manager.likedMusicTracks(from: []).map(\.title) == ["Full Title"])
    }

    @Test("Switching accounts drops every queued rating, not only the newest")
    func accountSwitchCancelsQueuedRatings() async {
        let gate = AsyncGate()
        self.manager.setActiveAccountID("a")
        self.client.beforeRateSongReturn = { _, _ in await gate.wait() }
        let ratings = [LikeStatus.like, .dislike, .indifferent].map { self.manager.enqueueRating(self.song("v1"), status: $0) }
        #expect(await eventually { self.client.rateSongCalled })
        self.manager.setActiveAccountID("b")
        await gate.open()
        for rating in ratings {
            _ = await rating.value
        }
        #expect(self.client.rateSongRatings == [.like])
        #expect(self.manager.status(for: "v1") == nil)
    }
}
