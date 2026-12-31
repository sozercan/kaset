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

    @Test("nextSuggestionSlot seeds from the everyN-th original counting from the current track")
    func slotBasicCadence() {
        let entries = ["A", "B", "C", "D", "E", "F"].map { self.entry($0) }
        #expect(SmartShuffle.nextSuggestionSlot(in: entries, afterIndex: 0, everyN: 3, exhaustedSeeds: []) == 2)
    }

    @Test("nextSuggestionSlot counts from the current track, not the queue start")
    func slotCountsFromCurrent() {
        let entries = ["A", "B", "C", "D", "E", "F"].map { self.entry($0) }
        #expect(SmartShuffle.nextSuggestionSlot(in: entries, afterIndex: 2, everyN: 2, exhaustedSeeds: []) == 3)
    }

    @Test("nextSuggestionSlot returns nil when fewer than everyN originals are ahead")
    func slotNilWhenTooFew() {
        let entries = ["A", "B"].map { self.entry($0) }
        #expect(SmartShuffle.nextSuggestionSlot(in: entries, afterIndex: 0, everyN: 3, exhaustedSeeds: []) == nil)
    }

    @Test("nextSuggestionSlot skips a gap already filled with a suggestion (idempotent)")
    func slotSkipsFilledGap() {
        let entries = [
            self.entry("A"), self.entry("B"), self.entry("C"),
            self.entry("S", source: .suggested),
            self.entry("D"), self.entry("E"), self.entry("F"),
        ]
        #expect(SmartShuffle.nextSuggestionSlot(in: entries, afterIndex: 0, everyN: 3, exhaustedSeeds: []) == 6)
    }

    @Test("nextSuggestionSlot skips a slot whose seed is exhausted")
    func slotSkipsExhaustedSeed() {
        let entries = ["A", "B", "C", "D", "E", "F"].map { self.entry($0) }
        #expect(SmartShuffle.nextSuggestionSlot(in: entries, afterIndex: 0, everyN: 3, exhaustedSeeds: ["C"]) == 5)
    }

    @Test("Stripping suggestions removes suggestions but keeps the current track even if suggested")
    func strip() {
        let a = self.entry("A")
        let s1 = self.entry("S1", source: .suggested)
        let b = self.entry("B")
        #expect(PlaybackQueue(entries: [a, s1, b]).strippingSuggestions(keeping: nil).entries.map(\.song.videoId) == ["A", "B"])
        #expect(PlaybackQueue(entries: [a, s1, b]).strippingSuggestions(keeping: s1.id).entries.map(\.song.videoId) == ["A", "S1", "B"])
    }
}
