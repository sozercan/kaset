import Foundation

@available(macOS 26.0, *)
enum MusicQueryResolver {
    private static let routingMoods = [
        "chill", "relaxing", "calm", "peaceful", "mellow", "energetic", "pump", "hype", "sad", "melancholic",
        "heartbreak", "happy", "feel good", "upbeat", "uplifting", "ambient", "romantic", "love",
    ]
    private static let subjectFiller: Set = ["songs", "music", "tracks", "hits", "hit", "best", "greatest", "top"]
    private static let commandPrefixes = [
        "please play some ", "please play ", "play some ", "play ", "please queue some ", "please queue ",
        "queue some ", "queue ", "add some ", "add ",
    ]
    private static let genericSubjectWords: Set = [
        "a", "add", "an", "and", "by", "find", "for", "from", "in", "mix", "mixes", "music", "of", "play", "playlist",
        "playlists", "please", "queue", "search", "some", "song", "songs", "the", "to", "track", "tracks", "while", "with",
    ]
    private static let genericTermWords: Set = [
        "a", "add", "an", "anything", "for", "me", "music", "play", "please", "queue", "some", "something", "song",
        "songs", "the", "to", "track", "tracks",
    ]

    static func resolve(_ parsed: CommandBarParseResult, command: String) -> MusicIntent.Query {
        let grounded = IntentGrounder.ground(parsed, in: command)
        let wantsHits = DiscoveryText.wantsPopularity(DiscoveryText.excludingExplicitTitle(command, title: parsed.subject))
        return MusicIntent.Query(
            text: self.searchText(grounded, command: command, wantsHits: wantsHits),
            description: self.description(grounded, wantsHits: wantsHits),
            source: self.source(grounded, command: command)
        )
    }

    private static func searchText(_ intent: CommandBarParseResult, command: String, wantsHits: Bool) -> String {
        let modifiers = [intent.artist, intent.genre, intent.mood, intent.era, intent.version, intent.activity]
        if !intent.subject.isEmpty, modifiers.allSatisfy(\.isEmpty) {
            return wantsHits && !DiscoveryText.wantsPopularity(intent.subject) ? "\(intent.subject) hits" : intent.subject
        }
        var (parts, hasHits) = self.leadingParts(intent, wantsHits: wantsHits)
        self.appendQualifiers(intent, command: command, to: &parts)
        if wantsHits, !hasHits {
            self.appendNovel("hits", to: &parts)
            hasHits = true
        }
        if !parts.isEmpty, !hasHits, !parts.contains(where: { DiscoveryText.tokens($0).contains("music") }) {
            parts.append("songs")
        }
        return parts.joined(separator: " ")
    }

    private static func leadingParts(_ intent: CommandBarParseResult, wantsHits: Bool) -> ([String], Bool) {
        var parts: [String] = []
        if !intent.artist.isEmpty {
            parts = [intent.artist]
            self.appendNovel(DiscoveryText.normalizedEra(intent.era), to: &parts)
            self.appendNovel(wantsHits ? "greatest hits" : "", to: &parts)
            self.appendNovel(intent.genre, to: &parts)
            self.appendNovel(intent.mood, to: &parts)
            return (parts, wantsHits)
        }
        if !intent.era.isEmpty {
            parts = [DiscoveryText.normalizedEra(intent.era)]
            self.appendNovel(intent.mood.isEmpty ? "" : DiscoveryText.genre(forMood: intent.mood), to: &parts)
            self.appendNovel(intent.genre, to: &parts)
            self.appendNovel("hits", to: &parts)
            return (parts, true)
        }
        self.appendNovel(intent.genre, to: &parts)
        self.appendNovel(intent.mood, to: &parts)
        if intent.genre.isEmpty, !intent.mood.isEmpty, intent.activity.isEmpty {
            parts.append("music")
        }
        return (parts, false)
    }

    private static func appendQualifiers(_ intent: CommandBarParseResult, command: String, to parts: inout [String]) {
        if !intent.subject.isEmpty {
            let (subject, removedArtist) = self.cleanedSubject(intent)
            if subject.lowercased() != intent.artist.lowercased() {
                self.appendNovel(subject, to: &parts, inflections: false)
            } else if removedArtist {
                parts.append(subject)
            }
        }
        if !intent.activity.isEmpty {
            if self.activityPhrase(parts.joined(separator: " "), represents: intent.activity) {
                self.appendNovel("music", to: &parts)
            } else {
                self.appendNovel(parts.isEmpty ? "\(intent.activity) music" : intent.activity, to: &parts)
            }
        }
        if !intent.version.isEmpty {
            let count = parts.count
            self.appendNovel(intent.version, to: &parts, inflections: false)
            if parts.count == count, IntentGrounder.addsVersionQualifier(intent.version, subject: intent.subject, command: command) {
                parts.append("\(intent.version) version")
            }
        }
    }

    private static func cleanedSubject(_ intent: CommandBarParseResult) -> (String, Bool) {
        var cleaned = intent.subject.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\b([0-9]{2,4})['’]s\b"#, with: "$1s", options: .regularExpression)
        if !intent.activity.isEmpty, !DiscoveryText.activityEvidence(in: cleaned).isEmpty,
           let clause = self.trailingActivityClause(in: cleaned),
           self.activityPhrase(clause.activity, represents: intent.activity)
        {
            cleaned = clause.prefix
        }
        if !intent.mood.isEmpty {
            self.removeSuffix(from: &cleaned, phrases: [intent.mood] + DiscoveryText.moodAliases(intent.mood), connectors: ["for", "to"])
        }
        if !intent.era.isEmpty {
            let phrases = [intent.era, DiscoveryText.normalizedEra(intent.era)] + DiscoveryText.eraAliases(intent.era)
            self.removeSuffix(from: &cleaned, phrases: phrases, connectors: ["from the", "from", "in the", "in", "of the", "of"])
        }
        let withoutArtist = intent.artist.isEmpty ? cleaned : self.removingArtistSuffix(from: cleaned, artist: intent.artist)
        let removedArtist = withoutArtist != cleaned
        cleaned = withoutArtist
        for prefixes in [self.commandPrefixes, ["best of ", "greatest hits by ", "top songs by "]] {
            if let prefix = prefixes.first(where: cleaned.hasPrefix) {
                cleaned.removeFirst(prefix.count)
            }
        }
        let words = cleaned.split(separator: " ").filter { !self.subjectFiller.contains(String($0)) }
        return (words.joined(separator: " "), removedArtist)
    }

    private static func source(_ intent: CommandBarParseResult, command: String) -> MusicIntent.Source {
        let query = DiscoveryText.phrase(DiscoveryText.excludingExplicitTitle(command, title: intent.subject))
        if !intent.artist.isEmpty || !intent.version.isEmpty
            || !DiscoveryText.activityEvidence(in: command).isEmpty && self.hasDistinctSubject(intent)
        {
            return .search
        }
        let hasActivityContext = !DiscoveryText.activityEvidence(in: query).isEmpty || DiscoveryText.standaloneActivity(in: command) != nil
        let dimensions = [
            !intent.genre.isEmpty || DiscoveryText.genreKeywords.contains { DiscoveryText.contains($0, in: query) },
            !intent.mood.isEmpty || self.routingMoods.contains {
                DiscoveryText.contains($0, in: query) && !DiscoveryText.isRepresented($0, by: intent.activity)
            },
            !intent.activity.isEmpty || hasActivityContext && self.queryHasDistinctActivity(intent, query: query),
            !intent.era.isEmpty || DiscoveryText.containsEraReference(query),
        ].count(where: \.self)
        if DiscoveryText.wantsPopularity(query) {
            return dimensions == 0 ? .charts : .search
        }
        let matchesQuery = hasActivityContext || self.routingMoods.contains { DiscoveryText.contains($0, in: query) }
        guard dimensions <= 1,
              matchesQuery || !intent.mood.isEmpty || !intent.activity.isEmpty || !intent.genre.isEmpty
        else { return .search }
        return .moodsAndGenres(terms: self.categoryTerms(intent, command: command))
    }

    private static func queryHasDistinctActivity(_ intent: CommandBarParseResult, query: String) -> Bool {
        let moodIsExplicit = DiscoveryText.contains(intent.mood, in: query)
        return DiscoveryText.activityKeywords.contains { keyword in
            DiscoveryText.contains(keyword, in: query) && !DiscoveryText.isRepresented(keyword, by: intent.mood)
                && (moodIsExplicit || !DiscoveryText.moodAndActivityAreEquivalent(mood: intent.mood, activity: keyword))
        }
    }

    private static func hasDistinctSubject(_ intent: CommandBarParseResult) -> Bool {
        let activityTokens = Set(DiscoveryText.activityEvidence(in: intent.subject).flatMap(DiscoveryText.canonicalTokens))
        let subject = DiscoveryText.canonicalTokens(intent.subject).filter {
            !self.genericSubjectWords.contains($0) && !activityTokens.contains($0)
        }
        let represented = Set([intent.genre, intent.mood, intent.activity, intent.era, intent.version].flatMap(DiscoveryText.canonicalTokens))
        let phrase = subject.joined(separator: " ")
        return !subject.isEmpty
            && (represented.isEmpty || !subject.allSatisfy(represented.contains))
            && !DiscoveryText.genreKeywords.contains { DiscoveryText.canonicalTokens($0) == subject }
            && !DiscoveryText.isKnownMood(phrase) && !DiscoveryText.containsEraReference(phrase)
    }

    private static func description(_ intent: CommandBarParseResult, wantsHits: Bool) -> String {
        let parts = [
            intent.mood, intent.genre, wantsHits ? "hits" : "",
            intent.artist.isEmpty ? "" : "by \(intent.artist)",
            intent.era.isEmpty ? "" : "from the \(intent.era)",
            intent.version.isEmpty ? "" : "(\(intent.version))",
            intent.activity.isEmpty ? "" : "for \(intent.activity)",
        ].filter { !$0.isEmpty }
        return parts.isEmpty ? intent.subject : parts.joined(separator: " ")
    }

    private static func categoryTerms(_ intent: CommandBarParseResult, command: String) -> [String] {
        let semantic: [String] = if !intent.mood.isEmpty {
            [intent.mood.lowercased()] + DiscoveryText.moodAliases(intent.mood.lowercased())
        } else if !intent.genre.isEmpty {
            [intent.genre.lowercased()] + DiscoveryText.genreAliases(intent.genre.lowercased())
        } else if !intent.activity.isEmpty {
            [intent.activity.lowercased()] + (DiscoveryText.categorySynonyms[intent.activity.lowercased()] ?? [])
        } else {
            []
        }
        let commandWords = DiscoveryText.tokens(command)
        let mentioned = semantic.compactMap { term in
            DiscoveryText.occurrences(of: DiscoveryText.tokens(term), in: commandWords).first.map { (term, $0) }
        }.sorted { $0.1 < $1.1 }.map(\.0)
        let subjectWords = intent.subject.lowercased().split(separator: " ").map(String.init).filter { !self.genericTermWords.contains($0) }
        var seen: Set<String> = []
        return (mentioned + semantic + subjectWords).filter { term in
            let phrase = DiscoveryText.phrase(term)
            return !phrase.isEmpty && seen.insert(phrase).inserted
        }
    }

    private static func appendNovel(_ component: String, to parts: inout [String], inflections: Bool = true) {
        var existing = DiscoveryText.tokens(parts.joined(separator: " ")).map { inflections ? DiscoveryText.canonical($0) : $0 }
        let novel = component.split(whereSeparator: \.isWhitespace).filter { word in
            let tokens = DiscoveryText.tokens(String(word)).map { inflections ? DiscoveryText.canonical($0) : $0 }
            guard !tokens.isEmpty, !tokens.allSatisfy(existing.contains) else { return false }
            if inflections {
                existing += tokens
            }
            return true
        }
        if !novel.isEmpty {
            parts.append(novel.joined(separator: " "))
        }
    }

    private static func removeSuffix(from text: inout String, phrases: [String], connectors: [String]) {
        for phrase in phrases {
            if let suffix = connectors.map({ " \($0) \(phrase.lowercased())" }).first(where: text.hasSuffix) {
                text.removeLast(suffix.count)
                return
            }
        }
    }

    private static func trailingActivityClause(in query: String) -> (prefix: String, activity: String)? {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        for index in words.indices.reversed() {
            let marker = DiscoveryText.tokens(words[index])
            guard [["for"], ["to"], ["while"]].contains(marker) else { continue }
            var start = index + 1
            if marker == ["for"], start < words.count, [["a"], ["an"], ["the"]].contains(DiscoveryText.tokens(words[start])) {
                start += 1
            }
            if start < words.count {
                return (words[..<index].joined(separator: " "), words[start...].joined(separator: " "))
            }
        }
        return nil
    }

    private static func activityPhrase(_ phrase: String, represents activity: String) -> Bool {
        let tokens = DiscoveryText.canonicalTokens(phrase)
        guard !tokens.isEmpty else { return false }
        return ([activity] + (DiscoveryText.activityAliases[activity.lowercased()] ?? [])).contains {
            let candidate = DiscoveryText.canonicalTokens($0)
            return candidate == tokens || candidate.joined() == tokens.joined()
        }
    }

    private static func removingArtistSuffix(from query: String, artist: String) -> String {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let artistIdentity = DiscoveryText.identityTokens(artist)
        guard !artistIdentity.isEmpty else { return query }
        let withoutArticle: ([String]) -> [String] = { $0.first == "the" ? Array($0.dropFirst()) : $0 }
        for index in words.indices.reversed() where words[index] == "by" || words[index] == "from" {
            let suffix = DiscoveryText.identityTokens(words[(index + 1)...].joined(separator: " "))
            if suffix == artistIdentity || withoutArticle(suffix) == withoutArticle(artistIdentity) {
                return words[..<index].joined(separator: " ")
            }
        }
        return query
    }
}
