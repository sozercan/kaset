import Foundation
import os
import WebKit

@MainActor
@Observable
final class WebKitManager: NSObject, WebKitManagerProtocol {
    struct AuthMaterial: Equatable {
        let cookieHeader: String?
        let sapisid: String?
        let totalCookieCount: Int
        let domainCookieCount: Int
    }

    struct ExtensionPage: Identifiable {
        let id: String
        let url: URL
        let configuration: WKWebViewConfiguration
    }

    static let shared = WebKitManager(
        dataStore: .default(),
        credentialStore: UITestConfig.isRunningUnitTests ? .inMemory() : .live,
        isAppInstance: !UITestConfig.isRunningUnitTests
    )

    static let origin = "https://music.youtube.com"
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    let dataStore: WKWebsiteDataStore
    let webExtensionController = WKWebExtensionController()

    private(set) var cookiesDidChange: Date = .distantPast

    @ObservationIgnored let cookieJar: AuthCookieJar
    @ObservationIgnored private var extensionContexts: [String: WKWebExtensionContext] = [:]
    @ObservationIgnored private lazy var webExtensionHost = KasetWebExtensionHost(
        controller: self.webExtensionController,
        logger: DiagnosticsLogger.extensions
    )
    private let logger = DiagnosticsLogger.webKit

    static func makeTestInstance(credentialStore: CredentialStore = .inMemory()) -> WebKitManager {
        WebKitManager(dataStore: .nonPersistent(), credentialStore: credentialStore, isAppInstance: false)
    }

    private init(dataStore: WKWebsiteDataStore, credentialStore: CredentialStore, isAppInstance: Bool) {
        self.dataStore = dataStore
        self.cookieJar = AuthCookieJar(dataStore: dataStore, store: credentialStore)
        super.init()
        dataStore.httpCookieStore.add(self)
        self.webExtensionController.delegate = self
        if isAppInstance {
            self.cookieJar.startRestore()
            Task { await self.loadExtensions() }
        }
    }

    func getSAPISID() async -> String? {
        await AuthCookies.sapisid(in: self.cookieJar.allCookies())
    }

    func authMaterial(for domain: String) async -> AuthMaterial {
        await Self.authMaterial(from: self.cookieJar.allCookies(), domain: domain)
    }

    nonisolated static func authMaterial(from cookies: [HTTPCookie], domain: String, now: Date = Date()) -> AuthMaterial {
        let domainCookies = AuthCookies.cookies(cookies, matching: domain)
        return AuthMaterial(
            cookieHeader: domainCookies.isEmpty ? nil : HTTPCookie.requestHeaderFields(with: domainCookies)["Cookie"],
            sapisid: AuthCookies.sapisid(in: domainCookies, now: now),
            totalCookieCount: cookies.count,
            domainCookieCount: domainCookies.count
        )
    }

    func waitForInitialCookieRestore() async -> CookieRestoreResult {
        await self.cookieJar.waitForRestore()
    }

    func invalidateAuthCookieRestoration() async -> Bool {
        await self.cookieJar.invalidateRestoration()
    }

    func clearAllData() async -> Bool {
        defer { self.cookiesDidChange = Date() }
        return await self.cookieJar.clearAll()
    }

    func beginLogin(clearingSession: Bool) async -> Bool {
        await self.cookieJar.beginLogin(clearingSession: clearingSession)
    }

    func readyLoginSession() async -> String? {
        await self.cookieJar.readyLoginSession()
    }

    func commitLogin() async -> String? {
        await self.cookieJar.commitLogin()
    }

    func cancelLogin() async -> Bool {
        await self.cookieJar.cancelLogin()
    }

    func switchSessionIdentity(to signinURL: URL, expectedBrandId: String?) async throws {
        self.logger.info("Switching session identity (expecting \(expectedBrandId ?? "primary"))")
        try await SessionIdentitySwitch.perform(
            to: signinURL,
            expectedBrandId: expectedBrandId,
            configuration: self.createSessionSwitchWebViewConfiguration()
        )
    }

    func createWebViewConfiguration(websiteDataStore: WKWebsiteDataStore? = nil) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = websiteDataStore ?? self.dataStore
        configuration.webExtensionController = self.webExtensionController
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsAirPlayForMediaPlayback = true
        return configuration
    }

    func createSessionSwitchWebViewConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = self.dataStore
        configuration.userContentController.addUserScript(LoginPasskeySuppression.makeUserScript())
        return configuration
    }

    var loadedExtensionCount: Int {
        self.webExtensionController.extensionContexts.count
    }

    func loadExtensions(using manager: ExtensionsManager = .shared) async {
        for (id, url) in manager.resolvedURLs() {
            await self.loadSingleExtension(at: url, id: id, manager: manager)
        }
        self.logger.info("Loaded \(self.loadedExtensionCount) extension(s)")
    }

    static func makeExtensionContext(for webExtension: WKWebExtension, id: String) -> WKWebExtensionContext {
        let context = WKWebExtensionContext(for: webExtension)
        context.uniqueIdentifier = id
        context.hasAccessToPrivateData = true
        return context
    }

    private func loadSingleExtension(at url: URL, id: String, manager: ExtensionsManager) async {
        do {
            let webExtension = try await WKWebExtension(resourceBaseURL: url)
            guard manager.allowsLoading(ExtensionPermissions(webExtension: webExtension), id: id) else {
                self.logger.warning("Extension requires permission review before loading: \(id)")
                return
            }
            let context = Self.makeExtensionContext(for: webExtension, id: id)
            self.extensionContexts[id] = context
            for permission in webExtension.requestedPermissions {
                context.setPermissionStatus(.grantedExplicitly, for: permission)
            }
            let patterns = webExtension.requestedPermissionMatchPatterns
                .union(Self.contentScriptMatchPatterns(from: webExtension.manifest))
            for pattern in patterns {
                context.setPermissionStatus(.grantedExplicitly, for: pattern)
            }
            try self.webExtensionController.load(context)
            if webExtension.hasBackgroundContent {
                try? await context.loadBackgroundContent()
            }
            self.logger.info("Loaded extension \(webExtension.displayName ?? url.lastPathComponent) (\(webExtension.version ?? "?"))")
        } catch {
            self.logger.error("Failed to load extension at \(url.path): \(error.localizedDescription)")
        }
    }

    static func contentScriptMatchPatterns(from manifest: [AnyHashable: Any]) -> [WKWebExtension.MatchPattern] {
        let scripts = JSON(any: manifest["content_scripts"] ?? NSNull()).array
        let matches = scripts.flatMap { $0["matches"].array.compactMap(\.string) }
        var seen = Set<String>()
        return matches.filter { seen.insert($0).inserted }.compactMap { try? WKWebExtension.MatchPattern(string: $0) }
    }

    func extensionPage(forExtensionId id: String) -> ExtensionPage? {
        guard let context = self.extensionContexts[id], let configuration = context.webViewConfiguration else { return nil }
        if let optionsURL = context.optionsPageURL {
            return ExtensionPage(id: id, url: optionsURL, configuration: configuration)
        }
        guard let managed = ExtensionsManager.shared.extensions.first(where: { $0.id == id }),
              let relativePath = managed.optionsPath ?? managed.popupPath,
              let url = Self.extensionResourceURL(relativePath: relativePath, baseURL: context.baseURL)
        else { return nil }
        return ExtensionPage(id: id, url: url, configuration: configuration)
    }

    static func extensionResourceURL(relativePath: String, baseURL: URL) -> URL? {
        let trimmedPath = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if let components = URLComponents(string: trimmedPath), components.scheme != nil || components.host != nil {
            return nil
        }
        let normalizedPath = trimmedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !normalizedPath.isEmpty else { return nil }
        let rootURL = baseURL.hasDirectoryPath ? baseURL : baseURL.appendingPathComponent("", isDirectory: true)
        return URL(string: normalizedPath, relativeTo: rootURL)?.absoluteURL
    }

    func registerExtensionHostWebView(_ webView: WKWebView, role: WebExtensionHostedWebViewRole) {
        self.webExtensionHost.register(webView: webView, role: role)
    }

    func unregisterExtensionHostWebView(role: WebExtensionHostedWebViewRole) {
        self.webExtensionHost.unregister(role: role)
    }

    func extensionHostWebViewWillNavigate(_ webView: WKWebView, to url: URL?) {
        self.webExtensionHost.noteNavigationStarted(for: webView, pendingURL: url)
    }

    func extensionHostWebViewDidStartNavigation(_ webView: WKWebView) {
        self.webExtensionHost.noteNavigationStarted(for: webView, pendingURL: nil)
    }

    func extensionHostWebViewDidBecomeActive(_ webView: WKWebView) {
        self.webExtensionHost.noteBecameActive(webView: webView)
    }

    func extensionHostWebViewDidFinishNavigation(_ webView: WKWebView) {
        self.webExtensionHost.noteNavigationFinished(for: webView)
    }

    func extensionHostWebViewDidFailNavigation(_ webView: WKWebView) {
        self.webExtensionHost.noteNavigationFailed(for: webView)
    }
}

extension WebKitManager: WKHTTPCookieStoreObserver {
    nonisolated func cookiesDidChange(in _: WKHTTPCookieStore) {
        Task { @MainActor in
            self.cookiesDidChange = Date()
            self.cookieJar.cookiesChanged()
        }
    }
}

extension WebKitManager: WKWebExtensionControllerDelegate {
    func webExtensionController(_: WKWebExtensionController, promptForPermissions _: Set<WKWebExtension.Permission>, in _: (any WKWebExtensionTab)?, for _: WKWebExtensionContext) async -> (Set<WKWebExtension.Permission>, Date?) {
        ([], nil)
    }

    func webExtensionController(_: WKWebExtensionController, promptForPermissionMatchPatterns _: Set<WKWebExtension.MatchPattern>, in _: (any WKWebExtensionTab)?, for _: WKWebExtensionContext) async -> (Set<WKWebExtension.MatchPattern>, Date?) {
        ([], nil)
    }

    func webExtensionController(_: WKWebExtensionController, promptForPermissionToAccess _: Set<URL>, in _: (any WKWebExtensionTab)?, for _: WKWebExtensionContext) async -> (Set<URL>, Date?) {
        ([], nil)
    }

    func webExtensionController(_: WKWebExtensionController, openWindowsFor _: WKWebExtensionContext) -> [any WKWebExtensionWindow] {
        self.webExtensionHost.openWindows
    }

    func webExtensionController(_: WKWebExtensionController, focusedWindowFor _: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        self.webExtensionHost.focusedWindow
    }
}
