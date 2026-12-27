import Testing
@testable import Kaset

@Suite("Queue list")
struct QueueListTests {
    @Test("Row IDs and offsets match every entry", arguments: [0, 1, 20000])
    func indexedIDs(count: Int) {
        let song = TestFixtures.makeSong(id: "repeat")
        let entries = (0 ..< count).map { _ in QueueEntry(song: song) }
        let rows = entries.indexedQueueIDs

        #expect(rows.count == count)
        #expect(rows.map(\.index) == Array(entries.indices))
        #expect(rows.map(\.id) == entries.map(\.id))
    }

    @Test("Reordering duplicate songs keeps the playing UUID and updates row positions")
    @MainActor
    func reorderedDuplicates() throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let player = harness.player
        let song = TestFixtures.makeSong(id: "repeat")
        let first = QueueEntry(song: song)
        let playing = QueueEntry(song: song)
        player.playbackQueue = PlaybackQueue(entries: [first, playing], currentIndex: 1)
        player.currentTrack = song
        player.playingEntryID = playing.id

        let original = player.queueEntries.indexedQueueIDs
        #expect(NowPlayingQueueView.position(of: 0, currentIndex: player.activePlaybackQueueIndex) == .played)
        let moved = player.playbackQueue.move(first.id, before: nil)
        #expect(moved)
        let rows = player.queueEntries.indexedQueueIDs
        #expect(original.map(\.id) == [first.id, playing.id])
        #expect(rows.map(\.id) == [playing.id, first.id])
        let current = try #require(rows.first { $0.id == player.queueEntryIDOwningCurrentPlayback })
        #expect(current.index == 0)
        #expect(NowPlayingQueueView.position(of: current.index, currentIndex: player.activePlaybackQueueIndex) == .current)
        #expect(NowPlayingQueueView.position(of: 1, currentIndex: player.activePlaybackQueueIndex) == .upcoming)

        player.currentTrack = TestFixtures.makeSong(id: "other")
        #expect(player.queueEntryIDOwningCurrentPlayback == nil)
        #expect(NowPlayingQueueView.position(of: 0, currentIndex: player.activePlaybackQueueIndex) == .upcoming)
    }
}
