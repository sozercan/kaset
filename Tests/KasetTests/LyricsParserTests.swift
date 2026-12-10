import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct LyricsParserTests {
    private static func watchNext(tabs: [String]) -> JSON {
        ["contents": ["singleColumnMusicWatchNextResultsRenderer": ["tabbedRenderer": ["watchNextTabbedResultsRenderer": [
            "tabs": .array(tabs.map { ["tabRenderer": ["endpoint": ["browseEndpoint": ["browseId": .string($0)]]]] }),
        ]]]]]
    }

    private static func lyrics(_ runs: [String], source: String?) -> JSON {
        var shelf: [String: JSON] = ["description": ["runs": .array(runs.map { ["text": .string($0)] })]]
        shelf["footer"] = source.map { ["runs": [["text": .string($0)]]] }
        return ["contents": ["sectionListRenderer": ["contents": [["musicDescriptionShelfRenderer": .object(shelf)]]]]]
    }

    @Test("The lyrics browse ID comes from the MPLYt tab among watch-next tabs")
    func browseId() {
        #expect(LyricsParser.lyricsBrowseId(Self.watchNext(tabs: ["FEmusic_up_next", "MPLYt_abc", "FEmusic_related"])) == "MPLYt_abc")
        #expect(LyricsParser.lyricsBrowseId(Self.watchNext(tabs: ["FEmusic_up_next"])) == nil)
        #expect(LyricsParser.lyricsBrowseId([:]) == nil)
    }

    @Test("Timed lyrics are found anywhere in the response")
    func timedLyrics() throws {
        let data: JSON = ["contents": ["deep": [["timedLyricsModel": ["lyricsData": [
            ["lyricLine": "Nested synced line", "startTimeMs": "1234", "durationMs": "567"],
        ]]]]]]

        let result = try #require(LyricsParser.timedLyrics(data))

        #expect(result.source == "YTMusic")
        #expect(result.lines.map(\.text) == ["Nested synced line"])
        #expect(result.lines.first?.timeInMs == 1234)
        #expect(result.lines.first?.duration == 567)
        #expect(LyricsParser.timedLyrics([:]) == nil)
    }

    @Test("Plain lyrics join runs and keep the source footer; empty text is unavailable")
    func plainLyrics() {
        let result = LyricsParser.parse(Self.lyrics(["Hello, it's me", "\nI was wondering"], source: "Source: Musixmatch"))
        #expect(result.text == "Hello, it's me\nI was wondering")
        #expect(result.source == "Source: Musixmatch")
        #expect(LyricsParser.parse(Self.lyrics([], source: nil)) == .unavailable)
        #expect(LyricsParser.parse([:]) == .unavailable)
    }
}
