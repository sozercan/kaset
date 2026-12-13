import Foundation

struct YouTubeChapter: Identifiable, Hashable {
    let videoId: String?
    let title: String
    let startTime: TimeInterval
    var endTime: TimeInterval?
    var timeText: String?
    var thumbnailURL: URL?

    var id: String {
        "\(self.videoId ?? "")-\(Int((self.startTime * 1000).rounded()))-\(self.title)"
    }
}
