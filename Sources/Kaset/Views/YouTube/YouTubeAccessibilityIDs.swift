import Foundation

extension AccessibilityID.YouTubeContent {
    static let watchSurface = "youtubeContent.watchSurface"
    static let chaptersSection = "youtubeContent.chaptersSection"
    static let commentsSection = "youtubeContent.commentsSection"
    static let commentField = "youtubeContent.commentField"
    static let commentPostButton = "youtubeContent.commentPostButton"
    static let subscribeButton = "youtubeContent.subscribeButton"
    static let watchMoveHere = "youtubeContent.watchMoveHere"
    static let askButton = "youtubeContent.askButton"
    static let askOverlay = "youtubeContent.askOverlay"
    static let askPanel = "youtubeContent.askPanel"
    static let askInput = "youtubeContent.askInput"
    static let askToggle = "youtubeContent.askToggle"
    static let askTranscript = "youtubeContent.askTranscript"
    static let askNewChat = "youtubeContent.askNewChat"
    static let askStatus = "youtubeContent.askStatus"

    static func askSuggestion(index: Int) -> String {
        "youtubeContent.askSuggestion.\(index)"
    }
}
