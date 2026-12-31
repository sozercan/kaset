import WebKit

@MainActor
final class YouTubeWatchCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private typealias Helpers = WebPlaybackDocumentGeneration

    let playerService: YouTubePlayerService
    var onSignInPageChange: (@MainActor (Bool) -> Void)?
    private(set) var document: YouTubeWatchDocument?
    private var navigation: WKNavigation?
    private weak var webKitManager: WebKitManager?
    private let logger = DiagnosticsLogger.player

    init(playerService: YouTubePlayerService, webKitManager: WebKitManager?) {
        self.playerService = playerService
        self.webKitManager = webKitManager
    }

    func load(videoId: String, resumeAt seconds: Double?, in webView: WKWebView) {
        self.onSignInPageChange?(false)
        self.logger.info("Loading YouTube video: \(videoId)")
        let document = YouTubeWatchDocument(videoId: videoId, pendingSeek: seconds)
        self.document = document
        self.installScripts(on: webView)
        webView.evaluateJavaScript(Helpers.mediaSuppressionScript, completionHandler: nil)
        guard let url = document.url, let navigation = webView.load(URLRequest(url: url)) else {
            self.fail(webView)
            return
        }
        self.navigation = navigation
    }

    func cancelLoad(in webView: WKWebView) -> Bool {
        guard self.document?.isLoading == true else {
            webView.stopLoading()
            return false
        }
        self.discard(webView)
        return true
    }

    func setPendingSeek(_ seconds: Double?, in webView: WKWebView) {
        guard self.document != nil else { return }
        self.document?.pendingSeek = seconds
        if self.document?.isLoading == true {
            self.installScripts(on: webView)
        }
    }

    func installScripts(on webView: WKWebView) {
        let seek = self.document?.isLoading == true ? self.document?.pendingSeek : nil
        let scripts: [(String, WKUserScriptInjectionTime)] = [
            (YouTubeWatchScripts.bootstrap(volume: self.playerService.volume, seek: seek, seekVideoId: self.document?.videoId), .atDocumentStart),
            (YouTubeWatchScripts.playbackRate(self.playerService.playbackRate), .atDocumentStart),
            (YouTubeWatchScripts.blackout, .atDocumentStart),
            (YouTubeWatchScripts.fullscreenRedirect, .atDocumentStart),
            (YouTubeWatchObserverScript.source, .atDocumentEnd),
            (YouTubeWatchScripts.extraction, .atDocumentEnd),
        ]
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        for (source, injectionTime) in scripts {
            controller.addUserScript(WKUserScript(source: source, injectionTime: injectionTime, forMainFrameOnly: true))
        }
        controller.addUserScript(LoginPasskeySuppression.makeUserScript())
    }

    private func discard(_ webView: WKWebView) {
        if self.document?.stage == .intermediary {
            webView.evaluateJavaScript(YouTubeWatchScripts.blackout, completionHandler: nil)
        }
        self.document = nil
        self.navigation = nil
        webView.stopLoading()
        webView.evaluateJavaScript(Helpers.mediaSuppressionScript, completionHandler: nil)
        webView.pauseAllMediaPlayback(completionHandler: nil)
        self.installScripts(on: webView)
        self.onSignInPageChange?(false)
    }

    private func fail(_ webView: WKWebView) {
        self.discard(webView)
        self.playerService.playback.deferReload()
    }

    func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = JSON(any: message.body)
        guard message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.protocol == "https",
              message.frameInfo.securityOrigin.host == YouTubeWatchDocument.host,
              message.webView?.navigationDelegate === self,
              self.document?.accepts(messageToken: body["documentGeneration"].double) == true
        else { return }
        let playback = self.playerService.playback
        switch body["type"].string {
        case "STATE_UPDATE":
            playback.update(YouTubePlaybackUpdate(json: body))
        case "VIDEO_ENDED" where body["isAd"].bool != true:
            let videoId = body["videoId"].string.flatMap { $0.isEmpty ? nil : $0 }
            playback.end(videoId: videoId, eventIssuedAt: body["eventIssuedAtMilliseconds"].double)
        case "SEEK_RESULT":
            guard let videoId = body["videoId"].string, let target = body["target"].double else { return }
            if self.document?.pendingSeek == target {
                self.document?.pendingSeek = nil
            }
            playback.seekSettled(videoId: videoId, target: target)
        case "TOGGLE_FULLSCREEN":
            YouTubeVideoWindowController.shared.toggleFullView(for: self.playerService)
        default:
            return
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        let url = action.request.url
        let policy: YouTubeWatchDocument.Policy = if action.targetFrame?.isMainFrame != true {
            .allow
        } else if Helpers.isInternalBlankNavigation(url) {
            .cancel
        } else if Helpers.isFragmentOnlyNavigation(from: webView.url, to: url) {
            .allow
        } else {
            self.document?.policy(for: action.request, currentURL: webView.url) ?? .cancel
        }
        switch policy {
        case .allow:
            if action.targetFrame?.isMainFrame == true {
                self.webKitManager?.extensionHostWebViewWillNavigate(webView, to: url)
            }
            decisionHandler(.allow)
        case .cancel:
            decisionHandler(.cancel)
        case let .rebind(request):
            decisionHandler(.cancel)
            self.navigation = nil
            let token = self.document?.token
            Task { @MainActor in
                guard self.document?.token == token, self.document?.isLoading == true else { return }
                self.navigation = webView.load(request)
            }
        }
    }

    func webView(
        _: WKWebView,
        decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        guard response.isForMainFrame else {
            decisionHandler(.allow)
            return
        }
        decisionHandler(self.document?.validate(response.response) == true ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
        if navigation !== self.navigation, self.document?.adopts(url: webView.url) == true {
            self.navigation = navigation
        }
        if self.isActive(navigation), self.document?.stage == .intermediary {
            self.playerService.playback.interstitialChanged(isShown: false)
        }
        self.webKitManager?.extensionHostWebViewDidStartNavigation(webView)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation?) {
        guard self.isActive(navigation) else {
            if Helpers.generation(from: webView.url) != self.document?.token {
                webView.evaluateJavaScript(Helpers.mediaSuppressionScript, completionHandler: nil)
            }
            return
        }
        self.document?.commit(url: webView.url)
        if !Helpers.isSignInURL(webView.url) {
            self.onSignInPageChange?(false)
        }
        webView.isHidden = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        guard self.isActive(navigation), let stage = self.document?.stage else {
            self.webKitManager?.extensionHostWebViewDidFailNavigation(webView)
            return
        }
        switch stage {
        case .committed:
            self.document?.stage = .finished
            self.navigation = nil
            self.webKitManager?.extensionHostWebViewDidFinishNavigation(webView)
            let script = YouTubeWatchCommandScripts.volume(self.playerService.volume)
                + YouTubeWatchScripts.playbackRate(self.playerService.playbackRate)
                + "window.__kasetExtractVideo?.();"
            webView.evaluateJavaScript(script, completionHandler: nil)
        case .intermediary:
            self.webKitManager?.extensionHostWebViewDidFinishNavigation(webView)
            let interactive = Helpers.isInteractiveInterstitial(webView.url)
            let needsWindow = Helpers.isSignInURL(webView.url)
            webView.evaluateJavaScript(YouTubeWatchScripts.revealInterstitial) { [weak self] _, error in
                guard let self, error == nil, self.isActive(navigation), self.document?.stage == .intermediary else { return }
                if interactive {
                    self.playerService.playback.interstitialChanged(isShown: true)
                }
                self.onSignInPageChange?(needsWindow)
            }
        case .requested, .validated, .finished:
            self.webKitManager?.extensionHostWebViewDidFailNavigation(webView)
            self.fail(webView)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError _: Error) {
        self.handleFailure(navigation, webView: webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError _: Error) {
        self.handleFailure(navigation, webView: webView)
    }

    func webViewWebContentProcessDidTerminate(_: WKWebView) {
        self.logger.error("YouTube watch WebView content process terminated, recovering")
        self.document = nil
        self.navigation = nil
        self.onSignInPageChange?(false)
        self.playerService.playback.recoverAfterProcessTermination()
    }

    private func isActive(_ navigation: WKNavigation?) -> Bool {
        navigation != nil && navigation === self.navigation
    }

    private func handleFailure(_ navigation: WKNavigation?, webView: WKWebView) {
        self.webKitManager?.extensionHostWebViewDidFailNavigation(webView)
        guard self.isActive(navigation), self.document != nil else { return }
        self.fail(webView)
    }
}
