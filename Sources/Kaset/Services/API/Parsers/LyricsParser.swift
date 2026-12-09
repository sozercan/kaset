import Foundation

enum LyricsParser {
    static func lyricsBrowseId(_ json: JSON) -> String? {
        json.watchNextTabs.lazy
            .compactMap { $0["tabRenderer", "endpoint", "browseEndpoint", "browseId"].string }
            .first { $0.hasPrefix("MPLYt") }
    }

    static func timedLyrics(_ json: JSON) -> SyncedLyrics? {
        let lines = (json.first("timedLyricsModel") ?? .null)["lyricsData"].array.compactMap { line -> SyncedLyricLine? in
            guard let text = line["lyricLine"].string, let start = line["startTimeMs"].string.flatMap(Int.init) else { return nil }
            return SyncedLyricLine(timeInMs: start, duration: line["durationMs"].string.flatMap(Int.init) ?? 0, text: text, words: nil)
        }
        return lines.isEmpty ? nil : SyncedLyrics(lines: lines, source: "YTMusic")
    }

    static func parse(_ json: JSON) -> Lyrics {
        guard let shelf = json["contents", "sectionListRenderer", "contents"].array.first(where: { $0["musicDescriptionShelfRenderer"].exists })?["musicDescriptionShelfRenderer"],
              let text = shelf["description"].nonEmptyText
        else { return .unavailable }
        return Lyrics(text: text, source: shelf["footer"].text)
    }
}
