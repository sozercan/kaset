import Foundation
import Observation
import Testing
@testable import Kaset

@Suite("Playback session persistence", .serialized, .tags(.service))
@MainActor
struct PlaybackSessionStoreTests {
    private let harness = PlayerHarness()

    private func restored() -> PlayerService {
        let player = PlayerService()
        player.webPlayer = FakeMusicWebPlayer()
        player.queuePersistenceDefaults = self.harness.defaults
        player.smartShuffleConfig = self.harness.player.smartShuffleConfig
        return player
    }

    @Test("A saved session restores queue, shuffle order, position, and stays deferred")
    func roundTrip() async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a", "b", "c", "d"), startingAt: 2)
        self.harness.confirm(progress: 33)
        player.toggleShuffle()
        let shuffled = player.queue.map(\.videoId)
        player.session.save()

        let restored = self.restored()
        #expect(restored.session.restore())
        #expect(restored.queue.map(\.videoId) == shuffled)
        #expect(restored.currentTrack?.videoId == "c")
        #expect(restored.shuffleMode == .on)
        #expect(restored.binding == .deferred(resumeAt: 33))
        #expect(restored.state == .paused)

        restored.toggleShuffle()
        #expect(restored.queue.map(\.videoId) == ["a", "b", "c", "d"])
    }

    @Test("Suggestions are not persisted, except the one that is playing")
    func suggestionsAreTransient() {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        let suggestion = QueueEntry(song: TestFixtures.makeSong(id: "s"), source: .suggested)
        player.playbackQueue = PlaybackQueue(entries: [QueueEntry(song: TestFixtures.makeSong(id: "a")), suggestion], currentIndex: 0)
        player.currentTrack = player.queueEntries[0].song
        player.playingEntryID = player.queueEntries[0].id
        player.session.save()

        let restored = self.restored()
        restored.session.restore()
        #expect(restored.queue.map(\.videoId) == ["a"])
    }

    @Test("Guest sessions drop account metadata")
    func guestSessionsStripAccountMetadata() {
        defer { self.harness.tearDown() }
        var song = TestFixtures.makeSong(id: "a")
        song.libraryMembership = .saved
        song.feedbackTokens = FeedbackTokens(add: "mock-add", remove: "mock-remove")
        let player = self.harness.player
        player.playbackQueue = PlaybackQueue(songs: [song])
        player.currentTrack = song
        player.playingEntryID = player.queueEntries[0].id
        player.session.save(ownerScope: PersistedPlaybackSession.guestScope)

        let restored = self.restored()
        restored.session.restore()
        #expect(restored.session.restoredOwnerScope == PersistedPlaybackSession.guestScope)
        #expect(restored.queue.first?.feedbackTokens == nil)
        #expect(restored.queue.first?.libraryMembership == .unknown)
    }

    @Test("A legacy queue restores and a corrupt session falls back to it")
    func legacyRestore() throws {
        defer { self.harness.tearDown() }
        let songs = PlayerHarness.songs("a", "b")
        try self.harness.defaults.set(JSONEncoder().encode(songs), forKey: "kaset.saved.queue")
        self.harness.defaults.set(1, forKey: "kaset.saved.queueIndex")
        self.harness.defaults.set(Data("not json".utf8), forKey: "kaset.saved.playbackSession")

        let restored = self.restored()
        #expect(restored.session.restore())
        #expect(restored.queue.map(\.videoId) == ["a", "b"])
        #expect(restored.currentTrack?.videoId == "b")
        #expect(restored.binding == .deferred(resumeAt: 0))
    }

    @Test("Sign-out clears playback and the saved session")
    func signOutClears() async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        player.session.clearPlaybackForSignOut()

        #expect(player.queue.isEmpty)
        #expect(player.currentTrack == nil)
        #expect(self.harness.web.calls.contains(.tearDown))
        let restored = self.restored()
        #expect(!restored.session.restore())
        #expect(restored.queue.isEmpty)
    }

    @Test("Startup clears a restored session owned by the other account boundary", arguments: [false, true])
    func startupOwnershipBoundary(guestOwned: Bool) async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        player.session.save(ownerScope: guestOwned ? PersistedPlaybackSession.guestScope : PersistedPlaybackSession.authenticatedScope)

        let kept = self.restored()
        #expect(kept.session.restore())
        await confirmation("The theme updates when startup accepts the restored track") { changed in
            let artwork = withObservationTracking {
                kept.colorArtwork
            } onChange: {
                changed()
            }
            #expect(artwork.isEmpty)
            if guestOwned {
                kept.session.clearPlaybackForGuestStartup()
            } else {
                kept.session.clearGuestPlaybackForAuthenticatedStartup()
            }
        }
        #expect(kept.queue.map(\.videoId) == ["a", "b"])
        #expect(!kept.colorArtwork.isEmpty)

        let cleared = self.restored()
        #expect(cleared.session.restore())
        #expect(cleared.colorArtwork.isEmpty)
        if guestOwned {
            cleared.session.clearGuestPlaybackForAuthenticatedStartup()
        } else {
            cleared.session.clearPlaybackForGuestStartup()
        }
        #expect(cleared.queue.isEmpty)
        #expect(cleared.currentTrack == nil)
        #expect(cleared.colorArtwork.isEmpty)
        let next = self.restored()
        #expect(!next.session.restore())
    }

    @Test("Results requested before a privacy boundary cannot install a queue after it")
    func privacyBoundaryDiscardsPendingResults() async {
        defer { self.harness.tearDown() }
        let player = self.harness.player
        await player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        let intent = player.beginMusicPlaybackIntent()

        player.session.clearPlaybackForSignOut()

        #expect(player.queueLoader.installQueue(PlayerHarness.songs("b"), startingAt: 0, deferringSmartShuffleFill: false, intent: intent) == nil)
        #expect(player.queue.isEmpty)
    }

    @Test("Replaying a queue entry does not write its stale like status into the shared cache")
    func replayKeepsLikeCache() async {
        defer { self.harness.tearDown() }
        let likes = SongLikeStatusManager()
        let player = self.harness.player
        player.setSongLikeStatusManager(likes)
        var song = TestFixtures.makeSong(id: "a")
        song.likeStatus = .like
        await player.playQueue([song] + PlayerHarness.songs("b"), startingAt: 0)
        likes.setStatus(.indifferent, for: "a")

        await player.playFromQueue(at: 0)

        #expect(likes.status(for: "a") == .indifferent)
        #expect(player.currentTrackLikeStatus == .indifferent)
    }

    @Test("Switching accounts reloads the playing track without account metadata")
    func identitySwitchReloads() async {
        defer { self.harness.tearDown() }
        var song = TestFixtures.makeSong(id: "a")
        song.feedbackTokens = FeedbackTokens(add: "mock-add", remove: "mock-remove")
        let player = self.harness.player
        await player.playQueue([song], startingAt: 0)
        self.harness.confirm(progress: 12)
        let token = self.harness.load?.token
        let intent = player.currentMusicPlaybackIntent

        player.session.reloadCurrentTrackForIdentitySwitch()

        #expect(!player.acceptsMusicPlaybackIntent(intent))
        #expect(player.currentTrack?.feedbackTokens == nil)
        #expect(self.harness.load?.token != token)
        #expect(self.harness.load?.startAt == 12)
    }
}
