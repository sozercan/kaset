import Foundation
import Testing
@testable import Kaset

@Suite("Persisted playback session")
struct PersistedPlaybackSessionTests {
    private static func snapshot(_ queue: PlaybackQueue) -> PersistedPlaybackSession {
        PersistedPlaybackSession(
            queue: queue,
            currentID: queue.current?.id,
            clock: (progress: 10, duration: 200),
            currentVideoId: nil,
            ownerScope: PersistedPlaybackSession.authenticatedScope,
            shuffleMode: .on
        )
    }

    @Test("A shuffled queue records where each original entry sits in the live order")
    func recordsPreShuffleIndices() throws {
        var queue = PlaybackQueue(songs: TestFixtures.makeSongs(count: 12), currentIndex: 4)
        queue.shuffle(rememberingOrder: true)
        let session = Self.snapshot(queue)

        guard case let .shuffled(original) = queue.order else {
            Issue.record("Queue should remember its original order")
            return
        }
        #expect(session.preShuffleEntryIndices.count == original.count)
        for (offset, index) in session.preShuffleEntryIndices.enumerated() {
            #expect(queue.entries[index].id == original[offset].id)
        }

        let restored = try #require(session.restoredQueue())
        #expect(restored.songs.map(\.videoId) == queue.songs.map(\.videoId))
        guard case let .shuffled(restoredOriginal) = restored.order else {
            Issue.record("Restored queue should keep its original order")
            return
        }
        #expect(restoredOriginal.map(\.song.videoId) == original.map(\.song.videoId))
    }

    @Test("Original entries that left the live queue are skipped")
    func skipsRemovedEntries() {
        let songs = TestFixtures.makeSongs(count: 6)
        let entries = songs.map { QueueEntry(song: $0) }
        let removed = entries[2]
        let live = entries.filter { $0.id != removed.id }.reversed()
        let queue = PlaybackQueue(entries: Array(live), currentIndex: 0, order: .shuffled(original: entries))

        let session = Self.snapshot(queue)

        #expect(session.preShuffleEntryIndices.count == entries.count - 1)
        #expect(session.preShuffleEntryIndices.map { queue.entries[$0].id } == entries.filter { $0.id != removed.id }.map(\.id))
    }

    @Test("Snapshotting a large shuffled queue stays fast")
    func largeShuffledQueueSnapshotIsFast() {
        var queue = PlaybackQueue(songs: TestFixtures.makeSongs(count: 20000), currentIndex: 0)
        queue.shuffle(rememberingOrder: true)

        let elapsed = ContinuousClock().measure {
            _ = Self.snapshot(queue)
        }

        #expect(elapsed < .seconds(2))
    }
}
