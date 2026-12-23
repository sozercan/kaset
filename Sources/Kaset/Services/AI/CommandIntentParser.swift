import Foundation

enum CommandIntentParser {
    private static let controls: [String: MusicIntent.Control] = Dictionary(uniqueKeysWithValues: [
        (MusicIntent.Control.pause, ["pause", "pause music", "pause the music", "stop", "stop music", "stop the music"]),
        (.resume, ["play", "resume", "resume music", "resume playback", "continue", "continue playback"]),
        (.skip, ["skip", "skip song", "skip this", "skip this song", "skip track", "next", "next song", "next track"]),
        (.previous, ["previous", "previous song", "previous track", "back", "go back"]),
        (.like, ["like", "like this", "like this song", "i like this", "thumbs up"]),
        (.dislike, ["dislike", "dislike this", "dislike this song", "thumbs down"]),
        (.clearQueue, ["clear queue", "clear my queue", "empty queue", "empty my queue"]),
        (.shuffleQueue, ["shuffle queue", "shuffle my queue", "shuffle the queue"]),
    ].flatMap { control, phrases in phrases.map { ($0, control) } })

    private static let likedSongsWords: Set<String> = ["likes", "liked", "library", "favorites", "favourites"]
    private static let queueInspectionPrefixes = ["describe", "how many", "list", "show", "tell me", "what", "what is", "what s", "whats"]
    private static let upcomingPrefixes = ["show me what", "tell me what", "what", "what is", "what s", "whats"]
    private static let upcomingSuffixes = ["coming up", "playing next", "up next"]
    private static let searchPrefixes = [
        "please search for ", "please search ", "search for ", "search ", "browse for ", "browse ", "find ",
        "look up ", "lookup ", "show me ",
    ]
    private static let playPrefixes = ["play ", "listen to ", "put on ", "start "]
    private static let similarArtistMarkers = ["something like ", "anything like ", "similar to ", "artists like ", "songs like ", "music like "]
    private static let moodRequestMarkers = ["something", "some", "anything", "music that", "songs that"]
    private static let moodsAndGenres = [
        "chill", "relaxing", "calm", "peaceful", "mellow", "cozy", "upbeat", "energetic", "hype", "pump", "intense",
        "happy", "sad", "melancholy", "romantic", "love", "emotional", "focus", "concentration", "sleep", "ambient",
        "dreamy", "party", "dance", "groovy", "funky", "jazz", "rock", "pop", "hip hop", "hip-hop", "rap", "classical",
        "electronic", "edm", "house", "techno", "country", "folk", "indie", "alternative", "metal", "r&b", "rnb",
        "soul", "blues", "reggae", "latin", "k-pop", "kpop", "j-pop", "jpop", "instrumental", "acoustic", "lo-fi",
        "lofi", "orchestral", "piano", "guitar", "vocal", "a cappella",
    ]
    private static let activityPhrases: [(String, String)] = [
        ("for studying", "study music"), ("for working out", "workout music"), ("for running", "running music"),
        ("for sleeping", "sleep music"), ("for meditation", "meditation music"), ("for cooking", "cooking music"),
        ("for driving", "driving music"), ("for reading", "reading music"), ("for work", "focus music"),
        ("for coding", "coding music"), ("to study", "study music"), ("to sleep", "sleep music"),
        ("to relax", "relaxing music"), ("to work out", "workout music"),
    ]

    static func localIntent(for command: String) -> MusicIntent? {
        let normalized = DiscoveryText.phrase(command)
        if let control = self.controls[normalized] {
            return .control(control)
        }
        if normalized.hasPrefix("shuffle "), case .shuffleLikedSongs = self.shuffleIntent(for: normalized) {
            return .shuffleLikedSongs
        }
        let isInspection = normalized.contains("queue")
            ? self.queueInspectionPrefixes.contains(where: normalized.hasPrefix)
            : self.upcomingPrefixes.contains(where: normalized.hasPrefix) && self.upcomingSuffixes.contains(where: normalized.hasSuffix)
        return isInspection ? .inspectQueue : nil
    }

    static func fallbackIntent(for command: String) -> MusicIntent {
        if let control = self.controls[DiscoveryText.phrase(command)] {
            return .control(control)
        }
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if let search = self.explicitSearchQuery(from: trimmed) {
            return .search(search)
        }
        if let queued = self.queuedSubject(from: trimmed) {
            return .queue(MusicIntent.Query(text: self.searchText(for: queued), description: queued, source: .search))
        }
        if trimmed.lowercased().contains("shuffle") {
            return self.shuffleIntent(for: trimmed)
        }
        if let control = self.keywordControl(in: trimmed.lowercased()) {
            return .control(control)
        }
        let subject = self.strippingPrefix(self.playPrefixes, from: trimmed) ?? trimmed
        return .play(MusicIntent.Query(text: self.searchText(for: subject), description: subject, source: .search))
    }

    static func shuffleIntent(for request: String) -> MusicIntent {
        let words = Set(DiscoveryText.phrase(request).split(separator: " ").map(String.init))
        if words.contains("queue") {
            return .control(.shuffleQueue)
        }
        return words.isDisjoint(with: self.likedSongsWords) ? .control(.toggleShuffle) : .shuffleLikedSongs
    }

    static func explicitSearchQuery(from command: String) -> String? {
        self.strippingPrefix(self.searchPrefixes, from: command).flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func keywordControl(in lowered: String) -> MusicIntent.Control? {
        let rules: [([String], MusicIntent.Control)] = [
            (["skip", "next"], .skip), (["previous", "back"], .previous), (["dislike", "thumbs down"], .dislike),
        ]
        if let rule = rules.first(where: { $0.0.contains(where: lowered.contains) }) {
            return rule.1
        }
        if ["like", "i like this", "like this", "thumbs up"].contains(lowered) {
            return .like
        }
        return lowered.contains("clear") && lowered.contains("queue") ? .clearQueue : nil
    }

    private static func queuedSubject(from command: String) -> String? {
        if let subject = self.strippingPrefix(["queue "], from: command) {
            return subject
        }
        guard var subject = self.strippingPrefix(["add "], from: command) else { return nil }
        if let range = subject.lowercased().range(of: " to queue") {
            subject = String(subject[..<range.lowerBound])
        }
        return subject.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func strippingPrefix(_ prefixes: [String], from command: String) -> String? {
        let lowered = command.lowercased()
        return prefixes.first(where: lowered.hasPrefix).map {
            String(command.dropFirst($0.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private static func searchText(for subject: String) -> String {
        let lowered = subject.lowercased()
        if let artist = self.similarArtistMarkers.lazy.compactMap({ lowered.range(of: $0) }).map({
            String(lowered[$0.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }).first(where: { !$0.isEmpty }) {
            return artist
        }
        if lowered.contains("something") || lowered.contains("from the"),
           let decade = lowered.range(of: #"(19)?(20)?\d0s"#, options: .regularExpression)
        {
            return "\(lowered[decade]) music"
        }
        if let activity = self.activityPhrases.first(where: { lowered.contains($0.0) }) {
            return activity.1
        }
        if self.moodRequestMarkers.contains(where: lowered.contains), let mood = self.moodsAndGenres.first(where: lowered.contains) {
            return "\(mood) music"
        }
        return self.strippingPrefix(["some ", "something ", "anything "], from: subject) ?? subject
    }
}
