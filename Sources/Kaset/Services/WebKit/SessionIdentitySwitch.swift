import AppKit
import Foundation
import WebKit

enum SessionSwitchError: LocalizedError {
    case identityNotApplied(expectedBrandId: String?)
    case navigationFailed(underlying: String)
    case timedOut

    var errorDescription: String? {
        switch self {
        case .identityNotApplied:
            "The account session could not be switched. Please try again."
        case .navigationFailed:
            "Failed to load the account switch page."
        case .timedOut:
            "Switching accounts timed out. Please try again."
        }
    }
}

@MainActor
final class SessionIdentitySwitch: NSObject, WKNavigationDelegate {
    private static let dataSyncIdScript = """
    (function() {
        try {
            if (window.ytcfg && typeof window.ytcfg.get === 'function') { return window.ytcfg.get('DATASYNC_ID') || ''; }
            if (window.ytcfg && window.ytcfg.data_) { return window.ytcfg.data_['DATASYNC_ID'] || ''; }
        } catch (e) {}
        return '';
    })();
    """

    private var continuation: CheckedContinuation<Void, Error>?

    static func perform(to signinURL: URL, expectedBrandId: String?, configuration: WKWebViewConfiguration) async throws {
        guard AccountsListParser.isAllowedSigninURL(signinURL) else {
            throw SessionSwitchError.navigationFailed(underlying: "Refusing non-YouTube signin URL")
        }
        try Task.checkCancellation()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = WebKitManager.userAgent
        let driver = SessionIdentitySwitch()
        webView.navigationDelegate = driver
        defer {
            webView.navigationDelegate = nil
            webView.stopLoading()
        }
        try await driver.load(signinURL, in: webView)
        if Self.requiresConfirmation(webView.url) {
            try await Self.confirmInteractively(in: webView, expectedBrandId: expectedBrandId)
        }
        for attempt in 0 ..< 5 {
            let dataSyncId = try? await webView.evaluateJavaScript(Self.dataSyncIdScript) as? String
            if let dataSyncId, Self.dataSyncId(dataSyncId, matches: expectedBrandId) {
                return
            }
            if attempt < 4 {
                try await Task.sleep(for: .milliseconds(400))
            }
        }
        throw SessionSwitchError.identityNotApplied(expectedBrandId: expectedBrandId)
    }

    static func requiresConfirmation(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return host == "accounts.google.com" || host.hasSuffix(".accounts.google.com")
    }

    static func hasYouTubeIdentity(_ url: URL?, dataSyncId: String?) -> Bool {
        guard let host = url?.host?.lowercased(), host == "youtube.com" || host.hasSuffix(".youtube.com") else { return false }
        return dataSyncId?.contains("||") == true
    }

    private static func confirmInteractively(in webView: WKWebView, expectedBrandId: String?) async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 720),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = String(localized: "Switch Account")
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        defer {
            window.contentView = nil
            window.close()
        }
        let deadline = ContinuousClock.now + .seconds(300)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            guard window.isVisible else { throw SessionSwitchError.identityNotApplied(expectedBrandId: expectedBrandId) }
            if !webView.isLoading {
                let dataSyncId = try? await webView.evaluateJavaScript(Self.dataSyncIdScript) as? String
                if Self.hasYouTubeIdentity(webView.url, dataSyncId: dataSyncId) {
                    return
                }
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw SessionSwitchError.timedOut
    }

    static func dataSyncId(_ dataSyncId: String, matches expectedBrandId: String?) -> Bool {
        let parts = dataSyncId.components(separatedBy: "||")
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let delegatedSessionId = parts[1].isEmpty ? nil : parts[0]
        return delegatedSessionId == expectedBrandId
    }

    private func load(_ url: URL, in webView: WKWebView) async throws {
        let timeout = Task { @MainActor [weak self] in
            try await Task.sleep(for: .seconds(20))
            self?.finish(.failure(SessionSwitchError.timedOut))
        }
        defer { timeout.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                webView.load(URLRequest(url: url))
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finish(.failure(CancellationError()))
            }
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        let continuation = self.continuation
        self.continuation = nil
        continuation?.resume(with: result)
    }

    func webView(_: WKWebView, didFinish _: WKNavigation?) {
        self.finish(.success(()))
    }

    func webView(_: WKWebView, didFail _: WKNavigation?, withError error: Error) {
        self.finish(.failure(SessionSwitchError.navigationFailed(underlying: error.localizedDescription)))
    }

    func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation?, withError error: Error) {
        self.finish(.failure(SessionSwitchError.navigationFailed(underlying: error.localizedDescription)))
    }
}
