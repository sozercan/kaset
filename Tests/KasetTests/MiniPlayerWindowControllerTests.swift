import AppKit
import Testing
@testable import Kaset

@Suite("Mini player playback hosting", .serialized, .tags(.service))
@MainActor
struct MiniPlayerWindowControllerTests {
    @Test("Minimizing and restoring an open mini player transfers playback hosting", arguments: [
        PlayerService.MiniPlayerMode.auxiliary,
        .switchFromMainWindow,
    ])
    func miniaturizationTransfersPlaybackHosting(mode: PlayerService.MiniPlayerMode) {
        let playerService = PlayerService()
        playerService.presentation.openMiniPlayer(mode: mode)
        let window = Self.makeWindow()
        let controller = MiniPlayerWindowController.makeTestInstance(window: window, playerService: playerService)
        defer { controller.close() }
        #expect(playerService.shouldHostPlaybackInMiniPlayer)

        NotificationCenter.default.post(name: NSWindow.didMiniaturizeNotification, object: window)

        #expect(playerService.isMiniPlayerVisible)
        #expect(playerService.isMiniPlayerMiniaturized)
        #expect(!playerService.shouldHostPlaybackInMiniPlayer)

        let otherWindow = Self.makeWindow()
        defer { otherWindow.close() }
        NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: otherWindow)
        #expect(!playerService.shouldHostPlaybackInMiniPlayer)

        NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: window)

        #expect(playerService.isMiniPlayerVisible)
        #expect(!playerService.isMiniPlayerMiniaturized)
        #expect(playerService.shouldHostPlaybackInMiniPlayer)

        playerService.showVideo = true
        NotificationCenter.default.post(name: NSWindow.didMiniaturizeNotification, object: window)
        NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: window)
        #expect(!playerService.shouldHostPlaybackInMiniPlayer)
    }

    @Test("Closing a minimized window clears its state and ignores late notifications")
    func closingMinimizedWindowClearsState() {
        let playerService = PlayerService()
        playerService.presentation.openMiniPlayer()
        let window = Self.makeWindow()
        let controller = MiniPlayerWindowController.makeTestInstance(window: window, playerService: playerService)
        defer { controller.close() }
        NotificationCenter.default.post(name: NSWindow.didMiniaturizeNotification, object: window)
        #expect(playerService.isMiniPlayerMiniaturized)

        controller.closeFromUserAction()

        #expect(!playerService.isMiniPlayerVisible)
        #expect(!playerService.isMiniPlayerMiniaturized)
        #expect(!playerService.shouldHostPlaybackInMiniPlayer)

        playerService.presentation.openMiniPlayer()
        NotificationCenter.default.post(name: NSWindow.didMiniaturizeNotification, object: window)
        #expect(!playerService.isMiniPlayerMiniaturized)
        #expect(playerService.shouldHostPlaybackInMiniPlayer)
    }

    @Test("Opening the mini player renders its content with every required service")
    func showRendersContent() throws {
        let playerService = PlayerService()
        let controller = MiniPlayerWindowController()
        controller.show(
            playerService: playerService,
            youtubePlayerService: YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController()),
            client: MockYTMusicClient(),
            syncedLyricsService: SyncedLyricsService(providers: []),
            authService: AuthService()
        )
        defer { controller.close() }

        let window = try #require(NSApplication.shared.windows.first { $0.delegate === controller })
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        #expect(window.isVisible)
    }

    private static func makeWindow() -> NSWindow {
        let window = MiniPlayerTestWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 184),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }
}

@MainActor
private final class MiniPlayerTestWindow: NSWindow {
    override func saveFrame(usingName _: NSWindow.FrameAutosaveName) {}
}
