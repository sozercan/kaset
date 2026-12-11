import CryptoKit
import Foundation

enum ParsingHelpers {
    static func stableId(title: String, components: String...) -> String {
        let combined = ([title] + components).joined(separator: "|")
        return SHA256.hash(data: Data(combined.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    static func isChartSection(_ title: String) -> Bool {
        let lowercased = title.lowercased()
        return ["chart", "top 100", "top 50", "trending", "daily top", "weekly top"].contains { lowercased.contains($0) }
    }

    static func normalizeURL(_ urlString: String) -> String {
        urlString.hasPrefix("//") ? "https:" + urlString : urlString
    }

    static func parseDuration(_ text: String) -> TimeInterval? {
        let parts = text.split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let seconds = parts.reduce(Int?(0)) { total, part in
            total.flatMap { total in Int(part).map { total * 60 + $0 } }
        }
        return seconds.map(TimeInterval.init)
    }

    static func accessibilityDuration(_ label: String) -> TimeInterval? {
        let minutes = Self.leadingNumber(in: label, unitPattern: "minutes?") ?? 0
        let seconds = Self.leadingNumber(in: label, unitPattern: "seconds?") ?? 0
        return minutes > 0 || seconds > 0 ? TimeInterval(minutes * 60 + seconds) : nil
    }

    static func extractSongCount(from text: String) -> Int? {
        let words = text.split(whereSeparator: \.isWhitespace)
        for index in words.indices.dropFirst() {
            let unit = words[index].trimmingCharacters(in: .punctuationCharacters).lowercased()
            let count = words[index - 1]
            guard ["song", "songs", "track", "tracks"].contains(unit),
                  count.allSatisfy({ $0.isNumber || $0 == "," }),
                  let value = Int(count.filter(\.isNumber))
            else { continue }
            return value
        }
        return nil
    }

    static func isYear(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 4, trimmed.allSatisfy(\.isNumber), let year = Int(trimmed) else { return false }
        return (1900 ... 2100).contains(year)
    }

    static func isArtistSeparator(_ text: String) -> Bool {
        ["•", "·", "&", ","].contains(text.trimmingCharacters(in: .whitespaces))
    }

    static func isMetadataText(_ text: String) -> Bool {
        let lowercased = text.lowercased()
        return Self.contentTypeLabels.contains(lowercased.trimmingCharacters(in: .whitespacesAndNewlines))
            || Self.isEnglishEngagementCount(lowercased)
            || (text.contains(":") && Self.parseDuration(text) != nil)
            || Self.isNaturalLanguageDuration(lowercased)
            || ((lowercased.contains("song") || lowercased.contains("track")) && Self.extractSongCount(from: text) != nil)
            || Self.isYear(text)
    }

    static func isNaturalLanguageDuration(_ text: String) -> Bool {
        let lowercased = text.lowercased()
        let units = ["second", "minute", "hour"]
        guard units.contains(where: lowercased.contains) else { return false }
        let unitCharacters = Set(units.joined() + "s")
        return lowercased.allSatisfy { $0.isNumber || $0.isWhitespace || $0 == "," || unitCharacters.contains($0) }
    }

    static func hasLocalizedCountUnit(_ text: String) -> Bool {
        guard let unit = trailingCountUnit(text, extraSeparators: []) else { return false }
        return Self.countUnits.contains(unit) || ["выпуск", "odcin", "епізод"].contains { unit.hasPrefix($0) }
    }

    static func normalizedLegacyPlaylistAuthorName(_ text: String) -> String? {
        var segments: [(delimiter: String, text: String)] = []
        var delimiter = ""
        for part in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "•" || $0 == "·" }) {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                segments.append((delimiter, trimmed))
            }
            let end = part.endIndex
            delimiter = end < text.endIndex ? " \(text[end]) " : delimiter
        }
        guard let start = segments.firstIndex(where: { Self.isAuthorCandidate($0.text) }),
              let end = segments.lastIndex(where: { Self.isAuthorCandidate($0.text) })
        else { return nil }
        let joined = segments[start ... end].enumerated().map { offset, segment in
            offset == 0 ? segment.text : segment.delimiter + segment.text
        }.joined()
        return joined.isEmpty ? nil : joined
    }

    private static func isAuthorCandidate(_ text: String) -> Bool {
        !text.isEmpty
            && !self.isMetadataText(text)
            && self.extractSongCount(from: text) == nil
            && self.parseDuration(text) == nil
            && !self.hasLocalizedCountUnit(text)
            && !self.isLocalizedTrackCount(text)
            && !self.nonCreatorLabels.contains(text.lowercased())
    }

    private static func isLocalizedTrackCount(_ text: String) -> Bool {
        guard let unit = trailingCountUnit(text, extraSeparators: ["+"]) else { return false }
        return Self.trackCountUnits.contains(unit)
    }

    private static func trailingCountUnit(_ text: String, extraSeparators: Set<Character>) -> String? {
        let normalized = text.replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard normalized.contains(where: \.isNumber) else { return nil }
        return normalized.split {
            $0.isWhitespace || $0.isNumber || $0 == "." || $0 == "," || extraSeparators.contains($0)
        }.last.map(String.init)
    }

    private static func isEnglishEngagementCount(_ lowercased: String) -> Bool {
        let words = lowercased.split(whereSeparator: \.isWhitespace)
        guard words.count == 2, Self.engagementUnits.contains(String(words[1])) else { return false }
        return words[0] == "no" || words[0].allSatisfy { "0123456789.,+kmbt".contains($0) }
    }

    private static func leadingNumber(in text: String, unitPattern: String) -> Int? {
        guard let range = text.range(of: #"\d+\s*"# + unitPattern, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        return Int(text[range].prefix(while: \.isNumber))
    }

    private static let engagementUnits: Set = [
        "episode", "episodes", "play", "plays", "subscriber", "subscribers", "view", "views",
    ]

    private static let nonCreatorLabels: Set = [
        "playlist", "album", "single", "ep", "song", "uploads", "radio", "mix",
        "プレイリスト", "再生リスト", "播放列表", "播放清單", "歌单", "歌單", "재생목록",
    ]

    static let contentTypeLabels: Set<String> = [
        "album", "single", "ep", "ألبوم", "أغنية منفردة", "álbum", "sencillo", "singel", "singolo", "싱글",
        "singiel", "сингл", "tekli", "앨범", "альбом", "albüm",
        "artist", "فنان", "interpret", "artista", "artiste", "artis", "아티스트", "artiest", "artysta",
        "исполнитель", "sanatçı", "виконавець",
        "audiobook", "كتاب صوتي", "hörbuch", "audiolibro", "livre audio", "buku audio", "오디오북",
        "luisterboek", "аудиокнига", "ljudbok", "sesli kitap", "аудіокнига",
        "episode", "podcast episode", "حلقة", "folge", "episodio", "épisode", "에피소드", "aflevering",
        "odcinek", "episódio", "выпуск", "avsnitt", "bölüm", "епізод",
        "playlist", "قائمة تشغيل", "lista de reproducción", "daftar putar", "재생목록", "afspeellijst",
        "playlista", "lista de reprodução", "плейлист", "spellista", "çalma listesi",
        "podcast", "بودكاست", "팟캐스트", "подкаст", "podd",
        "profile", "الملف الشخصي", "profil", "perfil", "profilo", "프로필", "profiel", "профиль", "профіль",
        "song", "أغنية", "titel", "canción", "morceau", "lagu", "brano", "노래", "nummer", "utwór",
        "música", "трек", "låt", "şarkı", "пісня",
        "video", "فيديو", "vídeo", "vidéo", "동영상", "wideo", "видео", "відео",
    ]

    private static let countUnits: Set = [
        "subscriber", "subscribers", "view", "views", "play", "plays", "episode", "episodes", "song", "songs",
        "track", "tracks", "حلقة", "الحلقات", "أغنية", "أغاني", "أغانٍ", "مقطوعات", "folge", "folgen",
        "titel", "titeln", "episodio", "episodios", "canción", "canciones", "pista", "pistas", "épisode",
        "épisodes", "morceau", "morceaux", "titre", "titres", "lagu", "trek", "episodi", "brano", "brani",
        "에피소드", "노래", "곡", "트랙", "aflevering", "afleveringen", "nummer", "nummers", "odcinek",
        "odcinki", "utwór", "utwory", "utworów", "utworami", "episódio", "episódios", "música", "músicas",
        "faixa", "faixas", "выпуск", "выпуски", "трек", "треки", "треков", "avsnitt", "låt", "låtar",
        "spår", "bölüm", "bölümler", "şarkı", "şarkılar", "parça", "епізод", "епізоди", "пісня",
        "пісні", "пісень", "треків",
    ]

    private static let trackCountUnits: Set = [
        "song", "songs", "track", "tracks", "video", "videos", "episode", "episodes",
        "şarkı", "canción", "canciones", "chanson", "chansons", "titre", "titres",
        "titel", "lied", "lieder", "brano", "brani", "canzone", "canzoni",
        "música", "músicas", "faixa", "faixas", "nummer", "nummers",
        "utwór", "utwory", "utworów", "piosenka", "piosenki", "piosenek",
        "låt", "låtar", "трек", "трека", "треков", "песня", "песни", "песен",
        "пісня", "пісні", "пісень", "lagu", "أغنية", "أغاني", "مقطع", "مقاطع",
        "曲", "首歌曲", "곡", "首",
    ]
}
