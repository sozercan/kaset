import AppKit
import Testing
import WebKit
@testable import Kaset

@MainActor
struct YouTubeWatchSurfaceOwnershipTests {
    @Test("Only the page or window the surface belongs to may attach it")
    func slotHoldsSurface() {
        let shorts = YouTubeSurface.docked(.shorts(videoId: "b"))
        #expect(YouTubeSurfaceSlot.page(.shorts(videoId: "b")).holds(shorts))
        #expect(!YouTubeSurfaceSlot.page(.shorts(videoId: "a")).holds(shorts))
        #expect(!YouTubeSurfaceSlot.page(.watchPage(videoId: "b")).holds(shorts))
        #expect(!YouTubeSurfaceSlot.window.holds(shorts))

        #expect(YouTubeSurfaceSlot.window.holds(.floating) && YouTubeSurfaceSlot.window.holds(.fullView))
        #expect(!YouTubeSurfaceSlot.page(.shorts(videoId: "a")).holds(.none))
    }

    @Test("Attaching the surface moves it out of its previous container")
    func attachingMovesSurface() {
        let webView = WKWebView()
        let controller = YouTubeWatchWebView.makeTestInstance(webView: webView)
        let page = NSView()
        let window = NSView()
        controller.ensureInHierarchy(container: page)
        controller.ensureInHierarchy(container: window)

        #expect(webView.superview === window)
        #expect(page.subviews.isEmpty)
    }
}
