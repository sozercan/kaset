import AppKit
import Testing
import WebKit
@testable import Kaset

@Suite("YouTube sign-in window", .serialized, .tags(.service))
@MainActor
struct YouTubeSignInWindowTests {
    private let webView = WKWebView()
    private let container = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
    private let sut: YouTubeWatchWebView

    init() {
        self.sut = YouTubeWatchWebView.makeTestInstance(webView: self.webView)
        self.sut.ensureInHierarchy(container: self.container)
    }

    @Test("Google sign-in pages open the window, consent and lookalike pages do not")
    func signInPages() {
        let isSignIn = { WebPlaybackDocumentGeneration.isSignInURL(URL(string: $0)) }
        #expect(isSignIn("https://accounts.google.com/v3/signin/identifier"))
        #expect(isSignIn("https://accounts.google.com.br/v3/signin/challenge"))
        #expect(!isSignIn("https://accounts.google.com.br/accounts/SetSID"))
        #expect(!isSignIn("https://accounts.youtube.com/accounts/SetSID"))
        #expect(!isSignIn("https://consent.youtube.com/m"))
        #expect(!isSignIn("https://www.youtube.com/watch?v=abc"))
        #expect(!isSignIn("https://accounts.google.com.example.com/signin"))
        #expect(!isSignIn("http://accounts.google.com/signin"))
    }

    @Test("Signing in moves the page to its own window and returns it to the video area")
    func movesPageAndReturnsIt() {
        self.sut.showSignInWindow { Issue.record("Sign-in was cancelled") }
        #expect(self.webView.superview !== self.container)
        #expect(self.webView.window?.isVisible == true)

        self.sut.closeSignInWindow()
        #expect(self.webView.superview === self.container)
        #expect(self.webView.frame == self.container.bounds)
    }

    @Test("A video area that updates during sign-in gets the page only afterwards")
    func updatedVideoAreaWaits() {
        let next = NSView(frame: self.container.frame)
        let stale = NSView()
        self.sut.showSignInWindow { Issue.record("Sign-in was cancelled") }

        self.sut.ensureInHierarchy(container: next, expectedVideoId: "a", selectedVideoId: "a")
        self.sut.ensureInHierarchy(container: stale, expectedVideoId: "b", selectedVideoId: "a")
        #expect(self.webView.superview !== next)

        self.sut.closeSignInWindow()
        #expect(self.webView.superview === next)
    }

    @Test("Only closing the window by hand cancels the sign-in")
    func closingCancels() {
        var cancellations = 0
        self.sut.showSignInWindow { cancellations += 1 }
        self.sut.closeSignInWindow()
        #expect(cancellations == 0)

        self.sut.showSignInWindow { cancellations += 1 }
        self.webView.window?.performClose(nil)
        #expect(cancellations == 1)
        #expect(self.webView.superview === self.container)
        #expect(self.webView.isHidden)
    }

    @Test("A replacement video dismisses the old sign-in before submitting its request")
    func replacementDismissesSignIn() {
        let service = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController(), shouldPopOutOnNavigateAway: { true })
        let coordinator = YouTubeWatchCoordinator(playerService: service, webKitManager: nil)
        let page = OfflineWatchPage()
        self.sut.showSignInWindow { Issue.record("Replacement cancelled playback") }
        let window = self.webView.window
        coordinator.onSignInPageChange = { if !$0 { self.sut.closeSignInWindow() } }
        page.beforeLoad = {
            #expect(window?.isVisible == false)
            #expect(self.webView.isHidden)
        }
        coordinator.load(videoId: "replacement", resumeAt: nil, in: page)
        #expect(self.webView.superview === self.container)
        #expect(self.webView.isHidden)
    }

    @Test("Only the active replacement commit reveals the player again")
    func replacementCommitRestoresVisibility() throws {
        let service = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController(), shouldPopOutOnNavigateAway: { true })
        let coordinator = YouTubeWatchCoordinator(playerService: service, webKitManager: nil)
        let page = OfflineWatchPage()
        let stale = try #require(page.loadHTMLString("<p>previous</p>", baseURL: nil))
        let active = try #require(page.loadHTMLString("<p>replacement</p>", baseURL: nil))
        page.navigation = active
        page.isHidden = true
        coordinator.load(videoId: "replacement", resumeAt: nil, in: page)
        coordinator.webView(page, didCommit: stale)
        #expect(page.isHidden)
        coordinator.webView(page, didCommit: active)
        #expect(!page.isHidden)
    }

    @Test("Tearing down the player closes the window")
    func tearDownClosesWindow() {
        self.sut.showSignInWindow { Issue.record("Sign-in was cancelled") }
        let window = self.webView.window
        self.sut.tearDown()
        #expect(window?.isVisible == false)
        #expect(self.webView.superview == nil)
    }
}

private final class OfflineWatchPage: WKWebView {
    var beforeLoad: (() -> Void)?
    var navigation: WKNavigation?

    override func load(_: URLRequest) -> WKNavigation? {
        self.beforeLoad?()
        return self.navigation
    }
}
