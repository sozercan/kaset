import AppKit
import Testing
import WebKit
@testable import Kaset

@MainActor
struct YouTubeWatchSurfaceOwnershipTests {
    private let mainWindow = YouTubeWatchSurfaceOwnershipTests.window()
    private let detachedWindow = YouTubeWatchSurfaceOwnershipTests.window()
    private let controller = MockYouTubeWatchPlaybackController()
    private let inline = YouTubeWatchContainerView()
    private let floating = YouTubeWatchContainerView()
    private let surface: WKWebView
    private let browser: YouTubeWatchWebView
    private let player: YouTubePlayerService

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        self.surface = WKWebView(frame: .zero, configuration: configuration)
        self.browser = YouTubeWatchWebView.makeTestInstance(webView: self.surface)
        self.player = YouTubePlayerService(playbackController: self.controller)
        self.inline.attachment = .inline(videoId: "video-a")
        self.floating.attachment = .floating
        self.mainWindow.contentView = self.inline
        self.detachedWindow.contentView = self.floating
    }

    private static func window() -> NSWindow {
        NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
    }

    @Test("A closing fullscreen window cannot reclaim the same video after docking")
    func lateFloatingUpdateAfterFullscreen() {
        self.player.play(video: MockYouTubeClient.makeVideo(videoId: "video-a"))
        self.browser.ensureInHierarchy(container: self.inline, player: self.player)
        #expect(self.surface.superview === self.inline)

        self.player.popOutToWindow()
        self.browser.ensureInHierarchy(container: self.floating, player: self.player)
        self.browser.ensureInHierarchy(container: self.inline, player: self.player)
        #expect(self.surface.superview === self.floating)

        self.player.dockInline()
        self.browser.ensureInHierarchy(container: self.inline, player: self.player)
        self.browser.ensureInHierarchy(container: self.floating, player: self.player)
        #expect(self.surface.superview === self.inline)
        #expect(self.floating.subviews.isEmpty)
        #expect(self.controller.loads.count == 1)
    }

    @Test("Neither a stale watch page nor the outgoing window can reclaim a new inline video")
    func switchFromFloatingToAnotherInlineVideo() {
        self.player.play(video: MockYouTubeClient.makeVideo(videoId: "video-a"))
        self.player.popOutToWindow()
        self.browser.ensureInHierarchy(container: self.floating, player: self.player)

        let next = YouTubeWatchContainerView(frame: self.inline.bounds)
        self.inline.addSubview(next)
        next.attachment = .inline(videoId: "video-b")
        self.player.play(video: MockYouTubeClient.makeVideo(videoId: "video-b"))
        self.browser.ensureInHierarchy(container: next, player: self.player)
        self.browser.ensureInHierarchy(container: self.inline, player: self.player)
        self.browser.ensureInHierarchy(container: self.floating, player: self.player)
        #expect(self.surface.superview === next)
    }

    @Test("Inline handoff waits for a window and nonempty bounds without collapsing the web view")
    func waitsForWindowAndLayout() {
        self.player.play(video: MockYouTubeClient.makeVideo(videoId: "video-a"))
        self.player.popOutToWindow()
        self.browser.ensureInHierarchy(container: self.floating, player: self.player)

        self.player.dockInline()
        let incoming = YouTubeWatchContainerView()
        incoming.attachment = .inline(videoId: "video-a")
        self.browser.ensureInHierarchy(container: incoming, player: self.player)
        #expect(self.surface.window === self.detachedWindow)
        self.inline.addSubview(incoming)
        #expect(self.surface.window === self.detachedWindow)
        #expect(!self.surface.bounds.isEmpty)

        incoming.frame = self.inline.bounds
        incoming.layoutSubtreeIfNeeded()
        #expect(self.surface.superview === incoming)
        #expect(self.surface.window === self.mainWindow)
        #expect(self.surface.frame == incoming.alignedWebViewFrame())
    }

    @Test("Dismantling a pending inline surface invalidates its claim")
    func dismantledSurfaceCannotReattach() {
        self.player.play(video: MockYouTubeClient.makeVideo(videoId: "video-a"))
        self.browser.ensureInHierarchy(container: self.inline, player: self.player)
        let outgoing = YouTubeWatchContainerView(frame: self.inline.bounds)
        outgoing.attachment = .inline(videoId: "video-a")
        self.browser.ensureInHierarchy(container: outgoing, player: self.player)
        #expect(self.surface.superview === self.inline)
        YouTubeWatchSurfaceView.dismantleNSView(outgoing, coordinator: ())
        self.inline.addSubview(outgoing)
        outgoing.layoutSubtreeIfNeeded()
        #expect(self.surface.superview === self.inline)
    }

    @Test("A late outgoing Shorts host cannot reclaim the selected surface")
    func lateOutgoingShortsHostCannotReclaimSelectedSurface() {
        self.inline.attachment = .inline(videoId: "short-a")
        self.player.play(video: MockYouTubeClient.makeVideo(videoId: "short-a"))
        self.browser.ensureInHierarchy(container: self.inline, player: self.player)
        #expect(self.surface.superview === self.inline)

        let next = YouTubeWatchContainerView(frame: self.inline.bounds)
        self.inline.addSubview(next)
        next.attachment = .inline(videoId: "short-b")
        self.player.play(video: MockYouTubeClient.makeVideo(videoId: "short-b"))
        self.browser.ensureInHierarchy(container: next, player: self.player)
        self.browser.ensureInHierarchy(container: self.inline, player: self.player)
        #expect(self.surface.superview === next)

        self.player.stop()
        self.browser.ensureInHierarchy(container: self.inline, player: self.player)
        self.browser.ensureInHierarchy(container: self.floating, player: self.player)
        #expect(self.surface.superview === next)
    }
}
