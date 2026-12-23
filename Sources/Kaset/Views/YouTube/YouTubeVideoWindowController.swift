import AppKit
import SwiftUI

@MainActor
final class YouTubeVideoWindowController {
    static let shared = YouTubeVideoWindowController()

    private static let frameAutosaveKey = "KasetYouTubeVideoWindow"
    private static let minContentSize = NSSize(width: 512, height: 288)
    private static let observedNotifications: [(name: Notification.Name, selector: Selector)] = [
        (NSWindow.willCloseNotification, #selector(YouTubeVideoWindowController.windowWillClose(_:))),
        (NSWindow.willEnterFullScreenNotification, #selector(YouTubeVideoWindowController.windowWillEnterFullScreen(_:))),
        (NSWindow.didEnterFullScreenNotification, #selector(YouTubeVideoWindowController.windowDidEnterFullScreen(_:))),
        (NSWindow.willExitFullScreenNotification, #selector(YouTubeVideoWindowController.windowWillExitFullScreen(_:))),
        (NSWindow.didExitFullScreenNotification, #selector(YouTubeVideoWindowController.windowDidExitFullScreen(_:))),
    ]

    private var window: NSWindow?
    private weak var youtubePlayerService: YouTubePlayerService?
    private var isClosing = false
    private var isPoppingOutToFullView = false
    private var resizeGuard: YouTubeVideoWindowResizeGuard?
    private var fullscreenIntent = YouTubeVideoWindowFullscreenIntentState()
    private var fullViewSourceFrame: NSRect?
    private var usesTransientFullViewFrame = false

    func show(youtubePlayerService: YouTubePlayerService, authService: AuthService) {
        self.youtubePlayerService = youtubePlayerService
        let title = youtubePlayerService.currentVideo?.displayTitle ?? "YouTube"

        if let existingWindow = self.window {
            self.isClosing = false
            self.fullViewSourceFrame = nil
            existingWindow.title = title
            self.syncWindowState()
            existingWindow.orderFront(nil)
            return
        }

        let contentView = YouTubeVideoWindowContent()
            .environment(youtubePlayerService)
            .environment(authService)
        let window = self.makeWindow(contentView: NSHostingView(rootView: contentView), title: title)

        if let sourceFrame = self.fullViewSourceFrame {
            self.fullViewSourceFrame = nil
            self.usesTransientFullViewFrame = true
            window.setFrame(sourceFrame, display: false)
        } else {
            self.applySavedFrame(to: window)
        }

        window.orderFront(nil)
        self.window = window
        self.isClosing = false

        for (name, selector) in Self.observedNotifications {
            NotificationCenter.default.addObserver(self, selector: selector, name: name, object: window)
        }
    }

    private func makeWindow(contentView: NSView, title: String) -> NSWindow {
        let window = DetachedVideoWindow.make(
            contentView: contentView,
            contentSize: NSSize(width: 640, height: 360),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            title: title,
            identifier: AccessibilityID.YouTubeContent.videoWindow
        )
        self.applyDesiredWindowedLevel(to: window)
        YouTubeVideoWindowLevelPolicy.configureCollectionBehavior(of: window)
        let resizeGuard = YouTubeVideoWindowResizeGuard(
            minContentSize: Self.minContentSize,
            onDidFailToEnterFullScreen: { [weak self] window in
                self?.handleFailedFullscreenEntry(window)
            },
            onDidFailToExitFullScreen: { [weak self] window in
                self?.handleFailedFullscreenExit(window)
            }
        )
        self.resizeGuard = resizeGuard
        window.delegate = resizeGuard
        window.contentMinSize = Self.minContentSize
        return window
    }

    func syncWindowState() {
        guard let window = self.window else { return }
        let isFullscreenOrTransitioning = self.youtubePlayerService?.windowFullscreenPhase.blocksWindowedControls == true
            || window.styleMask.contains(.fullScreen)
        guard YouTubeVideoWindowLevelPolicy.canApplyLiveChange(
            isFullscreenOrTransitioning: isFullscreenOrTransitioning
        ) else { return }

        self.applyDesiredWindowedLevel(to: window)
    }

    private func applyDesiredWindowedLevel(to window: NSWindow) {
        YouTubeVideoWindowLevelPolicy.applyWindowedLevel(
            isPinned: SettingsManager.shared.keepYouTubeVideoOnTop,
            to: window
        )
    }

    @objc private func windowWillEnterFullScreen(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        self.youtubePlayerService?.windowFullscreenPhase = .entering
        self.applyFrameAutosaveTransition(.willEnterFullScreen, to: window)
    }

    @objc private func windowDidEnterFullScreen(_: Notification) {
        self.youtubePlayerService?.windowFullscreenPhase = .fullscreen
    }

    @objc private func windowWillExitFullScreen(_: Notification) {
        self.youtubePlayerService?.windowFullscreenPhase = .exiting
    }

    @objc private func windowDidExitFullScreen(_ notification: Notification) {
        let returnsInline = self.fullscreenIntent.consumeReturnInlineOnExit()
        if let window = notification.object as? NSWindow {
            if !returnsInline {
                self.leaveTransientFullViewFrame(window)
            }
            if !self.usesTransientFullViewFrame {
                self.applyFrameAutosaveTransition(.didExitFullScreen, to: window)
            }
            self.applyDesiredWindowedLevel(to: window)
        }
        self.youtubePlayerService?.windowFullscreenPhase = .windowed
        if returnsInline {
            self.youtubePlayerService?.requestPopIn()
        }
    }

    private func handleFailedFullscreenEntry(_ window: NSWindow) {
        self.leaveTransientFullViewFrame(window)
        self.applyFrameAutosaveTransition(.didFailToEnterFullScreen, to: window)
        self.fullscreenIntent.cancelReturnInlineOnExit()
        self.applyDesiredWindowedLevel(to: window)
        self.youtubePlayerService?.windowFullscreenPhase = .windowed
    }

    private func handleFailedFullscreenExit(_ window: NSWindow) {
        self.youtubePlayerService?.windowFullscreenPhase = .settled(
            isFullScreen: window.styleMask.contains(.fullScreen)
        )
    }

    private func applySavedFrame(to window: NSWindow) {
        window.setFrameAutosaveName(Self.frameAutosaveKey)
        if !window.setFrameUsingName(Self.frameAutosaveKey) {
            DetachedVideoWindow.positionAtDefaultLocation(window)
        }
        let currentContent = window.contentRect(forFrameRect: window.frame).size
        let normalized = YouTubeVideoWindowResizeGuard.normalizedContentSize(
            for: currentContent,
            minContentSize: Self.minContentSize
        )
        if abs(currentContent.width - normalized.width) > 1
            || abs(currentContent.height - normalized.height) > 1
        {
            window.setContentSize(normalized)
        }
    }

    private func leaveTransientFullViewFrame(_ window: NSWindow) {
        guard self.usesTransientFullViewFrame else { return }
        self.usesTransientFullViewFrame = false
        self.applySavedFrame(to: window)
    }

    private func applyFrameAutosaveTransition(
        _ transition: YouTubeVideoWindowFrameAutosaveState.Transition,
        to window: NSWindow
    ) {
        var state = YouTubeVideoWindowFrameAutosaveState(
            restorableName: Self.frameAutosaveKey,
            currentName: window.frameAutosaveName
        )
        state.handle(transition)
        window.setFrameAutosaveName(state.currentName)
    }

    func toggleFullscreen(returnInlineOnExit: Bool = false) {
        guard let window = self.window else { return }
        if window.styleMask.contains(.fullScreen) {
            self.youtubePlayerService?.windowFullscreenPhase = .exiting
        } else {
            self.youtubePlayerService?.windowFullscreenPhase = .entering
            if returnInlineOnExit {
                self.fullscreenIntent.requestReturnInlineOnExit()
            }
        }
        window.toggleFullScreen(nil)
    }

    func toggleFullView(for player: YouTubePlayerService) {
        guard !self.isPoppingOutToFullView,
              !player.windowFullscreenPhase.isTransitioning
        else { return }
        if player.surfaceLocation == .inline {
            self.fullViewSourceFrame = Self.inlineVideoScreenFrame()
            player.popOutToWindow()
            self.isPoppingOutToFullView = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                self.isPoppingOutToFullView = false
                self.toggleFullscreen(returnInlineOnExit: true)
            }
        } else {
            self.toggleFullscreen()
        }
    }

    func setWindowChromeVisible(_ visible: Bool) {
        guard let window = self.window else { return }
        for buttonType in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(buttonType)?.animator().alphaValue = visible ? 1 : 0
        }
    }

    func close() {
        guard !self.isClosing, let window = self.window else { return }
        self.isClosing = true
        self.saveFrameIfRestorable(window)
        self.performCleanup()
        window.close()
    }

    private func saveFrameIfRestorable(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen), !self.usesTransientFullViewFrame else { return }
        window.saveFrame(usingName: Self.frameAutosaveKey)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard !self.isClosing else { return }
        self.isClosing = true

        if let window = notification.object as? NSWindow {
            self.saveFrameIfRestorable(window)
        }

        let service = self.youtubePlayerService
        self.performCleanup()

        if service?.surfaceLocation == .floating {
            service?.stop()
        }
    }

    private func performCleanup() {
        self.youtubePlayerService?.windowFullscreenPhase = .windowed
        self.fullscreenIntent.cancelReturnInlineOnExit()
        self.fullViewSourceFrame = nil
        self.usesTransientFullViewFrame = false
        if let window = self.window {
            NotificationCenter.default.removeObserver(self, name: nil, object: window)
        }
        self.resizeGuard?.invalidate()
        self.window?.delegate = nil
        self.resizeGuard = nil
        self.window = nil
        self.isClosing = false
    }

    private static func inlineVideoScreenFrame() -> NSRect? {
        guard let webView = YouTubeWatchWebView.shared.webView,
              let window = webView.window,
              !webView.bounds.isEmpty
        else { return nil }
        return window.convertToScreen(webView.convert(webView.bounds, to: nil))
    }
}
