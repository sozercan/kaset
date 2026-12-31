import Testing
@testable import Kaset

struct CommandIntentParserTests {
    @Test("Deterministic controls are parsed locally", arguments: [
        ("pause", MusicIntent.Control.pause), ("resume", .resume), ("skip this song", .skip), ("previous track", .previous),
        ("i like this", .like), ("dislike this song", .dislike), ("clear queue", .clearQueue), ("shuffle my queue", .shuffleQueue),
    ])
    func controls(command: String, control: MusicIntent.Control) {
        #expect(CommandIntentParser.localIntent(for: command) == .control(control))
    }

    @Test("Words that only contain a control keyword are not controls", arguments: ["play backstreet boys", "play skippy", "play unlikely heroes"])
    func keywordsMatchWholeWords(command: String) {
        #expect(CommandIntentParser.localIntent(for: command) == nil)
        guard case .play = CommandIntentParser.fallbackIntent(for: command) else {
            Issue.record("Expected playback for \(command)")
            return
        }
    }

    @Test("Queue additions drop the destination", arguments: ["add jazz to queue", "add jazz to my queue", "Add jazz to the queue please"])
    func queueDestination(command: String) {
        #expect(CommandIntentParser.fallbackIntent(for: command) == .queue(Self.query("jazz", "jazz")))
    }

    @Test("K-pop is not read as pop")
    func specificGenreWins() {
        #expect(CommandIntentParser.fallbackIntent(for: "play some k-pop") == .play(Self.query("k-pop music", "some k-pop")))
    }

    @Test("Queue inspection phrases are detected without swallowing commands")
    func inspection() {
        for command in ["What's in my queue?", "show my queue", "What's playing next?", "Tell me what's coming up"] {
            #expect(CommandIntentParser.localIntent(for: command) == .inspectQueue, "\(command)")
        }
        for command in ["add jazz to queue", "show me Coming Up", "play jazz"] {
            #expect(CommandIntentParser.localIntent(for: command) == nil, "\(command)")
        }
        #expect(CommandIntentParser.localIntent(for: "next track") == .control(.skip))
    }

    @Test("Fallback parsing extracts searches, queue additions, and playback queries")
    func fallback() {
        #expect(CommandIntentParser.fallbackIntent(for: "Search for Billie Eilish") == .search("Billie Eilish"))
        #expect(CommandIntentParser.fallbackIntent(for: "Add jazz to queue") == .queue(Self.query("jazz", "jazz")))
        #expect(CommandIntentParser.fallbackIntent(for: "Play something chill") == .play(Self.query("chill music", "something chill")))
        #expect(CommandIntentParser.fallbackIntent(for: "play music for studying") == .play(Self.query("study music", "music for studying")))
        #expect(CommandIntentParser.fallbackIntent(for: "shuffle everything") == .control(.toggleShuffle))
    }

    private static func query(_ text: String, _ description: String) -> MusicIntent.Query {
        MusicIntent.Query(text: text, description: description, source: .search)
    }
}
