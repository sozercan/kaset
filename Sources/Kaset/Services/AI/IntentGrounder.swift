import Foundation

@available(macOS 26.0, *)
enum IntentGrounder {
    private static let liveContextWords: Set = [
        "acoustic", "album", "at", "concert", "cover", "covers", "from", "instrumental", "music",
        "performance", "recorded", "recording", "remix", "session", "show", "unplugged", "version",
    ]

    static func ground(_ parsed: CommandBarParseResult, in command: String) -> CommandBarParseResult {
        let command = command.isEmpty ? parsed.subject : command
        guard !command.isEmpty else { return parsed }
        let lexical = DiscoveryText.requiresLexicalGrounding(command)
        let roleQuery = DiscoveryText.excludingExplicitTitle(command, title: parsed.subject)
        var result = parsed
        if lexical {
            result.artist = self.isGrounded(parsed.artist, in: roleQuery) ? parsed.artist : ""
            result.genre = self.isGrounded(parsed.genre, in: roleQuery, aliases: DiscoveryText.genreAliases(parsed.genre))
                ? parsed.genre : ""
            result.mood = self.isGrounded(parsed.mood, in: roleQuery, aliases: DiscoveryText.moodAliases(parsed.mood), inflections: true)
                ? parsed.mood : ""
            result.era = self.isGroundedEra(parsed.era, in: roleQuery) ? parsed.era : ""
            result.activity = self.isGroundedActivity(parsed.activity, in: roleQuery) ? parsed.activity : ""
        }
        if !DiscoveryText.isKnownMood(result.mood) {
            result.mood = ""
        }
        self.collapseGenreAndMood(&result)
        self.collapseMoodAndActivity(&result, parsed: parsed, roleQuery: roleQuery, lexical: lexical)
        if lexical {
            result.version = self.groundedVersion(of: result, subject: parsed.subject, command: command, roleQuery: roleQuery)
        }
        return result
    }

    static func addsVersionQualifier(_ version: String, subject: String, command: String) -> Bool {
        ([version] + (DiscoveryText.versionAliases[DiscoveryText.phrase(version)] ?? [])).contains { candidate in
            let words = DiscoveryText.tokens(candidate)
            return !words.isEmpty && DiscoveryText.occurrences(of: words, in: DiscoveryText.tokens(command)).count
                > DiscoveryText.occurrences(of: words, in: DiscoveryText.tokens(subject)).count
        }
    }

    static func isGrounded(_ value: String, in query: String, aliases: [String] = [], inflections: Bool = false) -> Bool {
        guard !value.isEmpty else { return false }
        let queryWords = DiscoveryText.tokens(query).map { inflections ? DiscoveryText.canonical($0) : $0 }
        let queryIdentity = DiscoveryText.identityTokens(query)
        return ([value] + aliases).contains { candidate in
            let words = DiscoveryText.tokens(candidate)
                .filter { !DiscoveryText.stopWords.contains($0) }
                .map { inflections ? DiscoveryText.canonical($0) : $0 }
            guard !words.isEmpty else {
                return !DiscoveryText.occurrences(of: DiscoveryText.identityTokens(candidate), in: queryIdentity).isEmpty
            }
            if words.allSatisfy(queryWords.contains) || queryWords.contains(words.joined()) {
                return true
            }
            let identity = DiscoveryText.identityTokens(candidate).filter { !DiscoveryText.stopWords.contains($0) }
            return !identity.isEmpty && identity.allSatisfy(queryIdentity.contains)
        }
    }

    private static func collapseGenreAndMood(_ result: inout CommandBarParseResult) {
        guard !result.genre.isEmpty, !result.mood.isEmpty,
              DiscoveryText.canonicalTokens(result.genre) == DiscoveryText.canonicalTokens(result.mood)
        else { return }
        if DiscoveryText.genreKeywords.contains(DiscoveryText.canonicalTokens(result.genre).joined(separator: " ")) {
            result.mood = ""
        } else {
            result.genre = ""
        }
    }

    private static func collapseMoodAndActivity(
        _ result: inout CommandBarParseResult,
        parsed: CommandBarParseResult,
        roleQuery: String,
        lexical: Bool
    ) {
        guard !result.mood.isEmpty, !result.activity.isEmpty,
              DiscoveryText.moodAndActivityAreEquivalent(mood: result.mood, activity: result.activity)
        else { return }
        let moodEvidence = self.evidence(parsed.mood, aliases: DiscoveryText.moodAliases(parsed.mood), in: roleQuery)
        let activityEvidence = self.evidence(
            parsed.activity,
            aliases: DiscoveryText.activityAliases[parsed.activity.lowercased()] ?? [],
            in: roleQuery
        )
        let shared = moodEvidence.intersection(activityEvidence)
        let onlyShared = !shared.isEmpty && moodEvidence.isSubset(of: shared) && activityEvidence.isSubset(of: shared)
        let moodIsExplicit = !lexical || !moodEvidence.isEmpty
        let activityIsExplicit = !lexical || (!DiscoveryText.activityEvidence(in: roleQuery).isEmpty && !activityEvidence.isEmpty)
        let exact = DiscoveryText.canonicalTokens(result.mood) == DiscoveryText.canonicalTokens(result.activity)
        guard exact || onlyShared || !moodIsExplicit || !activityIsExplicit else { return }
        let activity = DiscoveryText.canonicalTokens(result.activity)
        if DiscoveryText.activityKeywords.contains(where: { DiscoveryText.canonicalTokens($0) == activity }) {
            result.mood = ""
        } else {
            result.activity = ""
        }
    }

    private static func evidence(_ value: String, aliases: [String], in query: String) -> Set<String> {
        Set(([value] + aliases).filter { self.isGrounded($0, in: query, inflections: true) }.map {
            DiscoveryText.canonicalTokens($0).joined()
        })
    }

    private static func isGroundedEra(_ era: String, in query: String) -> Bool {
        self.isGrounded(era, in: query, aliases: DiscoveryText.eraAliases(era))
            || DiscoveryText.year(in: query, representsEra: era)
    }

    private static func isGroundedActivity(_ activity: String, in query: String) -> Bool {
        guard !activity.isEmpty else { return false }
        var evidence = DiscoveryText.activityEvidence(in: query)
        if evidence.isEmpty, let standalone = DiscoveryText.standaloneActivity(in: query) {
            evidence = [standalone]
        }
        let aliases = DiscoveryText.activityAliases[activity.lowercased()] ?? []
        return evidence.contains { self.isGrounded(activity, in: $0, aliases: aliases, inflections: true) }
    }

    private static func groundedVersion(
        of result: CommandBarParseResult,
        subject: String,
        command: String,
        roleQuery: String
    ) -> String {
        let version = result.version
        guard !version.isEmpty, !self.addsVersionQualifier(version, subject: subject, command: command) else {
            return version
        }
        if DiscoveryText.tokens(version) == ["live"] {
            return self.hasLiveContext(subject, qualifiers: [result.genre, result.mood, result.activity]) ? version : ""
        }
        let aliases = DiscoveryText.versionAliases[DiscoveryText.phrase(version)] ?? []
        return self.isGrounded(version, in: roleQuery, aliases: aliases, inflections: true) ? version : ""
    }

    private static func hasLiveContext(_ subject: String, qualifiers: [String]) -> Bool {
        let words = DiscoveryText.tokens(subject)
        let phrases = (qualifiers + DiscoveryText.genreKeywords).map(DiscoveryText.tokens).filter { !$0.isEmpty }
        return words.indices.contains { index in
            guard words[index] == "live" else { return false }
            let leading = Array(words[..<index])
            let trailing = Array(words[(index + 1)...])
            return leading.last.map(self.liveContextWords.contains) == true
                || trailing.first.map(self.liveContextWords.contains) == true
                || phrases.contains { trailing.starts(with: $0) || leading.suffix($0.count).elementsEqual($0) }
        }
    }
}
