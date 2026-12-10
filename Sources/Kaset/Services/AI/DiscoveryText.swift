import Foundation
import NaturalLanguage

enum DiscoveryText {
    static let stopWords: Set<String> = ["a", "an", "and", "by", "for", "music", "of", "songs", "the", "to"]

    static let genreKeywords: Set<String> = [
        "a cappella", "acoustic", "alternative", "ballads", "blues", "classical", "country",
        "dance", "edm", "electronic", "folk", "funk", "guitar", "hip hop", "hiphop", "house",
        "indie", "instrumental", "j pop", "jazz", "jpop", "k pop", "kpop", "latin", "lo fi",
        "lofi", "metal", "orchestral", "piano", "pop", "r b", "rap", "reggae", "rnb", "rock",
        "soul", "synthwave", "techno", "vocal",
    ]

    static let activityKeywords = [
        "bedtime", "coding", "commute", "cooking", "driving", "exercise", "exercising", "focus", "party",
        "running", "sleep", "sleeping", "study", "studying", "workout", "working out", "yoga",
    ]

    static let activityAliases: [String: [String]] = [
        "study": ["studying"], "workout": ["working out", "exercise", "exercising"],
        "sleep": ["sleeping", "bedtime"], "focus": ["working", "coding", "concentration"],
        "drive": ["commute", "commuting"], "driving": ["commute", "commuting"],
        "run": ["running", "workout"], "running": ["running", "workout"],
        "cook": ["cooking"], "cooking": ["cooking"],
    ]

    static let categorySynonyms: [String: [String]] = [
        "run": ["running", "workout"], "running": ["running", "workout"],
        "study": ["study", "focus"], "studying": ["study", "focus"],
        "drive": ["driving", "commute"], "driving": ["driving", "commute"],
        "sleep": ["sleep", "bedtime"], "sleeping": ["sleep", "bedtime"],
    ]

    static let versionAliases: [String: [String]] = [
        "acoustic cover": ["acoustic covers"], "cover": ["covers"], "remix": ["remixes"], "remastered": ["remaster"],
    ]

    static let contentNouns: Set<String> = [
        "mix", "mixes", "music", "playlist", "playlists", "song", "songs", "track", "tracks",
    ]

    private static let moodGroups = [
        ["chill", "relax", "relaxed", "relaxing", "calm", "peaceful", "ambient", "lo fi", "lofi", "mellow", "cozy", "dreamy"],
        ["energetic", "energy", "upbeat", "happy", "feel good", "pump", "hype", "uplifting", "party", "workout"],
        ["sad", "melancholic", "melancholy", "heartbreak", "emotional", "moody"],
        ["focus", "study", "concentrate", "concentration", "work", "productivity"],
        ["romantic", "romance", "love", "date"],
        ["sleep", "sleeping", "bedtime", "night"],
        ["aggressive", "angry", "intense"],
        ["groovy", "funky"],
    ]

    private static let genreGroups = [
        ["hip hop", "hiphop", "rap"], ["electronic", "edm"], ["r b", "r and b", "rnb"],
        ["j pop", "jpop"], ["k pop", "kpop"], ["lo fi", "lofi"],
    ]

    private static let eraAliases: [(decade: String, aliases: [String])] = [
        ("1960", ["60s", "sixties"]), ("1970", ["70s", "seventies"]), ("1980", ["80s", "eighties"]),
        ("1990", ["90s", "nineties"]), ("2000", ["2000s", "00s", "aughts", "noughties", "y2k"]),
        ("2010", ["2010s", "10s"]), ("2020", ["2020s", "20s"]),
    ]

    private static let moodGenres: [String: String] = [
        "energetic": "dance", "upbeat": "dance", "happy": "dance", "chill": "chill", "relaxing": "chill",
        "peaceful": "chill", "mellow": "chill", "sad": "ballads", "melancholic": "ballads", "romantic": "love",
        "aggressive": "rock", "intense": "rock", "groovy": "funk", "funky": "funk", "dark": "alternative",
    ]

    private static let canonicalOverrides: [String: String] = [
        "energetic": "energy", "melancholic": "melancholy", "romantic": "romance", "sleeping": "sleep",
        "remastered": "remaster", "coding": "code", "driving": "drive", "exercising": "exercise",
    ]

    private static let activityVocabulary = [
        "work out", "working out", "bedtime", "code", "coding", "commute", "commuting", "cook", "cooking",
        "drive", "driving", "exercise", "exercising", "focus", "focusing", "party", "relax", "relaxing",
        "run", "running", "sleep", "sleeping", "study", "studying", "work", "working", "workout", "workouts", "yoga",
    ]

    private static let popularityPhrases = [
        "best", "chart", "charts", "hits", "popular", "top", "trending",
        "greatest hits", "greatest songs", "greatest tracks", "hit songs", "hit tracks",
    ]

    private static let eraWords = [
        "aughts", "classic", "eighties", "nineties", "noughties", "oldies", "seventies", "sixties", "y2k",
    ]

    static func tokens(_ value: String) -> [String] {
        value
            .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: #"\b([0-9]{2,4})['’]s\b"#, with: "$1s", options: .regularExpression)
            .replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    static func phrase(_ value: String) -> String {
        self.tokens(value).joined(separator: " ")
    }

    static func canonicalTokens(_ value: String) -> [String] {
        self.tokens(value).map(self.canonical)
    }

    static func canonical(_ token: String) -> String {
        if let override = self.canonicalOverrides[token] {
            return override
        }
        if token.count > 4, token.hasSuffix("ies") {
            return String(token.dropLast(3)) + "y"
        }
        if token.count > 5, token.hasSuffix("ing") {
            var stem = String(token.dropLast(3))
            if stem.count >= 3, let last = stem.last, stem.dropLast().last == last, !"aeiou".contains(last) {
                stem.removeLast()
            }
            return stem
        }
        if token.count > 4, ["ches", "shes", "sses", "xes", "zes"].contains(where: token.hasSuffix) {
            return String(token.dropLast(2))
        }
        if token.count > 4, token.hasSuffix("s"), !["ss", "us", "is"].contains(where: token.hasSuffix) {
            return String(token.dropLast())
        }
        return token
    }

    static func identityTokens(_ value: String) -> [String] {
        value
            .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: "!", with: "i")
            .replacingOccurrences(of: "$", with: "s")
            .replacingOccurrences(of: "@", with: "a")
            .split(whereSeparator: \.isWhitespace)
            .map { $0.replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: "", options: .regularExpression) }
            .filter { !$0.isEmpty }
    }

    static func occurrences(of phrase: [String], in words: [String]) -> [Int] {
        guard !phrase.isEmpty, phrase.count <= words.count else { return [] }
        return (0 ... words.count - phrase.count).filter { Array(words[$0 ..< $0 + phrase.count]) == phrase }
    }

    static func contains(_ phrase: String, in text: String) -> Bool {
        !self.occurrences(of: self.canonicalTokens(phrase), in: self.canonicalTokens(text)).isEmpty
    }

    static func moodAliases(_ mood: String) -> [String] {
        self.aliases(of: mood, in: self.moodGroups)
    }

    static func genreAliases(_ genre: String) -> [String] {
        self.aliases(of: genre, in: self.genreGroups)
    }

    static func eraAliases(_ era: String) -> [String] {
        let lowered = era.lowercased()
        if lowered == "classic" {
            return ["oldies", "old school"]
        }
        return self.eraAliases.first { lowered.contains($0.decade) }?.aliases ?? []
    }

    static func isKnownMood(_ mood: String) -> Bool {
        self.moodGroups.contains { $0.contains(self.phrase(mood)) }
    }

    static func genre(forMood mood: String) -> String {
        self.moodGenres[mood.lowercased()] ?? mood
    }

    static func normalizedEra(_ era: String) -> String {
        let lowered = era.lowercased()
        guard let decade = stride(from: 1960, through: 2020, by: 10).first(where: { lowered.contains(String($0)) }) else {
            return era
        }
        return decade >= 2000 ? "\(decade)s" : "\(decade % 100)s"
    }

    static func moodAndActivityAreEquivalent(mood: String, activity: String) -> Bool {
        let moods = Set(([mood] + self.moodAliases(mood)).map(self.phrase))
        return ([activity] + (self.activityAliases[activity.lowercased()] ?? [])).contains { moods.contains(self.phrase($0)) }
    }

    static func wantsPopularity(_ query: String) -> Bool {
        let words = self.tokens(query)
        return self.popularityPhrases.contains { !self.occurrences(of: self.tokens($0), in: words).isEmpty }
    }

    static func containsEraReference(_ query: String) -> Bool {
        let words = self.tokens(query)
        return self.eraWords.contains(where: words.contains)
            || self.phrase(query).range(of: #"\b(?:19|20)?\d0s\b"#, options: .regularExpression) != nil
            || !self.contextualYears(in: words).isEmpty
    }

    static func year(in query: String, representsEra era: String) -> Bool {
        guard let decade = self.tokens(era).first.flatMap({ Int($0.filter(\.isNumber)) }) else { return false }
        return self.contextualYears(in: self.tokens(query)).contains { $0 >= decade && $0 < decade + 10 }
    }

    static func isRepresented(_ value: String, by field: String) -> Bool {
        guard !field.isEmpty else { return false }
        let fieldWords = self.canonicalTokens(field)
        return self.canonicalTokens(value).allSatisfy(fieldWords.contains)
    }

    static func requiresLexicalGrounding(_ query: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(query)
        return recognizer.dominantLanguage.map { $0 == .english } ?? true
    }

    static func activityEvidence(in query: String) -> [String] {
        let words = self.tokens(query)
        let marked = words.indices.compactMap { self.markedActivity(at: $0, in: words) }
        let nouns = words.indices.filter { self.contentNouns.contains(words[$0]) }.compactMap { self.activityBefore($0, in: words) }
        var seen: Set<String> = []
        return (marked + nouns).filter { seen.insert($0).inserted }
    }

    static func standaloneActivity(in query: String) -> String? {
        let fillers: Set = ["add", "best", "find", "me", "play", "please", "popular", "queue", "search", "some", "top", "trending"]
        let subject = self.tokens(query).filter { !fillers.contains($0) }
        return self.activityKeywords.first { self.tokens($0) == subject }
    }

    static func excludingExplicitTitle(_ query: String, title: String) -> String {
        let words = self.tokens(query)
        let titleWords = self.tokens(title)
        guard !titleWords.isEmpty else { return query }
        for nounIndex in words.indices where ["song", "track"].contains(words[nounIndex]) {
            var start = nounIndex + 1
            if start < words.count, ["called", "named", "titled"].contains(words[start]) {
                start += 1
            }
            let end = start + titleWords.count
            if end <= words.count, Array(words[start ..< end]) == titleWords {
                return (words[..<start] + words[end...]).joined(separator: " ")
            }
        }
        return query
    }

    private static func aliases(of value: String, in groups: [[String]]) -> [String] {
        let normalized = self.phrase(value)
        return groups.first { $0.contains(normalized) }?.filter { $0 != normalized } ?? []
    }

    private static func markedActivity(at index: Int, in words: [String]) -> String? {
        switch words[index] {
        case "for":
            let start = index + 1 < words.count && ["a", "an", "the"].contains(words[index + 1]) ? index + 2 : index + 1
            return self.activity(at: start, in: words)
        case "while":
            return self.activity(at: index + 1, in: words)
        case "to" where words[..<index].contains(where: self.contentNouns.contains):
            return self.activity(at: index + 1, in: words)
        default:
            return nil
        }
    }

    private static func activityBefore(_ nounIndex: Int, in words: [String]) -> String? {
        self.activityVocabulary.first { phrase in
            let phraseWords = self.tokens(phrase)
            let start = nounIndex - phraseWords.count
            return start >= 0 && Array(words[start ..< nounIndex]) == phraseWords
                && (start == 0 || words[start - 1] != "to" && !self.contentNouns.contains(words[start - 1]))
        }
    }

    private static func activity(at start: Int, in words: [String]) -> String? {
        self.activityVocabulary.first { phrase in
            let phraseWords = self.tokens(phrase)
            return start < words.count && start + phraseWords.count <= words.count
                && Array(words[start ..< start + phraseWords.count]) == phraseWords
        }
    }

    private static func contextualYears(in words: [String]) -> [Int] {
        words.indices.dropFirst().compactMap { index in
            guard let year = Int(words[index]), (1900 ... 2099).contains(year),
                  ["during", "from", "in", "of"].contains(words[index - 1])
            else { return nil }
            return year
        }
    }
}
