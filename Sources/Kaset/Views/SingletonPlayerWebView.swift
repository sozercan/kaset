import AppKit
import WebKit

@MainActor
final class SingletonPlayerWebView: NSObject, MusicWebPlaying {
    enum DisplayMode {
        case hidden
        case miniPlayer
        case video
    }

    private struct DeferredAirPlayPicker {
        let load: MusicWebLoad?
        let screenPoint: CGPoint?
        let wasAirPlayConnected: Bool
    }

    static let shared = SingletonPlayerWebView()
    static let bridgeName = "singletonPlayer"

    var routerFallbackDelay: Duration = .seconds(15)
    var loadRequest: (WKWebView, URLRequest) -> Void = { $0.load($1) }
    private(set) var webView: WKWebView?
    private(set) var displayMode: DisplayMode = .hidden
    private weak var webKitManager: WebKitManager?
    private weak var player: PlayerService?
    private weak var container: NSView?
    private var usesCookieFreeDataStore = false
    private var activeLoad: MusicWebLoad?
    private var isDocumentLive = false
    private var isNavigating = false
    private var useNextPrev = SettingsManager.shared.mediaControlStyle == .nextPreviousTrack
    private var audioQuality = SettingsManager.shared.playbackAudioQuality
    private var fallbackTask: Task<Void, Never>?
    private var displayTask: Task<Void, Never>?
    private let isApplicationHidden: () -> Bool
    private var deferredAirPlayPicker: DeferredAirPlayPicker?

    init(webView: WKWebView? = nil, isApplicationHidden: @escaping () -> Bool = { NSApp?.isHidden ?? false }) {
        self.webView = webView
        self.isApplicationHidden = isApplicationHidden
        super.init()
        let notifications = [NSApplication.didUnhideNotification, NSWindow.didDeminiaturizeNotification]
        for name in notifications {
            NotificationCenter.default.addObserver(self, selector: #selector(self.restoreDeferredAirPlayPicker), name: name, object: nil)
        }
    }

    private var preferences: MusicPageScript.Preferences {
        .init(volume: self.player?.volume ?? 1, useNextPrev: self.useNextPrev, audioQuality: self.audioQuality)
    }

    func bind(player: PlayerService, webKitManager: WebKitManager) {
        self.player = player
        self.webKitManager = webKitManager
    }

    private func getWebView() -> WKWebView? {
        guard let player, let webKitManager else { return nil }
        let usesCookieFreeDataStore = player.session.usesCookieFreeDataStore
        if let webView, self.usesCookieFreeDataStore == usesCookieFreeDataStore {
            return webView
        }
        let previousContainer = self.container
        let previousMode = self.displayMode
        self.tearDown()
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
            self.updateDisplayMode(previousMode)
        }
        if player.binding == .idle, !UITestConfig.isRunningUnitTests {
            self.navigate(webView, to: nil)
        }
        return webView
    }

    func ensureInHierarchy(container: NSView) {
        guard let webView = self.getWebView() else { return }
        self.container = container
        self.webKitManager?.extensionHostWebViewDidBecomeActive(webView)
        if webView.superview !== container {
            webView.removeFromSuperview()
            container.addSubview(webView)
        }
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
    }

    func tearDown() {
        self.deferredAirPlayPicker = nil
        self.player?.isAirPlayConnected = false
        self.fallbackTask?.cancel()
        self.displayTask?.cancel()
        self.activeLoad = nil
        self.isDocumentLive = false
        self.isNavigating = false
        self.displayMode = .hidden
        guard let webView else { return }
        webView.evaluateJavaScript(MusicPageScript.tearDown, completionHandler: nil)
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.navigationDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.bridgeName)
        webView.removeFromSuperview()
        self.webKitManager?.unregisterExtensionHostWebView(role: .musicPlayer)
        self.webView = nil
        self.container = nil
    }

    func rebuildForAuthDataStoreChange(usesCookieFreeDataStore: Bool) {
        guard self.webView != nil, self.usesCookieFreeDataStore != usesCookieFreeDataStore else { return }
        _ = self.getWebView()
    }

    func load(_ load: MusicWebLoad) {
        self.deferredAirPlayPicker = nil
        guard let webView = self.getWebView() else { return }
        self.activeLoad = load
        self.fallbackTask?.cancel()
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
        if let picker = self.deferredAirPlayPicker, picker.load != self.player?.binding.load {
            self.deferredAirPlayPicker = nil
        }
        self.evaluate(MusicPageScript.play)
    }

    func pause() {
        self.evaluate(MusicPageScript.pause)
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

    private var shouldDeferAirPlayPicker: Bool {
        self.isApplicationHidden() || self.webView?.window?.isMiniaturized == true
    }

    func showAirPlayPicker(at screenPoint: CGPoint?) {
        self.deferredAirPlayPicker = nil
        guard let webView else { return }
        if self.shouldDeferAirPlayPicker {
            self.deferredAirPlayPicker = DeferredAirPlayPicker(
                load: self.player?.binding.load,
                screenPoint: screenPoint,
                wasAirPlayConnected: self.player?.isAirPlayConnected == true
            )
            return
        }
        var pickerPoint = screenPoint
        if let screenPoint, let window = webView.window,
           window.identifier == NSUserInterfaceItemIdentifier(AccessibilityID.MiniPlayer.container),
           !window.frame.contains(screenPoint)
        {
            pickerPoint = window.contentView?.screenCenter
        }
        AirPlayPickerAnchor.preparePicker(in: webView, at: pickerPoint)
        self.evaluate(MusicPageScript.showAirPlayPicker)
    }

    @objc private func restoreDeferredAirPlayPicker(_ notification: Notification) {
        if notification.name == NSWindow.didDeminiaturizeNotification {
            guard let window = notification.object as? NSWindow, window === self.webView?.window else { return }
        }
        guard let picker = self.deferredAirPlayPicker else { return }
        let load = self.player?.binding.load
        let connectedAfterRequest = !picker.wasAirPlayConnected && self.player?.isAirPlayConnected == true
        if load?.token != picker.load?.token || load?.videoId != picker.load?.videoId || connectedAfterRequest {
            self.deferredAirPlayPicker = nil
        } else if !self.shouldDeferAirPlayPicker {
            self.showAirPlayPicker(at: picker.screenPoint)
        }
    }

    private func navigate(_ webView: WKWebView, to load: MusicWebLoad?) {
        self.fallbackTask?.cancel()
        webView.evaluateJavaScript(MusicPageScript.pause, completionHandler: nil)
        self.installUserScripts(on: webView)
        self.isDocumentLive = false
        self.isNavigating = true
        self.loadRequest(webView, URLRequest(url: load.map { Self.watchURL(videoId: $0.videoId) } ?? Self.homeURL))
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
        self.isNavigating = WebPlaybackDocumentGeneration.isTrustedIntermediaryURL(webView.url)
        self.isDocumentLive = Self.isMusicURL(webView.url)
        self.webKitManager?.extensionHostWebViewDidFinishNavigation(webView)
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
        self.player?.webAirPlayChanged(isConnected: false)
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
