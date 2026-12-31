import Foundation

struct YouTubePlaybackUpdate: Equatable {
    var isPlaying = false
    var progress: Double = 0
    var duration: Double = 0
    var hasReadyMedia = false
    var hasMediaError = false
    var videoId: String?
    var boundVideoId: String?
    var title: String?
    var isAd = false
    var isLive = false
    var nativePausePending = false
    var eventIssuedAtMilliseconds: Double?
}

extension YouTubePlaybackUpdate {
    init(json: JSON) {
        func nonEmpty(_ key: String) -> String? {
            json[key].string.flatMap { $0.isEmpty ? nil : $0 }
        }
        self.isPlaying = json["isPlaying"].bool ?? false
        self.progress = json["progress"].double.flatMap { $0.isFinite ? $0 : nil } ?? 0
        self.duration = json["duration"].double.flatMap { $0.isFinite ? $0 : nil } ?? 0
        self.hasReadyMedia = json["hasReadyMedia"].bool ?? false
        self.hasMediaError = json["hasMediaError"].bool ?? false
        self.videoId = nonEmpty("videoId")
        self.boundVideoId = nonEmpty("boundVideoId")
        self.title = json["title"].string
        self.isAd = json["isAd"].bool ?? false
        self.isLive = json["isLive"].bool ?? false
        self.nativePausePending = json["nativePausePending"].bool ?? false
        self.eventIssuedAtMilliseconds = json["eventIssuedAtMilliseconds"].double
    }

    func isReadyContent(of videoId: String?) -> Bool {
        !self.isAd && self.hasReadyMedia && videoId != nil && self.boundVideoId == videoId
    }
}
