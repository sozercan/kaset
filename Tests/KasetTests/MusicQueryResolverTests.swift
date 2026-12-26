import Foundation
import Testing
@testable import Kaset

@Suite(.serialized)
@MainActor
struct MusicQueryResolverTests {
    struct Row: Sendable, CustomTestStringConvertible {
        enum Source: Sendable { case search, charts, moods }

        var command: String
        var subject: String
        var artist = ""
        var genre = ""
        var mood = ""
        var era = ""
        var version = ""
        var activity = ""
        var text: String
        var description: String
        var source: Source

        var testDescription: String {
            self.command
        }
    }

    @Test("Model output resolves to grounded search text, description, and source", arguments: Self.rows)
    func resolve(row: Row) {
        guard #available(macOS 26.0, *) else { return }
        let query = MusicQueryResolver.resolve(Self.parsed(row), command: row.command)

        #expect(query.text == row.text)
        #expect(query.description == row.description)
        #expect(Self.kind(of: query.source) == row.source)
    }

    @Test("Curated routing carries the user's own mood wording before the model's")
    func categoryTerms() throws {
        guard #available(macOS 26.0, *) else { return }
        let row = try #require(Self.rows.first { $0.command == "play calm music" })
        let query = MusicQueryResolver.resolve(Self.parsed(row), command: row.command)

        guard case let .moodsAndGenres(terms) = query.source else {
            Issue.record("Expected curated routing, got \(query.source)")
            return
        }
        #expect(terms.first == "calm")
        #expect(terms.contains("relaxing"))
    }

    @Test("Parsed actions map to typed intents")
    func intents() {
        guard #available(macOS 26.0, *) else { return }
        let empty = Row(command: "", subject: "", text: "", description: "", source: .search)

        #expect(Self.parsed(empty, action: .play).intent(for: "play") == .control(.resume))
        #expect(Self.parsed(empty, action: .shuffle, scope: "queue").intent(for: "shuffle my queue") == .control(.shuffleQueue))
        #expect(Self.parsed(empty, action: .shuffle).intent(for: "shuffle") == .control(.toggleShuffle))
        #expect(Self.parsed(empty, action: .shuffle, scope: "likes").intent(for: "shuffle my likes") == .shuffleLikedSongs)
        #expect(Self.parsed(empty, action: .inspectQueue).intent(for: "what's up next") == .inspectQueue)
        let search = Row(command: "", subject: "billie eilish", text: "", description: "", source: .search)
        #expect(Self.parsed(search, action: .search).intent(for: "Search for Billie Eilish") == .search("Billie Eilish"))
    }

    @available(macOS 26.0, *)
    private static func parsed(_ row: Row, action: CommandBarParseResult.Action = .play, scope: String = "") -> CommandBarParseResult {
        CommandBarParseResult(
            action: action, subject: row.subject, shuffleScope: scope, artist: row.artist, genre: row.genre,
            mood: row.mood, era: row.era, version: row.version, activity: row.activity
        )
    }

    private static func kind(of source: MusicIntent.Source) -> Row.Source {
        switch source {
        case .search: .search
        case .charts: .charts
        case .moodsAndGenres: .moods
        }
    }

    nonisolated static let rows: [Row] = [
        Row(command: "play chill music", subject: "chill music", mood: "chill", text: "chill music", description: "chill", source: .moods),
        Row(command: "add jazz to queue", subject: "jazz", genre: "jazz", mood: "chill", text: "jazz songs", description: "jazz", source: .moods),
        Row(command: "play classical music", subject: "classical music", genre: "classical", era: "classic", text: "classical songs", description: "classical", source: .moods),
        Row(command: "play 90s rock", subject: "rock", genre: "rock", era: "1990s", text: "90s rock hits", description: "rock from the 1990s", source: .search),
        Row(command: "play music to relax", subject: "music to relax", mood: "relaxing", text: "relaxing music", description: "relaxing", source: .moods),
        Row(command: "play songs by Beatles", subject: "songs by Beatles", artist: "Beatles", text: "Beatles songs", description: "by Beatles", source: .search),
        Row(command: "play acoustic covers of pop hits", subject: "acoustic covers of pop hits", genre: "pop", version: "cover", text: "pop acoustic covers of cover hits", description: "pop hits (cover)", source: .search),
        Row(command: "play music for running", subject: "music for running", activity: "run", text: "run music", description: "for run", source: .moods),
        Row(command: "play jazz music", subject: "jazz music", genre: "jazz", mood: "jazz", text: "jazz songs", description: "jazz", source: .moods),
        Row(command: "play chill jazz for studying", subject: "chill jazz for studying", genre: "jazz", mood: "chill", activity: "study", text: "jazz chill study songs", description: "chill jazz for study", source: .search),
        Row(command: "play 90s chill music", subject: "90s chill music", mood: "chill", era: "1990s", text: "90s chill hits", description: "chill from the 1990s", source: .search),
        Row(command: "play chill jazz", subject: "chill jazz", genre: "jazz", text: "jazz chill songs", description: "jazz", source: .search),
        Row(command: "play jazz for studying", subject: "jazz", genre: "jazz", activity: "study", text: "jazz study songs", description: "jazz for study", source: .search),
        Row(command: "play music for commuting", subject: "music for commuting", activity: "driving", text: "driving music", description: "for driving", source: .moods),
        Row(command: "play focus music", subject: "focus music", mood: "focus", activity: "focus", text: "focus music", description: "for focus", source: .moods),
        Row(command: "play From Me to You by the Beatles", subject: "From Me to You by the Beatles", artist: "The Beatles", text: "The Beatles from me to you songs", description: "by The Beatles", source: .search),
        Row(command: "play Running Up That Hill", subject: "Running Up That Hill", text: "Running Up That Hill", description: "Running Up That Hill", source: .search),
        Row(command: "play rock songs from the 90's", subject: "rock songs from the 90's", genre: "rock", era: "1990s", text: "90s rock hits", description: "rock from the 1990s", source: .search),
        Row(command: "play music for exercising", subject: "music for exercising", activity: "workout", text: "workout music", description: "for workout", source: .moods),
        Row(command: "play calm music", subject: "music", mood: "relaxing", text: "relaxing music", description: "relaxing", source: .moods),
        Row(command: "play top hits", subject: "top hits", text: "top hits", description: "hits", source: .charts),
        Row(command: "joue du rock des années 90", subject: "rock", genre: "rock", era: "1990s", text: "90s rock hits", description: "rock from the 1990s", source: .search),
        Row(command: "play happy workout music", subject: "happy workout music", mood: "happy", activity: "workout", text: "happy workout songs", description: "happy for workout", source: .search),
        Row(command: "play Born to Run", subject: "Born to Run", activity: "run", text: "Born to Run", description: "Born to Run", source: .search),
        Row(command: "play Bye Bye Bye by NSYNC", subject: "Bye Bye Bye by NSYNC", artist: "NSYNC", text: "NSYNC bye bye bye songs", description: "by NSYNC", source: .search),
        Row(command: "play music for driving", subject: "music for driving", mood: "driving", activity: "driving", text: "driving music", description: "for driving", source: .moods),
        Row(command: "play greatest hits by The The", subject: "greatest hits by The The", artist: "The The", text: "The The greatest hits", description: "hits by The The", source: .search),
        Row(command: "play R&B songs by R. Kelly", subject: "R&B songs by R. Kelly", artist: "R. Kelly", genre: "R&B", text: "R. Kelly R&B songs", description: "R&B by R. Kelly", source: .search),
        Row(command: "play the song Happy", subject: "Happy", mood: "happy", text: "Happy", description: "Happy", source: .search),
        Row(command: "play the song Study Music", subject: "Study Music", activity: "study", text: "Study Music", description: "Study Music", source: .search),
        Row(command: "play hit songs by Adele", subject: "hit songs by Adele", artist: "Adele", text: "Adele greatest hits", description: "hits by Adele", source: .search),
        Row(command: "play workout", subject: "workout", activity: "workout", text: "workout music", description: "for workout", source: .moods),
        Row(command: "play the song 1979", subject: "1979", era: "1970s", text: "1979", description: "1979", source: .search),
        Row(command: "play the song Top of the World", subject: "Top of the World", text: "Top of the World", description: "Top of the World", source: .search),
        Row(command: "play the song Rock in the 80s", subject: "Rock in the 80s", genre: "rock", era: "1980s", text: "Rock in the 80s", description: "Rock in the 80s", source: .search),
        Row(command: "play some jazz", subject: "play some jazz", genre: "jazz", text: "jazz songs", description: "jazz", source: .moods),
        Row(command: "play music for work", subject: "music", activity: "focus", text: "focus music", description: "for focus", source: .moods),
        Row(command: "play Live Forever live version", subject: "Live Forever", version: "live", text: "live forever live version songs", description: "(live)", source: .search),
        Row(command: "play Nine Lives", subject: "Nine Lives", version: "live", text: "Nine Lives", description: "Nine Lives", source: .search),
        Row(command: "play music while studying", subject: "music while studying", activity: "study", text: "study music", description: "for study", source: .moods),
        Row(command: "play live workout music", subject: "live workout music", version: "live", activity: "workout", text: "live workout songs", description: "(live) for workout", source: .search),
        Row(command: "play Dark", subject: "Dark", mood: "dark", text: "Dark", description: "Dark", source: .search),
        Row(command: "play songs from the Beatles", subject: "songs from the Beatles", artist: "The Beatles", text: "The Beatles songs", description: "by The Beatles", source: .search),
        Row(command: "play 00s pop", subject: "pop", genre: "pop", era: "2000s", text: "2000s pop hits", description: "pop from the 2000s", source: .search),
        Row(command: "play best of queen", subject: "best of queen", artist: "Queen", text: "Queen greatest hits", description: "hits by Queen", source: .search),
        Row(command: "play workout music", subject: "workout music", mood: "energetic", text: "energetic music workout", description: "energetic", source: .moods),
        Row(command: "play Go to Sleep by Radiohead", subject: "Go to Sleep", artist: "Radiohead", activity: "sleep", text: "Radiohead go to sleep songs", description: "by Radiohead", source: .search),
        Row(command: "play Halo by Beyoncé from the 90s", subject: "Halo by Beyoncé from the 90s", artist: "Beyoncé", era: "1990s", text: "Beyoncé 90s halo songs", description: "by Beyoncé from the 1990s", source: .search),
        Row(command: "play rolling stones 90s hits", subject: "rolling stones 90s hits", artist: "Rolling Stones", era: "1990s", text: "Rolling Stones 90s greatest hits", description: "hits by Rolling Stones from the 1990s", source: .search),
        Row(command: "play upbeat rock songs from the 80s", subject: "upbeat rock songs from the 80s", genre: "rock", mood: "upbeat", era: "1980s", text: "80s dance rock hits upbeat", description: "upbeat rock from the 1980s", source: .search),
        Row(command: "play bohemian rhapsody", subject: "bohemian rhapsody", text: "bohemian rhapsody", description: "bohemian rhapsody", source: .search),
        Row(command: "play training music", subject: "training music", artist: "Train", text: "training music", description: "training music", source: .search),
        Row(command: "play blue songs", subject: "blue songs", genre: "blues", text: "blue songs", description: "blue songs", source: .search),
        Row(command: "play top jazz", subject: "jazz", genre: "jazz", text: "jazz hits", description: "jazz hits", source: .search),
    ]
}
