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
