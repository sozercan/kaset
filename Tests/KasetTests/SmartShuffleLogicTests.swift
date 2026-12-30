import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.service))
@MainActor
struct SmartShuffleLogicTests {
    private func entry(_ id: String, source: QueueEntry.Source = .queued) -> QueueEntry {
        QueueEntry(id: UUID(), song: TestFixtures.makeSong(id: id), source: source)
    }

    @Test("dedupeSuggestions drops existing ids, in-list dupes, and unplayable songs")
    func dedupe() {
        let existing: Set = ["dup"]
        let candidates = [
            TestFixtures.makeSong(id: "a"),
            TestFixtures.makeSong(id: "dup"),
            TestFixtures.makeSong(id: "b"),
            TestFixtures.makeSong(id: "b"),
            Song(id: "u", title: "U", artists: [], videoId: "u", isPlayable: false),
        ]
        let result = SmartShuffle.dedupeSuggestions(candidates, against: existing)
        #expect(result.map(\.videoId) == ["a", "b"])
    }

    @Test("The next suggestion slot counts originals from the current track, skipping filled gaps and exhausted seeds", arguments: [
        (["A", "B", "C", "D", "E", "F"], 0, 3, [String](), 2 as Int?),
        (["A", "B", "C", "D", "E", "F"], 2, 2, [], 3),
        (["A", "B"], 0, 3, [], nil),
        (["A", "B", "C", "suggested", "D", "E", "F"], 0, 3, [], 6),
        (["A", "B", "C", "D", "E", "F"], 0, 3, ["C"], 5),
    ])
    func nextSuggestionSlot(ids: [String], current: Int, everyN: Int, exhausted: [String], expected: Int?) {
        let entries = ids.map { self.entry($0, source: $0 == "suggested" ? .suggested : .queued) }
        #expect(SmartShuffle.nextSuggestionSlot(in: entries, afterIndex: current, everyN: everyN, exhaustedSeeds: Set(exhausted)) == expected)
    }
}
