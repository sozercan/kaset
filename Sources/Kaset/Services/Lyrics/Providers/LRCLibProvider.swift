import Foundation

struct LRCLibModel: Decodable {
    let duration: TimeInterval?
    let instrumental: Bool
    let plainLyrics: String?
    let syncedLyrics: String?

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration)
        self.instrumental = try container.decodeIfPresent(Bool.self, forKey: .instrumental) ?? false
        self.plainLyrics = try container.decodeIfPresent(String.self, forKey: .plainLyrics)
        self.syncedLyrics = try container.decodeIfPresent(String.self, forKey: .syncedLyrics)
    }

    private enum CodingKeys: String, CodingKey {
        case duration, instrumental, plainLyrics, syncedLyrics
    }
}

final class LRCLibProvider: LyricsProvider {
    let name = "LRCLib"

    func search(info: LyricsSearchInfo) async -> LyricResult {
        guard var url = URL(string: "https://lrclib.net/api/search") else { return .unavailable }
        url.append(queryItems: [URLQueryItem(name: "track_name", value: info.title), URLQueryItem(name: "artist_name", value: info.artist)])
        var request = URLRequest(url: url)
        request.setValue("Kaset/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let results = try? JSONDecoder().decode([LRCLibModel].self, from: data)
        else { return .unavailable }
        let candidates = results.filter { ($0.syncedLyrics != nil || $0.plainLyrics != nil) && !$0.instrumental }
        let best = info.duration.flatMap { target in
            candidates.min { abs(($0.duration ?? 0) - target) < abs(($1.duration ?? 0) - target) }
        } ?? candidates.first
        if let synced = best?.syncedLyrics.flatMap(LRCParser.parse) {
            return .synced(SyncedLyrics(lines: synced.lines, source: self.name))
        }
        if let plain = best?.plainLyrics, !plain.isEmpty {
            return .plain(Lyrics(text: plain, source: "Source: \(self.name)"))
        }
        return .unavailable
    }
}
