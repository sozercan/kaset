import AppKit
import SwiftUI

struct PersistentPlayerView: NSViewRepresentable {
    @Environment(WebKitManager.self) private var webKitManager
    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService

    let videoId: String?
    let isExpanded: Bool

    func makeNSView(context _: Context) -> NSView {
        let container = NSView(frame: .zero)
        container.wantsLayer = true
        self.attachWebView(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context _: Context) {
        self.attachWebView(to: container)
    }

    private func attachWebView(to container: NSView) {
        let webView = SingletonPlayerWebView.shared.getWebView(
            webKitManager: self.webKitManager,
            playerService: self.playerService,
            usesCookieFreeDataStore: self.authService.shouldUseCookieFreePlaybackDataStore
        )
        if webView.superview !== container {
            webView.removeFromSuperview()
            webView.autoresizingMask = [.width, .height]
            container.addSubview(webView)
        }
        webView.frame = container.bounds
    }
}
