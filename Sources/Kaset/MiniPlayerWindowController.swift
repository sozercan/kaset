import AppKit
import SwiftUI

@MainActor
final class MiniPlayerWindowController {
    static let shared = MiniPlayerWindowController()

    private var window: NSWindow?
    private var hostingView: NSHostingView<AnyView>?
    private weak var playerService: PlayerService?
    private var isClosing = false
    private var animationTargetFrame: NSRect?
    private var resizeGeneration = 0

    private let frameAutosaveKey = "KasetMiniPlayerWindow"

    private init() {}

    static func makeTestInstance(window: NSWindow, playerService: PlayerService) -> MiniPlayerWindowController {
        let controller = MiniPlayerWindowController()
        controller.window = window
        controller.playerService = playerService
        controller.observeWindow(window)
        return controller
    }

    func show(
        playerService: PlayerService,
        client: any YTMusicClientProtocol,
        syncedLyricsService: SyncedLyricsService,
        authService: AuthService
    ) {
        self.playerService = playerService

        let contentView = MiniPlayerWindow(client: client)
            .environment(playerService)
            .environment(WebKitManager.shared)
            .environment(authService)
            .environment(FavoritesManager.shared)
            .environment(SongLikeStatusManager.shared)
            .environment(syncedLyricsService)

        if let existingWindow = self.window {
            self.isClosing = false
            playerService.isMiniPlayerMiniaturized = existingWindow.isMiniaturized
            self.hostingView?.rootView = AnyView(contentView)
            existingWindow.delegate = nil
            Self.hideStandardWindowButtons(existingWindow)
            self.applyWindowLevel(existingWindow)
            self.applySize(for: playerService.miniPlayerPanel, window: existingWindow)
            existingWindow.orderFront(nil)
            return
        }

        let hostingView = NSHostingView(rootView: AnyView(contentView))
        hostingView.sizingOptions = []
        hostingView.safeAreaRegions = []
        self.hostingView = hostingView

        let initialContentRect = Self.contentRect(for: playerService.miniPlayerPanel)
        let window = NSWindow(
            contentRect: initialContentRect,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let containerView = NSView(frame: initialContentRect)
        hostingView.frame = containerView.bounds
        hostingView.autoresizingMask = [.width, .height]
        containerView.addSubview(hostingView)
        window.contentView = containerView
        window.isReleasedWhenClosed = false
        window.title = "Mini Player"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.delegate = nil
        window.isMovableByWindowBackground = true
        window.backgroundColor = .clear
        window.isOpaque = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.identifier = NSUserInterfaceItemIdentifier(AccessibilityID.MiniPlayer.container)
        window.setFrameAutosaveName(self.frameAutosaveKey)
        Self.hideStandardWindowButtons(window)
        self.applyWindowLevel(window)

        if !window.setFrameUsingName(self.frameAutosaveKey) {
            self.positionAtDefaultLocation(window: window)
        }
        self.applySize(for: playerService.miniPlayerPanel, window: window)

        self.observeWindow(window)
        window.orderFront(nil)
        self.window = window
        self.isClosing = false
    }

    func close() {
        guard !self.isClosing else { return }
        guard let window = self.window else { return }

        self.isClosing = true
        NotificationCenter.default.removeObserver(self, name: nil, object: window)
        window.saveFrame(usingName: self.frameAutosaveKey)
        self.performCleanup()
        window.close()
    }

    func closeFromUserAction() {
        _ = self.playerService?.closeMiniPlayer() ?? false
        self.close()
    }

    func returnToMainWindowFromUserAction() {
        _ = self.playerService?.closeMiniPlayer(restoringMainWindow: true) ?? false
        self.close()
    }

    func miniaturizeFromUserAction() {
        self.window?.miniaturize(nil)
    }

    func syncWindowState() {
        guard let window, let playerService else { return }
        self.applyWindowLevel(window)
        self.applySize(for: playerService.miniPlayerPanel, window: window, animated: true)
    }

    func orderFrontIfVisible() {
        self.window?.orderFrontRegardless()
    }

    private func observeWindow(_ window: NSWindow) {
        self.playerService?.isMiniPlayerMiniaturized = window.isMiniaturized
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.windowWillClose),
            name: NSWindow.willCloseNotification,
            object: window
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.windowWillMove),
            name: NSWindow.willMoveNotification,
            object: window
        )
        for name in [NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(self.windowMiniaturizationChanged),
                name: name,
                object: window
            )
        }
    }

    @objc private func windowMiniaturizationChanged(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === self.window else { return }
        self.playerService?.isMiniPlayerMiniaturized = notification.name == NSWindow.didMiniaturizeNotification
    }

    @objc private func windowWillMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === self.window,
              let targetFrame = self.animationTargetFrame
        else { return }
        let currentFrame = window.frame
        let rebasedFrame = NSRect(
            x: currentFrame.minX,
            y: currentFrame.maxY - targetFrame.height,
            width: targetFrame.width,
            height: targetFrame.height
        )
        self.resizeGeneration &+= 1
        self.animationTargetFrame = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            window.animator().setFrame(rebasedFrame, display: true)
        }
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard !self.isClosing else { return }
        self.isClosing = true

        if let window = notification.object as? NSWindow {
            window.saveFrame(usingName: self.frameAutosaveKey)
        }

        _ = self.playerService?.closeMiniPlayer() ?? false
        self.performCleanup()
    }

    private func performCleanup() {
        if let window {
            NotificationCenter.default.removeObserver(self, name: nil, object: window)
        }
        self.playerService?.isMiniPlayerMiniaturized = false
        self.animationTargetFrame = nil
        self.window = nil
        self.hostingView = nil
        self.playerService = nil
        self.isClosing = false
    }

    private func applyWindowLevel(_ window: NSWindow) {
        window.level = SettingsManager.shared.keepMiniPlayerOnTop ? .floating : .normal
    }

    private func applySize(for panel: PlayerService.MiniPlayerPanel, window: NSWindow, animated: Bool = false) {
        let size = Self.contentRect(for: panel).size
        let currentFrame = self.animationTargetFrame ?? window.frame
        var nextFrame = currentFrame
        nextFrame.origin.y += currentFrame.height - size.height
        nextFrame.size = size
        let compactSize = Self.contentRect(for: .compact).size
        let lyricsSize = Self.contentRect(for: .lyrics).size
        window.minSize = compactSize
        window.maxSize = lyricsSize
        window.contentMinSize = compactSize
        window.contentMaxSize = lyricsSize
        self.resizeGeneration &+= 1
        guard animated else {
            self.animationTargetFrame = nil
            window.setFrame(nextFrame, display: true)
            return
        }
        let generation = self.resizeGeneration
        self.animationTargetFrame = nextFrame
        NSAnimationContext.runAnimationGroup { context in
            context.duration = window.animationResizeTime(nextFrame)
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(nextFrame, display: true)
        } completionHandler: {
            MainActor.assumeIsolated {
                guard self.resizeGeneration == generation else { return }
                self.animationTargetFrame = nil
            }
        }
    }

    private func positionAtDefaultLocation(window: NSWindow) {
        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.visibleFrame
        let windowSize = window.frame.size
        let padding: CGFloat = 32
        window.setFrameOrigin(
            NSPoint(
                x: screenFrame.maxX - windowSize.width - padding,
                y: screenFrame.maxY - windowSize.height - padding
            )
        )
    }

    static func contentRect(for panel: PlayerService.MiniPlayerPanel) -> NSRect {
        switch panel {
        case .compact:
            NSRect(x: 0, y: 0, width: 320, height: 184)
        case .expanded:
            NSRect(x: 0, y: 0, width: 320, height: 320)
        case .lyrics:
            NSRect(x: 0, y: 0, width: 320, height: 500)
        }
    }

    private static func hideStandardWindowButtons(_ window: NSWindow) {
        [
            NSWindow.ButtonType.closeButton,
            .miniaturizeButton,
            .zoomButton,
        ].forEach { buttonType in
            window.standardWindowButton(buttonType)?.isHidden = true
        }
    }
}
