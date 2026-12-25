import Foundation
import Testing
@testable import Kaset

@Suite("Playback queue", .tags(.service))
struct PlaybackQueueTests {
    private static func queue(_ ids: [String], current: Int = 0) -> PlaybackQueue {
        PlaybackQueue(songs: ids.map { TestFixtures.makeSong(id: $0) }, currentIndex: current)
    }

    private static func entry(_ id: String, source: QueueEntry.Source = .queued) -> QueueEntry {
        QueueEntry(song: TestFixtures.makeSong(id: id), source: source)
    }

    @Test("Edits keep the current entry selected")
    func editsFollowCurrentEntry() throws {
        var queue = Self.queue(["a", "b", "c"], current: 1)
        let current = try #require(queue.current)

        queue.insertNext([Self.entry("n")])
        #expect(queue.songs.map(\.videoId) == ["a", "b", "n", "c"])
        queue.append([Self.entry("z")])
        queue.remove { $0.song.videoId == "a" }
        #expect(queue.current == current)
        #expect(queue.currentIndex == 0)

        let tail = try #require(queue.entries.last)
        let moved = queue.move(tail.id, before: current.id)
        let movedOntoItself = queue.move(current.id, before: current.id)
        #expect(moved)
        #expect(!movedOntoItself)
        #expect(queue.songs.map(\.videoId) == ["z", "b", "n", "c"])
        #expect(queue.current == current)
    }

    @Test("Removing the current entry selects its successor and clamps at the end")
    func removingCurrentSelectsSuccessor() {
        var queue = Self.queue(["a", "b", "c"], current: 1)
        queue.remove { $0.song.videoId == "b" }
        #expect(queue.current?.song.videoId == "c")
        queue.remove { $0.song.videoId == "c" }
        #expect(queue.current?.song.videoId == "a")
        queue.remove { _ in true }
        #expect(queue.current == nil)
        #expect(queue.upcomingCount == 0)
    }

    @Test("Advancing wraps only when requested")
    func indexAfterWraps() {
        let queue = Self.queue(["a", "b"])
        #expect(queue.index(after: 0, wrapping: false) == 1)
        #expect(queue.index(after: 1, wrapping: false) == nil)
        #expect(queue.index(after: 1, wrapping: true) == 0)
        #expect(PlaybackQueue().index(after: 0, wrapping: true) == nil)
    }

    @Test("Shuffle keeps the current entry first and unshuffle restores the remembered order")
    func shuffleRoundTrip() throws {
        var queue = Self.queue(["a", "b", "c", "d", "e"], current: 2)
        let current = try #require(queue.current)
        queue.shuffle(rememberingOrder: true)
        #expect(queue.currentIndex == 0)
        #expect(queue.current == current)
        #expect(Set(queue.songs.map(\.videoId)) == ["a", "b", "c", "d", "e"])

        queue.append([Self.entry("added")])
        queue.unshuffle()
        #expect(queue.order == .natural)
        #expect(queue.songs.map(\.videoId) == ["a", "b", "c", "d", "e", "added"])
        #expect(queue.current == current)
    }

    @Test("Shuffling what is up next keeps the played and current entries in place")
    func shuffleUpcomingKeepsPlayedEntries() {
        let entries = (0 ..< 40).map { QueueEntry(song: TestFixtures.makeSong(id: "song-\($0)")) }
        var queue = PlaybackQueue(entries: entries, currentIndex: 3)

        queue.shuffleUpcoming()

        #expect(Array(queue.entries.prefix(4)) == Array(entries.prefix(4)))
        #expect(queue.currentIndex == 3)
        #expect(queue.order == .natural)
        #expect(queue.entries != entries)
        #expect(Set(queue.entries.map(\.id)) == Set(entries.map(\.id)))
    }

    @Test("Shuffling what is up next does nothing on the last entry")
    func shuffleUpcomingOnLastEntry() {
        let entries = ["a", "b"].map { QueueEntry(song: TestFixtures.makeSong(id: $0)) }
        var queue = PlaybackQueue(entries: entries, currentIndex: 1)

        queue.shuffleUpcoming()

        #expect(queue.entries == entries)
    }

    @Test("Unshuffle places an entry added during shuffle at its played position")
    func unshuffleKeepsUnrememberedCurrent() {
        var queue = Self.queue(["a", "b", "c"])
        queue.shuffle(rememberingOrder: true)
        let added = Self.entry("new")
        queue.insertNext([added])
        queue.select(1)
        queue.unshuffle()
        #expect(queue.current == added)
        #expect(queue.songs.count == 4)
    }

    @Test("Duplicates collapse onto the preferred entry")
    func removeDuplicatesPrefersOwner() throws {
        var queue = Self.queue(["a", "b", "a", "c"], current: 2)
        let owner = try #require(queue.current)
        #expect(queue.hasDuplicates)
        queue.removeDuplicates(preferring: owner.id)
        #expect(queue.songs.map(\.videoId) == ["a", "b", "c"])
        #expect(queue.current == owner)
        #expect(!queue.hasDuplicates)
    }

    @Test("Upcoming entries are replaced after an anchor without touching history")
    func replaceUpcoming() throws {
        var queue = Self.queue(["a", "b", "c", "d"], current: 1)
        let anchor = try #require(queue.current)
        queue.replaceUpcoming(after: anchor.id, with: [Self.entry("x"), Self.entry("y")])
        #expect(queue.songs.map(\.videoId) == ["a", "b", "x", "y"])
        #expect(queue.current == anchor)
    }

    @Test("Stripping suggestions also strips them from the remembered order")
    func stripSuggestionsFromShuffledOrder() {
        let suggestion = Self.entry("s", source: .suggested)
        var queue = PlaybackQueue(entries: [Self.entry("a"), suggestion, Self.entry("b")])
        queue.shuffle(rememberingOrder: true)
        let stripped = queue.strippingSuggestions(keeping: nil)
        #expect(!stripped.songs.contains { $0.videoId == "s" })
        #expect(!stripped.naturalOrder.contains(suggestion))
        #expect(queue.strippingSuggestions(keeping: suggestion.id).songs.contains { $0.videoId == "s" })
    }

    @Test("Song updates reach both the live and remembered orders")
    func mapSongsUpdatesBothOrders() {
        var queue = Self.queue(["a", "b"])
        queue.shuffle(rememberingOrder: true)
        queue.mapSongs { song in
            var updated = song
            updated.libraryMembership = .saved
            return updated
        }
        #expect(queue.songs.allSatisfy { $0.libraryMembership == .saved })
        #expect(queue.naturalOrder.allSatisfy { $0.song.libraryMembership == .saved })
    }
}
