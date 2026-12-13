import Foundation

struct MixTrackEntry: Identifiable, Hashable {
    let id = UUID()
    let startTime: TimeInterval
    let endTime: TimeInterval?
    let title: String
    let artist: String?

    init(startTime: TimeInterval, endTime: TimeInterval?, title: String, artist: String?) {
        self.startTime = startTime
        self.endTime = endTime
        self.title = title
        self.artist = artist
    }

    init(fromChapterTitle title: String, startTime: TimeInterval, endTime: TimeInterval?) {
        let parsed = Self.parseArtistTitle(from: title)
        self.init(startTime: startTime, endTime: endTime, title: parsed.title, artist: parsed.artist)
    }

    static func parseArtistTitle(from raw: String) -> (artist: String?, title: String) {
        let spacedSeparators = [" - ", " – ", " — ", " − "]
        let unspacedUnicodeSeparators = ["–", "—", "−"]
        let spacedRange = spacedSeparators
            .compactMap { raw.range(of: $0) }
            .min { $0.lowerBound < $1.lowerBound }
        let fallbackRange = unspacedUnicodeSeparators
            .compactMap { raw.range(of: $0) }
            .min { $0.lowerBound < $1.lowerBound }
        guard let dashRange = spacedRange ?? fallbackRange else {
            return (nil, raw.trimmingCharacters(in: .whitespaces))
        }
        let artist = raw[..<dashRange.lowerBound].trimmingCharacters(in: .whitespaces)
        let title = raw[dashRange.upperBound...].trimmingCharacters(in: .whitespaces)
        return (artist.isEmpty ? nil : artist, title)
    }
}

struct MixTracklist: Hashable {
    enum Source: Hashable {
        case chapters
        case description
    }

    let videoId: String
    let entries: [MixTrackEntry]
    let source: Source
    let hasExplicitTracklistSignal: Bool

    init(
        videoId: String,
        entries: [MixTrackEntry],
        source: Source,
        hasExplicitTracklistSignal: Bool = false
    ) {
        self.videoId = videoId
        let preservesHeadedDescriptionTitles = source == .description && hasExplicitTracklistSignal
        self.entries = entries
            .filter {
                !$0.title.isEmpty
                    && ($0.artist != nil
                        || preservesHeadedDescriptionTitles
                        || !Self.isGenericNavigationTitle($0.title))
            }
            .sorted { $0.startTime < $1.startTime }
        self.source = source
        self.hasExplicitTracklistSignal = hasExplicitTracklistSignal
    }

    var knownDurationLowerBound: TimeInterval? {
        self.entries
            .map { max($0.startTime, $0.endTime ?? $0.startTime) }
            .max()
    }

    func entry(at progress: TimeInterval) -> MixTrackEntry? {
        guard let entry = self.entries.last(where: { $0.startTime <= progress }) else { return nil }
        if let endTime = entry.endTime, progress >= endTime {
            return nil
        }
        return entry
    }

    func effectiveDuration(for entry: MixTrackEntry, videoDuration: TimeInterval?) -> TimeInterval? {
        let index = self.entries.firstIndex { $0.id == entry.id }
        let next = index.flatMap { self.entries.indices.contains($0 + 1) ? self.entries[$0 + 1].startTime : nil }
        let parentEnd = self.entries.last?.id == entry.id ? videoDuration : nil
        let end = entry.endTime
            ?? next.flatMap { $0 > entry.startTime ? $0 : nil }
            ?? parentEnd.flatMap { $0 > entry.startTime ? $0 : nil }
        return end.map { $0 - entry.startTime }
    }

    static let minEntryCount = 3

    var isMix: Bool {
        guard self.entries.count >= Self.minEntryCount else { return false }
        if self.source == .description, self.hasExplicitTracklistSignal {
            return true
        }
        let parsedArtistCount = self.entries.count { $0.artist != nil }
        return parsedArtistCount * 2 >= self.entries.count
    }

    private static func isGenericNavigationTitle(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.lowercased()
        let exactLabels: Set = [
            "intro", "introduction", "outro", "verse", "chorus", "bridge", "interlude",
            "opening", "closing", "credits", "main section", "q&a", "qa",
        ]
        if exactLabels.contains(normalized) {
            return true
        }
        for prefix in [
            "chapter ", "chapter-", "part ", "part-", "section ", "section-",
            "segment ", "segment-", "topic ", "topic-",
        ] where normalized.hasPrefix(prefix) {
            let suffix = trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            if Int(suffix) != nil {
                return true
            }
            if !suffix.isEmpty,
               suffix == suffix.uppercased(),
               suffix.range(
                   of: #"^M{0,3}(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$"#,
                   options: .regularExpression
               ) != nil
            {
                return true
            }
        }
        return false
    }
}
