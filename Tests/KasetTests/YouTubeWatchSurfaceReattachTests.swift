import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Kaset

@Suite("YouTube watch surface reattachment", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct YouTubeWatchSurfaceReattachTests {
    @Test("Opening video A, then B, then A keeps the watch webView attached to the visible window", arguments: [false, true])
    func openAThenBThenA(popsOutOnNavigateAway: Bool) async throws {
        let harness = try WatchNavigationHarness(popsOutOnNavigateAway: popsOutOnNavigateAway)
        defer { harness.tearDown() }

        let videoA = MockYouTubeClient.makeVideo(videoId: "video-a")
        let videoB = MockYouTubeClient.makeVideo(videoId: "video-b")

        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after opening A")

        harness.open(videoB)
        try await harness.waitForAttachedSurface(videoId: "video-b", context: "after opening B")
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-b", context: "settled after opening B")

        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after reopening A")
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-a", context: "settled after reopening A")

        harness.open(videoB)
        try await harness.waitForAttachedSurface(videoId: "video-b", context: "after reopening B")
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-b", context: "settled after reopening B")
    }

    @Test("Opening video A, then B, then A keeps the watch webView attached when earlier video is playing", arguments: [false, true])
    func openBWhileAPlaying(popsOutOnNavigateAway: Bool) async throws {
        let harness = try WatchNavigationHarness(popsOutOnNavigateAway: popsOutOnNavigateAway)
        defer { harness.tearDown() }

        let videoA = MockYouTubeClient.makeVideo(videoId: "video-a")
        let videoB = MockYouTubeClient.makeVideo(videoId: "video-b")

        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after opening A")
        harness.player.playback.update(playbackSample("video-a"))

        harness.open(videoB)
        try await harness.waitForAttachedSurface(videoId: "video-b", context: "after opening B while A playing")
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-b", context: "settled after opening B while A playing")

        harness.player.playback.update(playbackSample("video-b"))
        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after reopening A while B playing")
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-a", context: "settled after reopening A while B playing")
    }

    @Test("Opening distinct videos sequentially keeps the watch webView attached")
    func openDistinctVideosSequentially() async throws {
        let harness = try WatchNavigationHarness(popsOutOnNavigateAway: false)
        defer { harness.tearDown() }

        for id in ["video-a", "video-b", "video-c", "video-d"] {
            harness.open(MockYouTubeClient.makeVideo(videoId: id))
            try await harness.waitForAttachedSurface(videoId: id, context: "after opening \(id)")
            await harness.settleLayout()
            harness.assertAttached(videoId: id, context: "settled after opening \(id)")
        }
    }

    @Test("Opening video A, navigating back to home, then opening A or B attaches the watch webView")
    func popBackThenOpen() async throws {
        let harness = try WatchNavigationHarness(popsOutOnNavigateAway: false)
        defer { harness.tearDown() }

        let videoA = MockYouTubeClient.makeVideo(videoId: "video-a")
        let videoB = MockYouTubeClient.makeVideo(videoId: "video-b")

        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after opening A")

        harness.store.navigationPath = NavigationPath()
        try await harness.waitUntil("path popped") { harness.store.navigationPath.isEmpty }
        await harness.settleLayout()

        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after reopening A from home")
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-a", context: "settled after reopening A from home")

        harness.store.navigationPath = NavigationPath()
        try await harness.waitUntil("path popped second time") { harness.store.navigationPath.isEmpty }
        await harness.settleLayout()

        harness.open(videoB)
        try await harness.waitForAttachedSurface(videoId: "video-b", context: "after opening B from home")
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-b", context: "settled after opening B from home")
    }

    @Test("Opening video A again while already watching A keeps the watch webView attached")
    func openSameVideoWhileWatching() async throws {
        let harness = try WatchNavigationHarness(popsOutOnNavigateAway: false)
        defer { harness.tearDown() }

        let videoA = MockYouTubeClient.makeVideo(videoId: "video-a")
        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "initial A")
        harness.player.playback.update(playbackSample("video-a"))

        harness.open(videoA)
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-a", context: "re-opened same A")

        harness.open(videoA, startAt: 25)
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-a", context: "re-opened same A with startAt")
    }

    @Test("Opening timestamped video A, then B, then A stays attached", arguments: [false, true])
    func openTimestampedSequence(popsOutOnNavigateAway: Bool) async throws {
        let harness = try WatchNavigationHarness(popsOutOnNavigateAway: popsOutOnNavigateAway)
        defer { harness.tearDown() }

        let videoA = MockYouTubeClient.makeVideo(videoId: "video-a")
        let videoB = MockYouTubeClient.makeVideo(videoId: "video-b")

        harness.open(videoA, startAt: 10)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after A@10")
        await harness.settleLayout()

        harness.open(videoB, startAt: 20)
        try await harness.waitForAttachedSurface(videoId: "video-b", context: "after B@20")
        await harness.settleLayout()

        harness.open(videoA, startAt: 30)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after A@30")
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-a", context: "settled after A@30")
    }

    @Test("Popping back from B to A then reopening A keeps the watch webView attached", arguments: [false, true])
    func popBackToAThenReopenA(popsOutOnNavigateAway: Bool) async throws {
        let harness = try WatchNavigationHarness(popsOutOnNavigateAway: popsOutOnNavigateAway)
        defer { harness.tearDown() }

        let videoA = MockYouTubeClient.makeVideo(videoId: "video-a")
        let videoB = MockYouTubeClient.makeVideo(videoId: "video-b")

        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after opening A")

        harness.open(videoB)
        try await harness.waitForAttachedSurface(videoId: "video-b", context: "after opening B")
        await harness.settleLayout()

        harness.store.navigationPath.removeLast()
        await harness.settleLayout()

        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after reopening A following pop")
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-a", context: "settled after reopening A following pop")
    }

    @Test("Dismantling an older watch surface does not detach the webView from the active surface")
    func dismantlingOlderSurfacePreservesActiveSurface() async throws {
        let harness = try WatchNavigationHarness(popsOutOnNavigateAway: false)
        defer { harness.tearDown() }

        let videoA = MockYouTubeClient.makeVideo(videoId: "video-a")
        let videoB = MockYouTubeClient.makeVideo(videoId: "video-b")

        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after opening A")

        let staleContainer = YouTubeWatchContainerView(frame: .zero)
        var staleCallbackRan = false
        staleContainer.onMoveToWindow = { staleCallbackRan = true }
        YouTubeWatchSurfaceView.dismantleNSView(staleContainer, coordinator: ())

        harness.open(videoB)
        try await harness.waitForAttachedSurface(videoId: "video-b", context: "after opening B")
        await harness.settleLayout()

        harness.window.contentView?.addSubview(staleContainer)
        defer { staleContainer.removeFromSuperview() }
        await harness.settleLayout()

        #expect(!staleCallbackRan)
        harness.assertAttached(videoId: "video-b", context: "after dismantled stale container moved to window")
    }

    @Test("Popping back to A while A is the current video reattaches the watch webView to A")
    func popBackReattachesWhenCurrentVideoMatches() async throws {
        let harness = try WatchNavigationHarness(popsOutOnNavigateAway: false)
        defer { harness.tearDown() }

        let videoA = MockYouTubeClient.makeVideo(videoId: "video-a")
        harness.open(videoA)
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after opening A")

        harness.store.navigationPath.append(YouTubeRoute.channel(channelId: "channel-1"))
        await harness.settleLayout()

        harness.store.navigationPath.removeLast()
        YouTubeWatchPlaybackLifecycle.presentSurface(
            video: videoA,
            player: harness.player,
            usesCookieFreeDataStore: true,
            data: .empty
        )
        try await harness.waitForAttachedSurface(videoId: "video-a", context: "after returning to A")
        await harness.settleLayout()
        harness.assertAttached(videoId: "video-a", context: "settled after returning to A")
    }
}

@MainActor
private final class WatchNavigationHarness {
    let webKit = WebKitManager.makeTestInstance()
    let auth: AuthService
    let accounts: AccountService
    let client = MockYouTubeClient()
    let store: YouTubeViewModelStore
    let controller = SharedSurfaceMockController()
    let player: YouTubePlayerService
    let window: NSWindow
    let host: NSHostingView<AnyView>

    init(popsOutOnNavigateAway: Bool) throws {
        self.auth = AuthService(webKitManager: self.webKit)
        self.accounts = AccountService(ytMusicClient: MockYTMusicClient(), authService: self.auth, webKitManager: self.webKit)
        self.store = YouTubeViewModelStore(client: self.client)
        self.player = YouTubePlayerService(
            webKitManager: self.webKit,
            playbackController: self.controller,
            shouldPopOutOnNavigateAway: { popsOutOnNavigateAway }
        )
        self.player.youtubeClient = self.client

        let root = YouTubeContentView(selection: .home, store: self.store)
            .environment(self.auth)
            .environment(self.accounts)
            .environment(self.player)
            .environment(self.webKit)
            .environment(\.navigationSwipeBackSuspended, true)
            .frame(width: 960, height: 640)

        self.host = NSHostingView(rootView: AnyView(root))
        self.window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        self.window.isReleasedWhenClosed = false
        self.window.alphaValue = 0.01
        self.window.contentView = self.host
        self.window.orderBack(nil)
        self.host.layoutSubtreeIfNeeded()
    }

    func open(_ video: YouTubeVideo, startAt: Double? = nil) {
        self.player.watchRequest = .init(video: video, startAt: startAt)
    }

    func waitForAttachedSurface(videoId: String, context: String) async throws {
        try await self.waitUntil(context) {
            self.player.currentVideo?.videoId == videoId
                && self.player.surfaceLocation == .inline
                && self.isAttachedToWindow()
        }
    }

    func settleLayout() async {
        for _ in 0 ..< 10 {
            self.host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(25))
        }
        self.host.layoutSubtreeIfNeeded()
    }

    func isAttachedToWindow() -> Bool {
        guard let webView = YouTubeWatchWebView.shared.webView else { return false }
        return webView.window === self.window
            && webView.superview != nil
            && webView.frame.width > 0
            && webView.frame.height > 0
    }

    func assertAttached(videoId: String, context: String) {
        let webView = YouTubeWatchWebView.shared.webView
        let info = "[\(context)] pathDepth=\(self.store.navigationPath.count) current=\(self.player.currentVideo?.videoId ?? "nil") activeInline=\(self.player.activeInlineVideoId ?? "nil") surface=\(self.player.surfaceLocation) wvExists=\(webView != nil) sameWin=\(webView?.window === self.window) winNil=\(webView?.window == nil) frame=\(webView?.frame ?? .zero)"
        #expect(self.player.currentVideo?.videoId == videoId, "\(info)")
        #expect(self.player.surfaceLocation == .inline, "\(info)")
        #expect(webView != nil, "\(info)")
        #expect(webView?.window === self.window, "\(info)")
        #expect((webView?.frame.width ?? 0) > 0 && (webView?.frame.height ?? 0) > 0, "\(info)")
    }

    func waitUntil(_ context: String, _ condition: @MainActor () -> Bool) async throws {
        for _ in 0 ..< 200 {
            self.host.layoutSubtreeIfNeeded()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(15))
        }
        let webView = YouTubeWatchWebView.shared.webView
        let info = "Timed out [\(context)] pathDepth=\(self.store.navigationPath.count) current=\(self.player.currentVideo?.videoId ?? "nil") activeInline=\(self.player.activeInlineVideoId ?? "nil") surface=\(self.player.surfaceLocation) wvExists=\(webView != nil) sameWin=\(webView?.window === self.window) frame=\(webView?.frame ?? .zero)"
        Issue.record("\(info)")
    }

    func tearDown() {
        #expect(!Self.containsSwipeTarget(in: self.host))
        self.player.stop()
        if !self.store.navigationPath.isEmpty {
            self.store.navigationPath = NavigationPath()
            self.host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            self.host.layoutSubtreeIfNeeded()
        }
        YouTubeWatchWebView.shared.tearDown()
        self.window.contentView = nil
        self.window.close()
    }

    private static func containsSwipeTarget(in view: NSView) -> Bool {
        if view is NavigationSwipeTargetView { return true }
        return view.subviews.contains { Self.containsSwipeTarget(in: $0) }
    }
}

@MainActor
private final class SharedSurfaceMockController: YouTubeWatchPlaybackControlling {
    private let inner = MockYouTubeWatchPlaybackController()

    func prepare(webKitManager: WebKitManager, playerService: YouTubePlayerService, usesCookieFreeDataStore: Bool) {
        self.inner.prepare(
            webKitManager: webKitManager,
            playerService: playerService,
            usesCookieFreeDataStore: usesCookieFreeDataStore
        )
        YouTubeWatchWebView.shared.getWebView(
            webKitManager: webKitManager,
            playerService: playerService,
            usesCookieFreeDataStore: true
        )
    }

    func load(videoId: String, resumeAt seconds: Double?) { self.inner.load(videoId: videoId, resumeAt: seconds) }
    func cancelPendingLoad() -> Bool { self.inner.cancelPendingLoad() }
    func play() { self.inner.play() }
    func pause() { self.inner.pause() }
    func seek(to time: Double) { self.inner.seek(to: time) }
    func seekWithRecovery(to seconds: Double, videoId: String) { self.inner.seekWithRecovery(to: seconds, videoId: videoId) }
    func cancelPendingRecoverySeek() { self.inner.cancelPendingRecoverySeek() }
    func setVolume(_ volume: Double) { self.inner.setVolume(volume) }
    func setPlaybackRate(_ rate: Double) { self.inner.setPlaybackRate(rate) }
    func showAirPlayPicker(at screenPoint: CGPoint?) { self.inner.showAirPlayPicker(at: screenPoint) }
    func mediaOptions() async -> YouTubeMediaOptions { await self.inner.mediaOptions() }
    func setCaptionTrack(languageCode: String?) { self.inner.setCaptionTrack(languageCode: languageCode) }
    func setQualityLevel(_ level: String) { self.inner.setQualityLevel(level) }
    func setAudioTrack(id: String) { self.inner.setAudioTrack(id: id) }
    func storyboardSpec(expectedVideoId: String?) async -> String? { await self.inner.storyboardSpec(expectedVideoId: expectedVideoId) }

    func tearDown() {
        self.inner.tearDown()
        YouTubeWatchWebView.shared.tearDown()
    }
}
