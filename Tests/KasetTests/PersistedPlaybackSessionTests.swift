import Foundation
import Testing
@testable import Kaset

@Suite("Persisted playback order", .tags(.service))
struct PersistedPlaybackSessionTests {
    private static func session(_ queue: PlaybackQueue) -> PersistedPlaybackSession {
        PersistedPlaybackSession(
            queue: queue, currentID: queue.current?.id, clock: (0, 180), currentVideoId: queue.current?.song.videoId,
            ownerScope: PersistedPlaybackSession.authenticatedScope, shuffleMode: .on
        )
    }

    @Test("Unshuffling an edited session skips removals and keeps additions")
    func editedShuffle() throws {
        let original = TestFixtures.makeSongs(count: 4).map { QueueEntry(song: $0) }
        var queue = PlaybackQueue(entries: [original[2], original[1], original[3], original[0]], order: .shuffled(original: original))
        queue.remove { $0.id == original[1].id }
        queue.insertNext([QueueEntry(song: TestFixtures.makeSong(id: "added"))])

        let data = try #require(Self.session(queue).encoded()).session
        let decoded = try JSONDecoder().decode(PersistedPlaybackSession.self, from: data)
        var restored = try #require(decoded.restoredQueue())
        let current = try #require(restored.current)
        restored.unshuffle()
        #expect(restored.songs.map(\.videoId) == ["video-0", "video-2", "video-3", "added"])
        #expect(restored.current == current)
        #expect(restored.currentIndex == 1)
    }

    @Test("The active slot takes the current entry once, even for a different video")
    func activeSlotPrecedence() throws {
        let song = TestFixtures.makeSong(id: "a")
        let other = TestFixtures.makeSong(id: "b")
        let entries = [QueueEntry(song: song), QueueEntry(song: song), QueueEntry(song: song, source: .suggested), QueueEntry(song: other)]
        var session = Self.session(PlaybackQueue(entries: entries, currentIndex: 1))
        session.preShuffleQueue = [other, song, song, song, other]
        session.preShuffleActiveIndex = 0
        session.preShuffleEntrySources = [.suggested, .queued]

        let restored = try #require(session.restoredQueue())
        guard case let .shuffled(original) = restored.order else {
            Issue.record("Missing shuffle order")
            return
        }
        #expect(original.map(\.id) == [1, 0, 2, 3].map { restored.entries[$0].id })
        #expect(original.map(\.source) == [.suggested, .queued, .suggested, .queued])
    }

    @Test("An earlier duplicate can consume the current entry before its active slot")
    func consumedCurrent() throws {
        let song = TestFixtures.makeSong(id: "a")
        let other = TestFixtures.makeSong(id: "b")
        var session = Self.session(PlaybackQueue(songs: [song, song, other]))
        session.preShuffleQueue = [song, other, song]
        session.preShuffleActiveIndex = 1
        session.preShuffleEntryIndices = [0, 2, 0]

        var restored = try #require(session.restoredQueue())
        let entries = restored.entries
        restored.unshuffle()
        #expect(restored.entries == [entries[0], entries[2], entries[1]])
    }

    @Test("Valid saved indices take precedence over duplicate and active-slot matching")
    func exactIndices() throws {
        let song = TestFixtures.makeSong(id: "a")
        var session = Self.session(PlaybackQueue(songs: [song, song]))
        session.preShuffleQueue = [song, song]
        session.preShuffleEntryIndices = [1, 0]
        session.preShuffleActiveIndex = 0

        let restored = try #require(session.restoredQueue())
        #expect(restored.order == .shuffled(original: [restored.entries[1], restored.entries[0]]))
    }

    @Test("Legacy sessions without index or source arrays match duplicates in queue order")
    func legacySession() throws {
        let payload = """
        {
          "queue": [{"id":"1","videoId":"a","artists":[],"title":"First"}, {"id":"2","videoId":"a","artists":[],"title":"Second"}],
          "currentIndex": 1, "progress": 0, "duration": 180,
          "preShuffleQueue": [{"id":"2","videoId":"a","artists":[],"title":"Old"}, {"id":"1","videoId":"a","artists":[],"title":"Old"}]
        }
        """
        let session = try JSONDecoder().decode(PersistedPlaybackSession.self, from: Data(payload.utf8))
        let restored = try #require(session.restoredQueue())
        #expect(restored.order == .shuffled(original: restored.entries))
        #expect(restored.entries.map(\.source) == [.queued, .queued])
    }
}
