import Foundation

@MainActor
enum YouTubeChapterProgress {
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
        let shown = chapters.filter { $0.startTime < duration }
        return shown.enumerated().map { index, chapter in
            let end = min(chapter.endTime ?? duration, duration)
            return PlayerBarProgressSegment(
                id: chapter.id,
                start: chapter.startTime / duration,
                end: end / duration,
                index: index,
                count: shown.count,
                title: chapter.title,
                itemLabel: String(localized: "Chapter"),
                rangeText: "\(chapter.startTime.playbackClock) – \(end.playbackClock)"
            )
        }
    }
}
