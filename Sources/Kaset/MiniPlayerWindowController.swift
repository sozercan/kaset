import AppKit
import SwiftUI

@MainActor
final class MiniPlayerWindowController: NSObject, NSWindowDelegate {
    static let shared = MiniPlayerWindowController()
    private static let autosaveName = "KasetMiniPlayerWindow"

    private var window: NSWindow?
    private var hostingView: NSHostingView<AnyView>?
    private weak var playerService: PlayerService?
    private var animationTargetFrame: NSRect?

    static func makeTestInstance(window: NSWindow, playerService: PlayerService) -> MiniPlayerWindowController {
        let controller = MiniPlayerWindowController()
        controller.attach(window, playerService: playerService)
        return controller
    }

    func show(playerService: PlayerService, client: any YTMusicClientProtocol, syncedLyricsService: SyncedLyricsService, authService: AuthService) {
        let content = AnyView(
            MiniPlayerWindow(client: client)
                .environment(playerService)
                .environment(WebKitManager.shared)
                .environment(authService)
                .environment(FavoritesManager.shared)
                .environment(SongLikeStatusManager.shared)
                .environment(syncedLyricsService)
        )
        if let hostingView {
            hostingView.rootView = content
        } else {
            let hostingView = NSHostingView(rootView: content)
            hostingView.sizingOptions = []
            hostingView.safeAreaRegions = []
            self.hostingView = hostingView
            self.attach(Self.makeWindow(contentView: hostingView, panel: playerService.miniPlayerPanel), playerService: playerService)
        }
        self.playerService = playerService
        playerService.isMiniPlayerMiniaturized = self.window?.isMiniaturized ?? false
        self.syncWindowState(animated: false)
        self.window?.orderFront(nil)
    }

    func close() {
        guard let window else { return }
        window.saveFrame(usingName: Self.autosaveName)
        self.detach()
        window.close()
    }

    func closeFromUserAction() {
        _ = self.playerService?.presentation.closeMiniPlayer()
        self.close()
    }

    func returnToMainWindowFromUserAction() {
        _ = self.playerService?.presentation.closeMiniPlayer(restoringMainWindow: true)
        self.close()
    }

    func miniaturizeFromUserAction() {
        self.window?.miniaturize(nil)
    }

    func orderFrontIfVisible() {
        self.window?.orderFrontRegardless()
    }

    func syncWindowState(animated: Bool = true) {
        guard let window, let panel = self.playerService?.miniPlayerPanel else { return }
        window.level = SettingsManager.shared.keepMiniPlayerOnTop ? .floating : .normal
        window.contentMinSize = Self.size(for: .compact)
        window.contentMaxSize = Self.size(for: .lyrics)
        window.minSize = window.contentMinSize
        window.maxSize = window.contentMaxSize
        var frame = self.animationTargetFrame ?? window.frame
        let size = Self.size(for: panel)
        frame.origin.y += frame.height - size.height
        frame.size = size
        guard animated else {
            self.animationTargetFrame = nil
            Self.setFrameImmediately(frame, on: window)
            return
        }
        self.animationTargetFrame = frame
        NSAnimationContext.runAnimationGroup { context in
            context.duration = window.animationResizeTime(frame)
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(frame, display: true)
        } completionHandler: {
            MainActor.assumeIsolated {
                guard self.animationTargetFrame == frame else { return }
                self.animationTargetFrame = nil
            }
        }
    }

    func windowWillMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === self.window, let target = self.animationTargetFrame else { return }
        self.animationTargetFrame = nil
        let current = window.frame
        let rebased = NSRect(x: current.minX, y: current.maxY - target.height, width: target.width, height: target.height)
        Self.setFrameImmediately(rebased, on: window)
    }

    private static func setFrameImmediately(_ frame: NSRect, on window: NSWindow) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            window.animator().setFrame(frame, display: true)
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === self.window else { return }
        window.saveFrame(usingName: Self.autosaveName)
        _ = self.playerService?.presentation.closeMiniPlayer()
        self.detach()
    }

    func windowDidMiniaturize(_ notification: Notification) {
        self.setMiniaturized(true, by: notification)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        self.setMiniaturized(false, by: notification)
    }

    private func setMiniaturized(_ isMiniaturized: Bool, by notification: Notification) {
        guard notification.object as? NSWindow === self.window else { return }
        self.playerService?.isMiniPlayerMiniaturized = isMiniaturized
    }

    private func attach(_ window: NSWindow, playerService: PlayerService) {
        self.window = window
        self.playerService = playerService
        playerService.isMiniPlayerMiniaturized = window.isMiniaturized
        window.delegate = self
    }

    private func detach() {
        self.window?.delegate = nil
        self.playerService?.isMiniPlayerMiniaturized = false
        self.animationTargetFrame = nil
        self.window = nil
        self.hostingView = nil
        self.playerService = nil
    }

    static func size(for panel: PlayerService.MiniPlayerPanel) -> NSSize {
        switch panel {
        case .compact: NSSize(width: 320, height: 184)
        case .expanded: NSSize(width: 320, height: 320)
        case .lyrics: NSSize(width: 320, height: 500)
        }
    }

    private static func makeWindow(contentView: NSView, panel: PlayerService.MiniPlayerPanel) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.size(for: panel)),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let containerView = NSView(frame: NSRect(origin: .zero, size: Self.size(for: panel)))
        contentView.frame = containerView.bounds
        contentView.autoresizingMask = [.width, .height]
        containerView.addSubview(contentView)
        window.contentView = containerView
        window.isReleasedWhenClosed = false
        window.title = "Mini Player"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.backgroundColor = .clear
        window.isOpaque = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.identifier = NSUserInterfaceItemIdentifier(AccessibilityID.MiniPlayer.container)
        window.setFrameAutosaveName(Self.autosaveName)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        if !window.setFrameUsingName(Self.autosaveName), let screen = NSScreen.main?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: screen.maxX - window.frame.width - 32, y: screen.maxY - window.frame.height - 32))
        }
        return window
    }
}
