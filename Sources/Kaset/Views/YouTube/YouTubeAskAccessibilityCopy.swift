import Foundation

enum YouTubeAskAccessibilityCopy {
    static func errorText(for error: YouTubeAskPresentationError) -> String {
        switch error {
        case .authentication:
            String(localized: "Sign in again to use Ask Gemini.")
        case .rateLimited:
            String(localized: "Ask Gemini is temporarily rate limited. Try again later.")
        case .preparation:
            String(localized: "Ask Gemini couldn’t prepare this chat.")
        case .restartRequired:
            String(localized: "Start a new chat to continue.")
        }
    }

    static func announcementText(
        for announcement: YouTubeAskViewModel.Announcement.Kind
    ) -> String {
        switch announcement {
        case .responseReady:
            String(localized: "Ask Gemini response ready")
        case .newChatReady:
            String(localized: "New Ask Gemini chat ready")
        }
    }
}
