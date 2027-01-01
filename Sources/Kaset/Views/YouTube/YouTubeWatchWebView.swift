import SwiftUI
import WebKit

@MainActor
final class YouTubeWatchWebView {
    static let shared = YouTubeWatchWebView()

    private(set) var webView: WKWebView?
    private(set) var coordinator: YouTubeWatchCoordinator?
    private weak var webKitManager: WebKitManager?
    private weak var container: NSView?
    private var signInWindow: YouTubeSignInWindow?
    private var isCookieFree = false
    private let logger = DiagnosticsLogger.player

    static func makeTestInstance(webView: WKWebView? = nil) -> YouTubeWatchWebView {
        let instance = YouTubeWatchWebView()
        instance.webView = webView
        return instance
    }

    @discardableResult
    func getWebView(
        webKitManager: WebKitManager,
        playerService: YouTubePlayerService,
        usesCookieFreeDataStore: Bool = false
    ) -> WKWebView {
        if let webView, self.coordinator != nil, self.isCookieFree == usesCookieFreeDataStore {
            return webView
        }
        let previousContainer = self.container
        self.tearDown()
        self.logger.info("Creating YouTube watch WebView")
        let coordinator = YouTubeWatchCoordinator(playerService: playerService, webKitManager: webKitManager)
        coordinator.onSignInPageChange = { [weak self, weak playerService] isShown in
            if isShown {
                self?.showSignInWindow { playerService?.pause() }
            } else {
                self?.closeSignInWindow()
            }
        }
        let configuration = webKitManager.createWebViewConfiguration(
            websiteDataStore: usesCookieFreeDataStore ? .nonPersistent() : nil
        )
        configuration.userContentController.add(coordinator, name: "youtubePlayer")
        let webView = ScrollForwardingWebView(frame: .zero, configuration: configuration)
        coordinator.installScripts(on: webView)
        webView.navigationDelegate = coordinator
        webView.customUserAgent = WebKitManager.userAgent
        webView.underPageBackgroundColor = .black
        #if DEBUG
            webView.isInspectable = true
        #endif
        webKitManager.registerExtensionHostWebView(webView, role: .youtubeWatch)
        self.isCookieFree = usesCookieFreeDataStore
        self.webKitManager = webKitManager
        self.coordinator = coordinator
        self.webView = webView
        if let previousContainer {
            self.ensureInHierarchy(container: previousContainer)
        }
        return webView
    }

    func showSignInWindow(onCancel: @escaping @MainActor () -> Void) {
        guard self.signInWindow == nil, let webView else { return }
        self.logger.info("Showing Google sign-in in its own window")
        self.signInWindow = YouTubeSignInWindow(page: webView) { [weak self] in
            self?.closeSignInWindow()
            onCancel()
        }
    }

    func closeSignInWindow() {
        guard let signInWindow else { return }
        self.webView?.isHidden = true
        self.signInWindow = nil
        signInWindow.dismiss()
        if let container {
            self.ensureInHierarchy(container: container)
        }
    }

    func ensureInHierarchy(container: NSView, expectedVideoId: String? = nil, selectedVideoId: String? = nil) {
        guard self.signInWindow == nil else {
            if expectedVideoId == nil || expectedVideoId == selectedVideoId,
               self.container?.window == nil || container.window != nil
            {
                self.container = container
            }
            return
        }
        guard let webView,
              YouTubeWatchSurfaceAttachment.claim(
                  surface: webView,
                  in: container,
                  expectedVideoId: expectedVideoId,
                  currentVideoId: selectedVideoId
              )
        else { return }
        self.container = container
        self.webKitManager?.extensionHostWebViewDidBecomeActive(webView)
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
    }

    private func evaluate(_ script: String) {
        self.webView?.evaluateJavaScript(script, completionHandler: nil)
    }

    private func evaluateString(_ script: String) async -> String? {
        guard let webView else { return nil }
        return await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(script) { result, _ in
                continuation.resume(returning: result as? String)
            }
        }
    }
}

extension YouTubeWatchWebView: YouTubeWatchPlaybackControlling {
    func prepare(webKitManager: WebKitManager, playerService: YouTubePlayerService, usesCookieFreeDataStore: Bool) {
        self.getWebView(webKitManager: webKitManager, playerService: playerService, usesCookieFreeDataStore: usesCookieFreeDataStore)
    }

    func load(videoId: String, resumeAt seconds: Double?) {
        guard let webView, let coordinator else {
            self.logger.error("YouTube watch load called but webView is nil")
            return
        }
        coordinator.load(videoId: videoId, resumeAt: seconds, in: webView)
    }

    func cancelPendingLoad() -> Bool {
        guard let webView, let coordinator else { return false }
        return coordinator.cancelLoad(in: webView)
    }

    func play() {
        self.evaluate(YouTubeWatchCommandScripts.play)
    }

    func pause() {
        self.evaluate(YouTubeWatchCommandScripts.pause)
    }

    func seek(to time: Double) {
        guard time.isFinite, time >= 0 else { return }
        self.evaluate(YouTubeWatchCommandScripts.seek(to: time))
    }

    func seekWithRecovery(to seconds: Double, videoId: String) {
        guard let webView, let coordinator, let token = coordinator.document?.token else { return }
        coordinator.setPendingSeek(seconds, in: webView)
        self.evaluate(YouTubeWatchCommandScripts.recoverySeek(token: token, target: seconds, videoId: videoId))
    }

    func cancelPendingRecoverySeek() {
        if let webView, let coordinator {
            coordinator.setPendingSeek(nil, in: webView)
        }
        self.evaluate(YouTubeWatchCommandScripts.cancelSeek)
    }

    func setVolume(_ volume: Double) {
        self.evaluate(YouTubeWatchCommandScripts.volume(volume))
    }

    func setPlaybackRate(_ rate: Double) {
        self.evaluate(YouTubeWatchScripts.playbackRate(rate))
    }

    func showAirPlayPicker(at screenPoint: CGPoint?) {
        guard let webView else { return }
        AirPlayPickerAnchor.preparePicker(in: webView, at: screenPoint)
        self.evaluate(YouTubeWatchCommandScripts.showAirPlayPicker)
    }

    func mediaOptions() async -> YouTubeMediaOptions {
        guard let result = await self.evaluateString(YouTubeWatchCommandScripts.mediaOptions),
              let json = try? JSON(data: Data(result.utf8))
        else { return YouTubeMediaOptions() }
        return YouTubeMediaOptions(json: json)
    }

    func setCaptionTrack(languageCode: String?) {
        self.evaluate(YouTubeWatchCommandScripts.captionTrack(languageCode))
    }

    func setQualityLevel(_ level: String) {
        self.evaluate(YouTubeWatchCommandScripts.quality(level))
    }

    func setAudioTrack(id: String) {
        self.evaluate(YouTubeWatchCommandScripts.audioTrack(id))
    }

    func storyboardSpec(expectedVideoId: String?) async -> String? {
        let spec = await self.evaluateString(YouTubeWatchCommandScripts.storyboardSpec(expectedVideoId: expectedVideoId))
        return spec?.isEmpty == false ? spec : nil
    }

    func tearDown() {
        guard let webView else { return }
        self.logger.info("Tearing down YouTube watch WebView")
        self.closeSignInWindow()
        webView.evaluateJavaScript(YouTubeWatchCommandScripts.stop, completionHandler: nil)
        webView.pauseAllMediaPlayback(completionHandler: nil)
        if let blank = URL(string: "about:blank") {
            webView.load(URLRequest(url: blank))
        }
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "youtubePlayer")
        webView.navigationDelegate = nil
        webView.removeFromSuperview()
        self.webKitManager?.unregisterExtensionHostWebView(role: .youtubeWatch)
        self.webView = nil
        self.coordinator = nil
        self.container = nil
    }
}
