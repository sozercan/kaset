import Testing
@testable import Kaset

@Suite("Accessibility identifiers")
struct AccessibilityIdentifiersTests {
    @Test("Player windows are auxiliary; missing and unrelated identifiers are not")
    func auxiliaryWindows() {
        #expect(AccessibilityID.isAuxiliaryPlayerWindowIdentifier(AccessibilityID.VideoWindow.container))
        #expect(AccessibilityID.isAuxiliaryPlayerWindowIdentifier(AccessibilityID.MiniPlayer.container))
        #expect(AccessibilityID.isAuxiliaryPlayerWindowIdentifier(AccessibilityID.YouTubeContent.videoWindow))
        #expect(!AccessibilityID.isAuxiliaryPlayerWindowIdentifier(nil))
        #expect(!AccessibilityID.isAuxiliaryPlayerWindowIdentifier(""))
        #expect(!AccessibilityID.isAuxiliaryPlayerWindowIdentifier("unrelated.window"))
    }

    @Test("Identifiers used by UI tests are stable")
    func stableIdentifiers() {
        #expect(AccessibilityID.YouTubeContent.videoWindow == "youtubeContent.videoWindow")
        #expect(AccessibilityID.YouTubeContent.videoWindowFloatOnTop == "youtubeContent.videoWindow.floatOnTop")
        let sidebarNames = ["search", "home", "explore", "charts", "moodsAndGenres", "newReleases", "podcasts", "likedMusic", "library", "history"]
        let sidebarItems: [NavigationItem] = [.search, .home, .explore, .charts, .moodsAndGenres, .newReleases, .podcasts, .likedMusic, .library, .history]
        #expect(sidebarItems.map(\.accessibilityID) == sidebarNames.map { "sidebar.\($0)" })
    }
}
