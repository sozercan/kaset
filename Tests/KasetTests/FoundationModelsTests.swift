import Foundation
import Testing
@testable import Kaset

@Suite(.serialized)
@MainActor
struct FoundationModelsTests {
    @Test("Prompt budgets find the largest fitting count, including zero")
    func largestFitting() async {
        guard #available(macOS 26.0, *) else { return }

        #expect(await PromptBudget.largestFitting(upTo: 6) { $0 <= 3 } == 3)
        #expect(await PromptBudget.largestFitting(upTo: 4) { $0 == 0 } == 0)
    }

    @Test("Middle truncation keeps both ends and can drop everything")
    func middleTruncate() {
        guard #available(macOS 26.0, *) else { return }
        let truncated = PromptBudget.middleTruncate("abcdefghij1234567890klmnopqrst", targetLength: 20, marker: "...")

        #expect(truncated == "abcdefghi...mnopqrst")
        #expect(PromptBudget.middleTruncate("small input", targetLength: 3, marker: "...") == "sma")
        #expect(PromptBudget.middleTruncate("abcdefghij", targetLength: 0, marker: "...").isEmpty)
    }

    @Test("Queue track lines keep the current song inside the visible window")
    func queueTrackLines() {
        guard #available(macOS 26.0, *) else { return }
        let songs = (1 ... 10).map { Song(id: "v\($0)", title: "Song \($0)", artists: [Artist(id: "a\($0)", name: "Artist \($0)")], videoId: "v\($0)") }

        let lines = CommandBarPrompts.queueTrackLines(from: songs, currentIndex: 7, isPlaying: true, limit: 5)

        #expect(lines.count == 5)
        #expect(lines.first?.hasPrefix("4. ") == true)
        #expect(lines.contains { $0.contains("[NOW PLAYING] Song 8") })
        #expect(lines.last?.hasPrefix("8. ") == true)

        let unanchored = CommandBarPrompts.queueTrackLines(from: songs, currentIndex: nil, isPlaying: true, limit: 3)
        #expect(unanchored == ["1. [UP NEXT] Song 1 - Artist 1", "2. [UP NEXT] Song 2 - Artist 2", "3. [UP NEXT] Song 3 - Artist 3"])
    }

    @Test("Optimized prompts stay shorter and keep their structured guidance")
    func prompts() {
        guard #available(macOS 26.0, *) else { return }
        let command = CommandBarPrompts.commandBarInstructions(version: .optimized26_4AndLater)
        let queue = CommandBarPrompts.queueDescriptionPrompt(trackList: "8. Nights", totalTracks: 100, shownTracks: 1, version: .optimized26_4AndLater)
        let playlist = FoundationModelsPromptLibrary.playlistRefinementPrompt(
            trackList: "", totalTracks: 10, shownTracks: 0, request: "Remove duplicates", version: .optimized26_4AndLater
        )
        let line = FoundationModelsPromptLibrary.playlistTrackLines(
            from: [Song(id: "v1", title: String(repeating: "T", count: 60), artists: [Artist(id: "a", name: "A")], videoId: "v1")], limit: 1
        )

        #expect(command.count < CommandBarPrompts.commandBarInstructions(version: .legacy26_0To26_3).count)
        #expect(command.contains("inspectQueue") && command.contains("clearQueue"))
        #expect(CommandBarPrompts.queueDescriptionInstructions(version: .optimized26_4AndLater).contains("QueueAnalysisSummary"))
        #expect(queue.contains("Analyze the queue's momentum"))
        #expect(playlist.contains("No track details fit in the on-device context window."))
        #expect(line == ["1. \(String(repeating: "T", count: 50)) - A (video ID: v1)"])
    }

    @Test("Playlist changes drop empty or unchanged reordering")
    func playlistChanges() {
        guard #available(macOS 26.0, *) else { return }
        let original = ["v1", "v2", "v3"]
        let changes = { (order: [String]) in
            PlaylistChanges(removals: [], reorderedIds: order, reasoning: "").normalized(forOriginalTrackIds: original).reorderedIds
        }

        #expect(changes([]).isEmpty)
        #expect(changes(original).isEmpty)
        #expect(changes(["v3", "v1", "v2"]) == ["v3", "v1", "v2"])
    }

    @Test("Partial queue analysis prefers the summary and otherwise builds from fields")
    func partialDisplayText() {
        guard #available(macOS 26.0, *) else { return }
        let full = QueueAnalysisSummary(opening: "Soft start.", vibe: "warm", highlights: ["Dreams"], summary: " Done. ")
        let partial = QueueAnalysisSummary(opening: "Soft start.", vibe: "warm", highlights: ["Dreams", "Nights"], summary: "")

        #expect(full.asPartiallyGenerated().displayText == "Done.")
        #expect(partial.asPartiallyGenerated().displayText == "Soft start. Vibe: warm. Dreams, Nights")
    }

    @Test("Disabling intelligence persists and gates availability")
    func disabledByUser() throws {
        guard #available(macOS 26.0, *) else { return }
        let suiteName = "FoundationModelsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let service = FoundationModelsService(defaults: defaults)

        service.isDisabledByUser = true
        #expect(defaults.bool(forKey: "intelligence.disabled"))
        #expect(!service.isAvailable)
        #expect(FoundationModelsService(defaults: defaults).isDisabledByUser)
        service.isDisabledByUser = false
        #expect(!defaults.bool(forKey: "intelligence.disabled"))
    }
}
