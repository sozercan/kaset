import AppKit
import WebKit

@MainActor
final class SingletonPlayerWebView: NSObject, MusicWebPlaying {
    enum DisplayMode {
        case hidden
        case miniPlayer
        case video
    }

    static let shared = SingletonPlayerWebView()
    static let bridgeName = "singletonPlayer"

    var routerFallbackDelay: Duration = .seconds(15)
    private(set) var webView: WKWebView?
    private(set) var displayMode: DisplayMode = .hidden
    private weak var webKitManager: WebKitManager?
    private weak var player: PlayerService?
    private weak var container: NSView?
    private var usesCookieFreeDataStore = false
    private var activeLoad: MusicWebLoad?
    private var isDocumentLive = false
    private var isNavigating = false
    private var lyricsRanges: String?
    private var useNextPrev = SettingsManager.shared.mediaControlStyle == .nextPreviousTrack
    private var audioQuality = SettingsManager.shared.playbackAudioQuality
    private var fallbackTask: Task<Void, Never>?
    private var displayTask: Task<Void, Never>?

    init(webView: WKWebView? = nil) {
        self.webView = webView
    }

    private var preferences: MusicPageScript.Preferences {
        .init(volume: self.player?.volume ?? 1, useNextPrev: self.useNextPrev, audioQuality: self.audioQuality)
    }

    func getWebView(
        webKitManager: WebKitManager,
        playerService: PlayerService,
        usesCookieFreeDataStore: Bool = false
    ) -> WKWebView {
        self.player = playerService
        if let webView, self.usesCookieFreeDataStore == usesCookieFreeDataStore {
            return webView
        }
        let previousContainer = self.container
        self.tearDown()
        self.webKitManager = webKitManager
        self.usesCookieFreeDataStore = usesCookieFreeDataStore
        let configuration = webKitManager.createWebViewConfiguration(
            websiteDataStore: usesCookieFreeDataStore ? .nonPersistent() : nil
        )
        configuration.userContentController.add(self, name: Self.bridgeName)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.customUserAgent = WebKitManager.userAgent
        webKitManager.registerExtensionHostWebView(webView, role: .musicPlayer)
        #if DEBUG
            webView.isInspectable = true
        #endif
        self.webView = webView
        if let previousContainer {
            self.ensureInHierarchy(container: previousContainer)
        }
        if case let .loading(load) = playerService.binding {
            self.load(load)
        } else if playerService.binding == .idle, !UITestConfig.isRunningUnitTests {
            self.navigate(webView, to: nil)
        }
        return webView
    }

    func ensureInHierarchy(container: NSView) {
        guard let webView else { return }
        self.container = container
        self.webKitManager?.extensionHostWebViewDidBecomeActive(webView)
        guard webView.superview !== container else { return }
        webView.removeFromSuperview()
        container.addSubview(webView)
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
    }

    func tearDown() {
        self.player?.isAirPlayConnected = false
        self.fallbackTask?.cancel()
        self.displayTask?.cancel()
        self.activeLoad = nil
        self.isDocumentLive = false
        self.isNavigating = false
        self.displayMode = .hidden
        guard let webView else { return }
        webView.evaluateJavaScript(MusicPageScript.tearDown, completionHandler: nil)
        webView.navigationDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.bridgeName)
        webView.removeFromSuperview()
        self.webKitManager?.unregisterExtensionHostWebView(role: .musicPlayer)
        self.webView = nil
        self.container = nil
    }

    func rebuildForAuthDataStoreChange(usesCookieFreeDataStore: Bool) {
        guard self.usesCookieFreeDataStore != usesCookieFreeDataStore else { return }
        guard let webKitManager, let player, self.webView != nil else {
            self.usesCookieFreeDataStore = usesCookieFreeDataStore
            return
        }
        let container = self.container
        _ = self.getWebView(webKitManager: webKitManager, playerService: player, usesCookieFreeDataStore: usesCookieFreeDataStore)
        if let container {
            self.ensureInHierarchy(container: container)
        }
    }

    func load(_ load: MusicWebLoad) {
        self.activeLoad = load
        self.fallbackTask?.cancel()
        guard let webView else { return }
        guard self.isDocumentLive, Self.isMusicURL(webView.url) else {
            self.navigate(webView, to: load)
            return
        }
        webView.evaluateJavaScript(MusicRouterScript.navigate(to: load)) { [weak self] result, _ in
            guard let self, self.activeLoad?.token == load.token, self.webView === webView else { return }
            if result as? Bool == true {
                self.scheduleRouterFallback(for: load)
            } else {
                self.navigate(webView, to: load)
            }
        }
    }

    func play() {
        self.evaluate(MusicPageScript.play)
    }

    func pause() {
        self.evaluate(MusicPageScript.pause)
    }

    func playPause() {
        self.evaluate(MusicPageScript.click("playPause"))
    }

    func next() {
        self.evaluate(MusicPageScript.click("next"))
    }

    func previous() {
        self.evaluate(MusicPageScript.click("previous"))
    }

    func seek(to time: TimeInterval) {
        self.evaluate(MusicPageScript.seek(to: time))
    }

    func setVolume(_ volume: Double) {
        self.evaluate(MusicPageScript.setVolume(volume))
    }

    func injectNext(videoId: String, after sourceVideoId: String) {
        self.evaluate(MusicQueueInjectionScript.inject(videoId: videoId, after: sourceVideoId))
    }

    func showAirPlayPicker(at screenPoint: CGPoint?) {
        guard let webView else { return }
        AirPlayPickerAnchor.preparePicker(in: webView, at: screenPoint)
        self.evaluate(MusicPageScript.showAirPlayPicker)
    }

    private func navigate(_ webView: WKWebView, to load: MusicWebLoad?) {
        self.fallbackTask?.cancel()
        webView.evaluateJavaScript(MusicPageScript.pause, completionHandler: nil)
        self.installUserScripts(on: webView)
        self.isDocumentLive = false
        self.isNavigating = true
        webView.load(URLRequest(url: load.map { Self.watchURL(videoId: $0.videoId) } ?? Self.homeURL))
    }

    private func scheduleRouterFallback(for load: MusicWebLoad) {
        self.fallbackTask = Task { [weak self, delay = self.routerFallbackDelay] in
            try? await Task.sleep(for: delay)
            while !Task.isCancelled, self?.player?.webSync.isAdProgressing == true {
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled, let self, let webView = self.webView,
                  case let .loading(current) = self.player?.binding, current.token == load.token
            else { return }
            self.navigate(webView, to: load)
        }
    }

    private func installUserScripts(on webView: WKWebView) {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        let bootstrap = MusicPageScript.bootstrap(load: self.player?.binding.load, preferences: self.preferences)
        let startScripts = [bootstrap, WebPlaybackAudioOutput.script, MusicMediaSessionScript.wrapper]
        let endScripts = [MusicMediaSessionScript.override, MusicMediaSessionScript.audioQuality, MusicObserverScript.source]
        for source in startScripts {
            controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        for source in endScripts {
            controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
    }

    private func evaluate(_ script: String) {
        self.webView?.evaluateJavaScript(script, completionHandler: nil)
    }

    private func documentDidFinish(_ webView: WKWebView) {
        self.isNavigating = false
        self.isDocumentLive = Self.isMusicURL(webView.url)
        self.webKitManager?.extensionHostWebViewDidFinishNavigation(webView)
        self.applyLyricsPoll()
        if self.displayMode == .video {
            self.evaluate(MusicVideoModeScript.enable)
        }
    }

    private func documentDidFail(_ webView: WKWebView, error: Error) {
        guard !WebPlaybackNavigationFailure.isRetryableCancellation(error) else { return }
        self.isNavigating = false
        self.webKitManager?.extensionHostWebViewDidFailNavigation(webView)
        self.player?.webSync.navigationFailed()
    }

    static func isMusicURL(_ url: URL?) -> Bool {
        url?.scheme?.lowercased() == "https" && url?.host?.lowercased() == "music.youtube.com"
    }

    static let homeURL = URL(string: "https://music.youtube.com/") ?? URL(fileURLWithPath: "/")

    static func watchURL(videoId: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "music.youtube.com"
        components.path = "/watch"
        components.queryItems = [URLQueryItem(name: "v", value: videoId)]
        return components.url ?? self.homeURL
    }
}

extension SingletonPlayerWebView {
    func startLyricsPoll(lineRanges: [[String: Int]]) {
        let ranges = JSON.array(lineRanges.map { range in .object(range.mapValues { .number(Double($0)) }) })
        self.lyricsRanges = MusicPageScript.literal(ranges)
        self.applyLyricsPoll()
    }

    func stopLyricsPoll() {
        self.lyricsRanges = nil
        self.applyLyricsPoll()
    }

    func setMediaControlStyle(useNextPrev: Bool) {
        self.useNextPrev = useNextPrev
        self.applyPreferences()
    }

    func setPlaybackAudioQuality(_ quality: SettingsManager.PlaybackAudioQuality) {
        self.audioQuality = quality
        self.applyPreferences()
    }

    func reassertMediaControlOverride() {
        guard self.useNextPrev else { return }
        self.evaluate("window.__kasetRefreshMediaControlStyle?.();")
    }

    func updateDisplayMode(_ mode: DisplayMode) {
        guard let webView, self.displayMode != mode else { return }
        self.displayMode = mode
        self.displayTask?.cancel()
        switch mode {
        case .hidden:
            webView.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
            self.evaluate(MusicVideoModeScript.disable)
        case .miniPlayer:
            webView.frame = CGRect(x: 0, y: 0, width: 160, height: 90)
            self.evaluate(MusicVideoModeScript.disable)
        case .video:
            self.displayTask = Task { [weak self] in
                await self?.enterVideoMode()
            }
        }
    }

    func refreshVideoModeCSS() {
        guard self.displayMode == .video, let frame = self.webView?.superview?.frame ?? self.webView?.frame,
              frame.width > 0, frame.height > 0
        else { return }
        self.evaluate(MusicVideoModeScript.refresh)
    }

    private func enterVideoMode() async {
        for _ in 0 ..< 20 where (self.webView?.superview?.bounds.isEmpty ?? true) && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard !Task.isCancelled, let webView, self.displayMode == .video else { return }
        if let superview = webView.superview {
            webView.frame = superview.bounds
            webView.autoresizingMask = [.width, .height]
        }
        self.evaluate(MusicVideoModeScript.enable)
    }

    private func applyPreferences() {
        guard let webView else { return }
        self.installUserScripts(on: webView)
        self.evaluate(MusicPageScript.preferences(self.preferences))
    }

    private func applyLyricsPoll() {
        self.evaluate(self.lyricsRanges.map { "window.__kaset?.startLyrics(\($0));" } ?? "window.__kaset?.stopLyrics();")
    }
}

extension SingletonPlayerWebView: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard navigationAction.targetFrame?.isMainFrame == true else {
            decisionHandler(.allow)
            return
        }
        let url = navigationAction.request.url
        let isOwnNavigation = self.isNavigating
            && (Self.isMusicURL(url) || WebPlaybackDocumentGeneration.isTrustedIntermediaryURL(url))
        guard isOwnNavigation || WebPlaybackDocumentGeneration.isFragmentOnlyNavigation(from: webView.url, to: url) else {
            decisionHandler(.cancel)
            return
        }
        self.webKitManager?.extensionHostWebViewWillNavigate(webView, to: url)
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation _: WKNavigation?) {
        self.webKitManager?.extensionHostWebViewDidStartNavigation(webView)
    }

    func webView(_: WKWebView, didCommit _: WKNavigation?) {
        self.player?.isAirPlayConnected = false
    }

    func webView(_ webView: WKWebView, didFinish _: WKNavigation?) {
        self.documentDidFinish(webView)
    }

    func webView(_ webView: WKWebView, didFail _: WKNavigation?, withError error: Error) {
        self.documentDidFail(webView, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation _: WKNavigation?, withError error: Error) {
        self.documentDidFail(webView, error: error)
    }

    func webViewWebContentProcessDidTerminate(_: WKWebView) {
        self.isDocumentLive = false
        self.isNavigating = false
        self.player?.webSync.contentProcessTerminated()
    }
}

extension SingletonPlayerWebView: WKScriptMessageHandler {
    func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
        let origin = message.frameInfo.securityOrigin
        guard message.webView === self.webView, message.frameInfo.isMainFrame,
              origin.protocol == "https", origin.host == "music.youtube.com",
              let event = MusicBridgeEvent(JSON(any: message.body))
        else { return }
        self.player?.webSync.handle(event)
    }
}
