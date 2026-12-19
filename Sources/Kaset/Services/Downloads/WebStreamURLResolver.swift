import Foundation
import WebKit

@MainActor
final class WebStreamURLResolver: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private static let handlerName = "downloadStreamResolver"

    private static let hookScript = """
    (function() {
        const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.downloadStreamResolver;
        if (!handler) return;
        let resolved = false;
        function inspect(url) {
            if (resolved || typeof url !== 'string') return;
            if (url.includes('googlevideo.com/videoplayback') && (url.includes('mime=audio%2Fmp4') || url.includes('mime=audio/mp4'))) {
                resolved = true;
                handler.postMessage(url);
            }
        }
        const origFetch = window.fetch;
        window.fetch = function(input, init) {
            const url = typeof input === 'string' ? input : (input && input.url);
            inspect(url);
            return origFetch.apply(this, arguments);
        };
        const origOpen = XMLHttpRequest.prototype.open;
        XMLHttpRequest.prototype.open = function(method, url) {
            inspect(url);
            return origOpen.apply(this, arguments);
        };
        const muteMedia = () => {
            document.querySelectorAll('video, audio').forEach(el => {
                el.muted = true;
                el.volume = 0;
            });
        };
        const observer = new MutationObserver(muteMedia);
        if (document.documentElement) {
            observer.observe(document.documentElement, { childList: true, subtree: true });
        }
        document.addEventListener('DOMContentLoaded', muteMedia);
    })();
    """

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<ResolvedAudioStream, any Error>?
    private var timeoutTask: Task<Void, Never>?

    func resolveAudioStream(videoId: String) async throws -> ResolvedAudioStream {
        guard let watchURL = URL(string: "https://music.youtube.com/watch?v=\(videoId)") else {
            throw StreamResolutionError.invalidURL
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                let config = WebKitManager.shared.createWebViewConfiguration()
                let script = WKUserScript(source: Self.hookScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
                config.userContentController.addUserScript(script)
                config.userContentController.add(self, name: Self.handlerName)

                let webView = WKWebView(frame: .zero, configuration: config)
                webView.customUserAgent = WebKitManager.userAgent
                webView.navigationDelegate = self
                self.webView = webView

                self.timeoutTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(15))
                    guard let self else { return }
                    self.finish(with: .failure(StreamResolutionError.noCompatibleAudioFormat))
                }

                webView.load(URLRequest(url: watchURL))
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finish(with: .failure(CancellationError()))
            }
        }
    }

    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let rawURL = message.body as? String else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard let cleanURL = Self.cleanedStreamURL(from: rawURL) else { return }
            let contentLength = Self.contentLength(from: cleanURL)
            let stream = ResolvedAudioStream(
                url: cleanURL,
                userAgent: WebKitManager.userAgent,
                mimeType: "audio/mp4",
                bitrate: nil,
                contentLength: contentLength,
                durationSeconds: nil
            )
            self.finish(with: .success(stream))
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: any Error) {
        Task { @MainActor [weak self] in
            self?.finish(with: .failure(StreamResolutionError.networkError(underlying: error)))
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error) {
        Task { @MainActor [weak self] in
            self?.finish(with: .failure(StreamResolutionError.networkError(underlying: error)))
        }
    }

    private func finish(with result: Result<ResolvedAudioStream, any Error>) {
        self.timeoutTask?.cancel()
        self.timeoutTask = nil
        let cont = self.continuation
        self.continuation = nil
        self.tearDown()
        cont?.resume(with: result)
    }

    private func tearDown() {
        guard let webView = self.webView else { return }
        self.webView = nil
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.navigationDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName)
        webView.loadHTMLString("", baseURL: nil)
    }

    private static func cleanedStreamURL(from rawURL: String) -> URL? {
        guard var components = URLComponents(string: rawURL) else { return nil }
        let stripKeys: Set<String> = ["range", "rn", "rbuf"]
        components.queryItems = components.queryItems?.filter { !stripKeys.contains($0.name) }
        return components.url
    }

    private static func contentLength(from url: URL) -> Int64? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        return components.queryItems?.first { $0.name == "clen" }?.value.flatMap(Int64.init)
    }
}
