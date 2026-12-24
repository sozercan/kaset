import AppKit
import SwiftUI

@MainActor
final class VideoWindowController {
    static let shared = VideoWindowController()

    private static let frameAutosaveKey = "KasetVideoWindow"

    private var window: NSWindow?
    private weak var playerService: PlayerService?
    private var isClosing = false

    func show(
        playerService: PlayerService,
        webKitManager: WebKitManager,
        authService: AuthService
    ) {
        self.playerService = playerService

        playerService.presentation.videoWindowDidOpen()

        if let existingWindow = self.window {
            self.isClosing = false
            existingWindow.orderFront(nil)
            self.showWebVideo()
            return
        }

        let contentView = VideoPlayerWindow()
            .environment(playerService)
            .environment(webKitManager)
            .environment(authService)

        let window = DetachedVideoWindow.make(
            contentView: NSHostingView(rootView: contentView),
            contentSize: NSSize(width: 480, height: 270),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            title: "Video",
            identifier: AccessibilityID.VideoWindow.container
        )
        window.level = .normal
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.aspectRatio = NSSize(width: 16, height: 9)
        window.minSize = NSSize(width: 160, height: 90)
        window.setFrameAutosaveName(Self.frameAutosaveKey)
        if !window.setFrameUsingName(Self.frameAutosaveKey) {
            DetachedVideoWindow.positionAtDefaultLocation(window)
        }

        window.orderFront(nil)
        self.window = window
        self.isClosing = false

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.windowWillClose),
            name: NSWindow.willCloseNotification,
            object: window
        )

        self.showWebVideo()
    }

    private func showWebVideo() {
        guard self.playerService?.nativeAudio == nil else { return }
        SingletonPlayerWebView.shared.updateDisplayMode(.video)
    }

    func close() {
        guard !self.isClosing, let window = self.window else { return }
        self.isClosing = true
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: window)
        window.saveFrame(usingName: Self.frameAutosaveKey)
        self.performCleanup()
        window.close()
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard !self.isClosing else { return }
        self.isClosing = true

        if let window = notification.object as? NSWindow {
            window.saveFrame(usingName: Self.frameAutosaveKey)
        }

        self.performCleanup()

        if self.playerService?.showVideo == true {
            self.playerService?.showVideo = false
        }
    }

    private func performCleanup() {
        self.playerService?.presentation.videoWindowDidClose()
        SingletonPlayerWebView.shared.updateDisplayMode(.hidden)
        self.window = nil
        self.isClosing = false
    }
}
