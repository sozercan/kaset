import AppKit
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    weak var playerService: PlayerService?
    weak var scrobblingCoordinator: ScrobblingCoordinator?
    var urlHandler: (@MainActor (URL) -> Void)? {
        didSet { self.deliverPendingURLs() }
    }

    private var pendingURLs: [URL] = []
    private weak var mainWindow: NSWindow?
    private var isTerminating = false

    func applicationWillFinishLaunching(_: Notification) {
        SettingsManager.shared.appearance.apply()
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(self.handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    @objc func handleGetURLEvent(_ event: NSAppleEventDescriptor, withReplyEvent _: NSAppleEventDescriptor) {
        guard let value = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: value)
        else {
            DiagnosticsLogger.app.warning("Ignoring URL event without a URL")
            return
        }
        self.application(NSApplication.shared, open: [url])
    }

    func applicationDidFinishLaunching(_: Notification) {
        if !UITestConfig.isRunningUnitTests {
            UNUserNotificationCenter.current().delegate = self
        }
        if UITestConfig.isUITestMode {
            NSApplication.shared.activate(ignoringOtherApps: true)
        } else if !UITestConfig.isRunningUnitTests {
            ExtensionCatalogUpdater.shared.startAutomaticUpdates()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(self.systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil
        )
        if SettingsManager.shared.appExperience.includesMusic {
            self.playerService?.session.restore()
        } else {
            self.playerService?.session.loadOwnerScopeWithoutRestoring()
        }
    }

    func applicationWillTerminate(_: Notification) {
        self.playerService?.session.save()
    }

    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        defer { self.isTerminating = true }
        guard let scrobblingCoordinator else { return .terminateNow }
        guard !self.isTerminating else { return .terminateLater }
        Task {
            await scrobblingCoordinator.prepareForTermination()
            self.playerService?.session.save()
            application.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        UITestConfig.isUITestMode
    }

    func applicationDidResignActive(_: Notification) {
        SingletonPlayerWebView.shared.reassertMediaControlOverride()
    }

    func applicationDidBecomeActive(_: Notification) {
        SingletonPlayerWebView.shared.reassertMediaControlOverride()
        self.playerService?.webSync.startRecovery.resumeIfStalled()
        let application = NSApplication.shared
        guard !self.revealMiniPlayer(),
              ![application.keyWindow, application.mainWindow].contains(where: { $0.map(Self.isAuxiliary) == true })
        else { return }
        self.revealMainWindow(activating: false)
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        guard !self.revealMiniPlayer() else { return false }
        self.revealMainWindow(activating: false)
        return true
    }

    func application(_: NSApplication, open urls: [URL]) {
        self.pendingURLs.append(contentsOf: urls)
        self.deliverPendingURLs()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !UITestConfig.isUITestMode, !self.isTerminating else { return true }
        sender.orderOut(nil)
        return false
    }

    func registerMainWindow(_ window: NSWindow) {
        guard !Self.isAuxiliary(window), self.mainWindow !== window else { return }
        window.delegate = self
        MainWindowLayout.configureKnownPrimaryWindow(window)
        self.mainWindow = window
    }

    @discardableResult
    func revealMainWindow(activating: Bool) -> Bool {
        guard let window = self.primaryWindow else { return false }
        MainWindowLayout.configure(window)
        if activating, window.isMiniaturized { window.deminiaturize(nil) }
        if activating || !window.isVisible {
            window.makeKeyAndOrderFront(nil)
        }
        if activating {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
        return true
    }

    func hideMainWindow() {
        self.primaryWindow?.orderOut(nil)
    }

    func applicationDockMenu(_: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(self.dockItem("Play/Pause", #selector(self.dockMenuPlayPause)))
        menu.addItem(self.dockItem(String(localized: "Next Track"), #selector(self.dockMenuNext)))
        menu.addItem(self.dockItem(String(localized: "Previous Track"), #selector(self.dockMenuPrevious)))
        menu.addItem(.separator())
        let canLike = self.playerService?.library.canPerformAccountMutation == true
        let isLiked = canLike && self.playerService?.currentTrackLikeStatus == .like
        let like = self.dockItem(isLiked ? String(localized: "Unlike") : String(localized: "Like"), #selector(self.dockMenuToggleLike))
        like.isEnabled = canLike && self.playerService?.currentTrack != nil
        menu.addItem(like)
        return menu
    }

    private func deliverPendingURLs() {
        guard let urlHandler, !self.pendingURLs.isEmpty else { return }
        let urls = self.pendingURLs
        self.pendingURLs = []
        urls.forEach(urlHandler)
    }

    private var primaryWindow: NSWindow? {
        self.mainWindow ?? NSApplication.shared.windows.first { MainWindowLayout.isPrimaryWindow($0) && !Self.isAuxiliary($0) }
    }

    private static func isAuxiliary(_ window: NSWindow) -> Bool {
        AccessibilityID.isAuxiliaryPlayerWindowIdentifier(window.identifier?.rawValue)
    }

    private func revealMiniPlayer() -> Bool {
        guard let player = self.playerService, player.isMiniPlayerVisible, player.miniPlayerMode == .switchFromMainWindow
        else { return false }
        if #available(macOS 26.0, *) {
            MiniPlayerWindowController.shared.orderFrontIfVisible()
        }
        return true
    }

    private func dockItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc func systemWillSleep(_: Notification) {
        guard let playerService else { return }
        playerService.beginMusicPlaybackIntent()
        if playerService.binding.wantsPlayback || playerService.isPlaying {
            playerService.transport.pause()
        }
    }

    @objc private func dockMenuPlayPause() {
        Task { await self.playerService?.playPause() }
    }

    @objc private func dockMenuNext() {
        Task { await self.playerService?.next() }
    }

    @objc private func dockMenuPrevious() {
        Task { await self.playerService?.previous() }
    }

    @objc private func dockMenuToggleLike() {
        self.playerService?.likeCurrentTrack()
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent _: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner])
    }
}
