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
                subtitle: chapter.timeText ?? PlayerBarSeekController.formatTime(chapter.startTime)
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
                rangeText: "\(PlayerBarSeekController.formatTime(span.start)) – \(PlayerBarSeekController.formatTime(span.end))"
            )
        }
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
