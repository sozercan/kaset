import Foundation

@MainActor
enum YouTubeChapterProgress {
    private struct Span {
        let chapter: YouTubeChapter
        let start: TimeInterval
        let end: TimeInterval
    }

    static func markers(chapters: [YouTubeChapter], duration: TimeInterval) -> [PlayerBarProgressMarker] {
        chapters.compactMap { chapter in
            guard chapter.startTime > 0, chapter.startTime < duration else { return nil }
            return PlayerBarProgressMarker(
                id: chapter.id,
                fraction: chapter.startTime / duration,
                title: chapter.title,
                subtitle: chapter.timeText ?? chapter.startTime.playbackClock
            )
        }
    }

    static func segments(chapters: [YouTubeChapter], duration: TimeInterval) -> [PlayerBarProgressSegment] {
        guard duration.isFinite, duration > 0 else { return [] }
        let spans = Self.spans(of: Self.uniqueChapters(chapters, duration: duration), duration: duration)
        return spans.enumerated().map { index, span in
            PlayerBarProgressSegment(
                id: span.chapter.id,
                start: span.start / duration,
                end: span.end / duration,
                index: index,
                count: spans.count,
                title: span.chapter.title,
                itemLabel: String(localized: "Chapter"),
                rangeText: "\(span.start.playbackClock) – \(span.end.playbackClock)"
            )
        }
    }

    static func activeChapterID(in chapters: [YouTubeChapter], at currentTime: TimeInterval) -> YouTubeChapter.ID? {
        guard currentTime.isFinite, let index = Self.chapterIndex(in: chapters, at: currentTime) else {
            return nil
        }
        let chapter = chapters[index]
        let upperBound = chapter.endTime ?? (index + 1 < chapters.count ? chapters[index + 1].startTime : nil)
        if let upperBound {
            return currentTime < upperBound ? chapter.id : nil
        }
        return chapter.id
    }

    private static func chapterIndex(in chapters: [YouTubeChapter], at currentTime: TimeInterval) -> Int? {
        var low = 0
        var high = chapters.count
        while low < high {
            let mid = low + (high - low) / 2
            if chapters[mid].startTime <= currentTime {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low > 0 ? low - 1 : nil
    }

    private static func uniqueChapters(_ chapters: [YouTubeChapter], duration: TimeInterval) -> [YouTubeChapter] {
        let sorted = chapters
            .filter { $0.startTime.isFinite && $0.startTime >= 0 && $0.startTime < duration }
            .sorted { lhs, rhs in
                lhs.startTime != rhs.startTime ? lhs.startTime < rhs.startTime : lhs.title < rhs.title
            }
        var unique: [YouTubeChapter] = []
        for chapter in sorted where unique.last?.startTime != chapter.startTime {
            unique.append(chapter)
        }
        return unique
    }

    private static func spans(of chapters: [YouTubeChapter], duration: TimeInterval) -> [Span] {
        chapters.enumerated().compactMap { index, chapter in
            let start = chapter.startTime
            let upperBound = chapters.indices.contains(index + 1) ? min(chapters[index + 1].startTime, duration) : duration
            let explicitEnd = chapter.endTime.flatMap { $0.isFinite && $0 > start ? $0 : nil }
            let end = min(explicitEnd ?? upperBound, upperBound)
            return end > start ? Span(chapter: chapter, start: start, end: end) : nil
        }
    }
}

@MainActor
final class YouTubeChapterProgressCache {
    struct Key: Equatable {
        let chapters: [YouTubeChapter]
        let duration: TimeInterval
    }

    struct Snapshot: Equatable {
        let markers: [PlayerBarProgressMarker]
        let segments: [PlayerBarProgressSegment]

        static let empty = Self(markers: [], segments: [])
    }

    private var cachedKey: Key?
    private var cachedSnapshot = Snapshot.empty

    func snapshot(
        chapters: [YouTubeChapter],
        duration: TimeInterval,
        makeMarkers: ([YouTubeChapter], TimeInterval) -> [PlayerBarProgressMarker] = YouTubeChapterProgress.markers,
        makeSegments: ([YouTubeChapter], TimeInterval) -> [PlayerBarProgressSegment] = YouTubeChapterProgress.segments
    ) -> Snapshot {
        let normalizedDuration = duration.isFinite && duration > 0 ? duration : 0
        let key = Key(chapters: chapters, duration: normalizedDuration)
        if self.cachedKey == key {
            return self.cachedSnapshot
        }
        self.cachedKey = key
        guard normalizedDuration > 0, !chapters.isEmpty else {
            self.cachedSnapshot = .empty
            return .empty
        }
        let snapshot = Snapshot(
            markers: makeMarkers(chapters, normalizedDuration),
            segments: makeSegments(chapters, normalizedDuration)
        )
        self.cachedSnapshot = snapshot
        return snapshot
    }
}
