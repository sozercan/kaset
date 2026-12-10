import Foundation

struct YouTubeFeedbackDismissal: Identifiable, Equatable {
    var id = UUID()
    let action: YouTubeFeedbackAction
    let videoID: String
    let channelID: String?

    var canUndo: Bool {
        self.action.undoToken != nil
    }

    init(action: YouTubeFeedbackAction, video: YouTubeVideo) {
        self.action = action
        self.videoID = video.videoId
        self.channelID = action.kind == .dontRecommendChannel ? video.channelId : nil
    }

    func matches(_ video: YouTubeVideo) -> Bool {
        video.videoId == self.videoID || (self.channelID != nil && video.channelId == self.channelID)
    }
}
