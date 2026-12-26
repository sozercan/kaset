import Foundation

struct YouTubeChapter: Identifiable, Hashable {
    let videoId: String
    let title: String
    let startTime: TimeInterval
    var endTime: TimeInterval?
    var timeText: String?
    var thumbnailURL: URL?

    var id: String {
        "\(self.videoId)-\(Int((self.startTime * 1000).rounded()))-\(self.title)"
    }

    func contains(_ time: TimeInterval) -> Bool {
        time >= self.startTime && time < self.endTime ?? .infinity
    }

    static func timeline(_ chapters: [YouTubeChapter]) -> [YouTubeChapter] {
        var timeline: [YouTubeChapter] = []
        for chapter in chapters.sorted(by: { ($0.startTime, $0.title) < ($1.startTime, $1.title) })
            where timeline.last?.startTime != chapter.startTime
        {
            timeline.append(chapter)
        }
        for index in timeline.indices {
            let chapter = timeline[index]
            let ownEnd = chapter.endTime.flatMap { $0 > chapter.startTime ? $0 : nil }
            let nextStart = timeline.dropFirst(index + 1).first?.startTime
            timeline[index].endTime = [ownEnd, nextStart].compactMap(\.self).min()
        }
        return timeline
    }
}
