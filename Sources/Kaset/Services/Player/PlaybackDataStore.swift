import WebKit

enum PlaybackDataStore {
    case shared, cookieFree

    @MainActor var website: WKWebsiteDataStore? {
        self == .cookieFree ? .nonPersistent() : nil
    }
}
