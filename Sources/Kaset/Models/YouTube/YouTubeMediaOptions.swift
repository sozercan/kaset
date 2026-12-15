import Foundation

struct YouTubeMediaOptions: Equatable {
    var captionTracks: [YouTubeCaptionTrack] = []
    var activeCaptionLanguageCode: String?
    var qualityLevels: [String] = []
    var currentQuality: String?
    var audioTracks: [YouTubeAudioTrack] = []
    var activeAudioTrackID: String?

    var isComplete: Bool {
        !self.captionTracks.isEmpty && !self.audioTracks.isEmpty && self.activeAudioTrackID != nil
    }
}

extension YouTubeMediaOptions {
    init(json: JSON) {
        func nonEmpty(_ value: JSON) -> String? {
            value.string.flatMap { $0.isEmpty ? nil : $0 }
        }
        self.captionTracks = json["captions"].array.compactMap { track in
            guard let code = nonEmpty(track["code"]), let name = nonEmpty(track["name"]) else { return nil }
            return YouTubeCaptionTrack(languageCode: code, displayName: name)
        }
        self.activeCaptionLanguageCode = nonEmpty(json["caption"])
        self.qualityLevels = json["qualities"].array.compactMap(\.string)
        self.currentQuality = nonEmpty(json["quality"])
        self.audioTracks = json["audioTracks"].array.compactMap { track in
            guard let id = nonEmpty(track["id"]), let name = nonEmpty(track["name"]) else { return nil }
            return YouTubeAudioTrack(
                id: id,
                displayName: name,
                isOriginal: track["isDefault"].bool ?? false,
                isAutoDubbed: track["isAutoDubbed"].bool ?? false
            )
        }
        self.activeAudioTrackID = nonEmpty(json["audioTrack"])
    }
}
