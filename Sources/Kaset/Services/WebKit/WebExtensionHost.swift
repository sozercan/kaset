import AppKit
import os
import WebKit

enum WebExtensionHostedWebViewRole: String {
    case musicPlayer
    case youtubeWatch

    var displayTitle: String {
        self == .musicPlayer ? "YouTube Music Playback" : "YouTube Video Playback"
    }
}

@MainActor
final class KasetWebExtensionHost {
    private let controller: WKWebExtensionController
    private let logger: Logger
    private let window = KasetWebExtensionWindow()

    init(controller: WKWebExtensionController, logger: Logger = DiagnosticsLogger.extensions) {
        self.controller = controller
        self.logger = logger
    }

    var registeredTabCount: Int {
        self.window.tabs.count
    }

    var openWindows: [any WKWebExtensionWindow] {
        self.window.tabs.isEmpty ? [] : [self.window]
    }

    var focusedWindow: (any WKWebExtensionWindow)? {
        self.window.tabs.isEmpty ? nil : self.window
    }

    @discardableResult
    func register(webView: WKWebView, role: WebExtensionHostedWebViewRole) -> KasetWebExtensionTab? {
        guard webView.configuration.webExtensionController === self.controller else { return nil }
        if let tab = self.window.tabs.first(where: { $0.role == role }) {
            if tab.webView !== webView {
                tab.webView = webView
                tab.pendingNavigationURL = nil
                self.controller.didChangeTabProperties([.loading, .title, .URL, .size], for: tab)
            }
            self.activate(tab)
            return tab
        }
        let previous = self.window.activeTab
        let tab = KasetWebExtensionTab(role: role, webView: webView)
        tab.window = self.window
        self.window.append(tab)
        if self.window.tabs.count == 1 {
            self.controller.didOpenWindow(self.window)
            self.controller.didFocusWindow(self.window)
        }
        self.controller.didOpenTab(tab)
        self.activate(tab, previous: previous)
        self.logger.info("Registered WebExtension tab for \(role.rawValue)")
        return tab
    }

    func unregister(role: WebExtensionHostedWebViewRole) {
        guard let tab = self.window.tabs.first(where: { $0.role == role }) else { return }
        let wasActive = self.window.activeTab === tab
        if wasActive {
            self.controller.didDeselectTabs([tab])
        }
        self.window.remove(tab)
        self.controller.didCloseTab(tab, windowIsClosing: self.window.tabs.isEmpty)
        tab.pendingNavigationURL = nil
        tab.webView = nil
        tab.window = nil
        if self.window.tabs.isEmpty {
            self.controller.didCloseWindow(self.window)
            self.controller.didFocusWindow(nil)
        } else if wasActive, let fallback = self.window.tabs.first {
            self.activate(fallback, previous: nil)
        }
        self.logger.info("Unregistered WebExtension tab for \(role.rawValue)")
    }

    func noteNavigationStarted(for webView: WKWebView, pendingURL: URL?) {
        guard let tab = self.tab(for: webView) else { return }
        tab.pendingNavigationURL = pendingURL ?? tab.pendingNavigationURL
        if tab.pendingNavigationURL?.scheme?.hasPrefix("http") == true {
            self.activate(tab)
        }
        self.controller.didChangeTabProperties([.loading, .URL], for: tab)
    }

    func noteBecameActive(webView: WKWebView) {
        self.tab(for: webView).map { self.activate($0) }
    }

    func noteNavigationFinished(for webView: WKWebView) {
        self.noteNavigationEnded(for: webView, changed: [.loading, .title, .URL])
    }

    func noteNavigationFailed(for webView: WKWebView) {
        self.noteNavigationEnded(for: webView, changed: [.loading, .URL])
    }

    private func noteNavigationEnded(for webView: WKWebView, changed: WKWebExtension.TabChangedProperties) {
        guard let tab = self.tab(for: webView) else { return }
        tab.pendingNavigationURL = nil
        self.controller.didChangeTabProperties(changed, for: tab)
    }

    private func tab(for webView: WKWebView) -> KasetWebExtensionTab? {
        self.window.tabs.first { $0.webView === webView }
    }

    private func activate(_ tab: KasetWebExtensionTab) {
        if self.window.activeTab === tab {
            self.controller.didFocusWindow(self.window)
        } else {
            self.activate(tab, previous: self.window.activeTab)
        }
    }

    private func activate(_ tab: KasetWebExtensionTab, previous: KasetWebExtensionTab?) {
        self.window.activeTab = tab
        if let previous {
            self.controller.didDeselectTabs([previous])
        }
        self.controller.didActivateTab(tab, previousActiveTab: previous)
        self.controller.didSelectTabs([tab])
        self.controller.didFocusWindow(self.window)
    }
}

@MainActor
final class KasetWebExtensionTab: NSObject, WKWebExtensionTab {
    let role: WebExtensionHostedWebViewRole
    weak var webView: WKWebView?
    weak var window: KasetWebExtensionWindow?
    var pendingNavigationURL: URL?

    init(role: WebExtensionHostedWebViewRole, webView: WKWebView) {
        self.role = role
        self.webView = webView
    }

    func window(for _: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        self.window
    }

    func indexInWindow(for _: WKWebExtensionContext) -> Int {
        self.window?.tabs.firstIndex { $0 === self } ?? NSNotFound
    }

    func webView(for _: WKWebExtensionContext) -> WKWebView? {
        self.webView
    }

    func title(for _: WKWebExtensionContext) -> String? {
        self.webView?.title ?? self.role.displayTitle
    }

    func url(for _: WKWebExtensionContext) -> URL? {
        self.webView?.url
    }

    func pendingURL(for _: WKWebExtensionContext) -> URL? {
        self.pendingNavigationURL
    }

    func isSelected(for _: WKWebExtensionContext) -> Bool {
        self.window?.activeTab === self
    }

    func isLoadingComplete(for _: WKWebExtensionContext) -> Bool {
        self.pendingNavigationURL == nil && self.webView?.isLoading == false
    }

    func size(for _: WKWebExtensionContext) -> CGSize {
        self.webView?.bounds.size ?? .zero
    }
}

@MainActor
final class KasetWebExtensionWindow: NSObject, WKWebExtensionWindow {
    private(set) var tabs: [KasetWebExtensionTab] = []
    weak var activeTab: KasetWebExtensionTab?

    func append(_ tab: KasetWebExtensionTab) {
        guard !self.tabs.contains(where: { $0 === tab }) else { return }
        self.tabs.append(tab)
        self.activeTab = self.activeTab ?? tab
    }

    func remove(_ tab: KasetWebExtensionTab) {
        self.tabs.removeAll { $0 === tab }
        if self.activeTab === tab {
            self.activeTab = nil
        }
    }

    func tabs(for _: WKWebExtensionContext) -> [any WKWebExtensionTab] {
        self.tabs
    }

    func activeTab(for _: WKWebExtensionContext) -> (any WKWebExtensionTab)? {
        self.activeTab
    }

    func windowType(for _: WKWebExtensionContext) -> WKWebExtension.WindowType {
        .normal
    }

    func windowState(for _: WKWebExtensionContext) -> WKWebExtension.WindowState {
        guard let window = self.nsWindow else { return .normal }
        if window.styleMask.contains(.fullScreen) {
            return .fullscreen
        }
        return window.isMiniaturized ? .minimized : window.isZoomed ? .maximized : .normal
    }

    func isPrivate(for _: WKWebExtensionContext) -> Bool {
        false
    }

    func screenFrame(for _: WKWebExtensionContext) -> CGRect {
        self.nsWindow?.screen?.frame ?? NSScreen.main?.frame ?? .null
    }

    func frame(for _: WKWebExtensionContext) -> CGRect {
        self.nsWindow?.frame ?? .null
    }

    func focus(for _: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) {
        self.nsWindow?.makeKeyAndOrderFront(nil)
        completionHandler(nil)
    }

    private var nsWindow: NSWindow? {
        self.tabs.lazy.compactMap { $0.webView?.window }.first
    }
}
