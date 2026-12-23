import AppKit
import SwiftUI

@main
struct KasetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var settings = SettingsManager.shared
    @State private var textInput = TextInputFocusState()
    @State private var spaceKeyMonitor = PlaybackSpaceKeyMonitor()
    private let services: AppServices
    private let model: MainWindowModel

    init() {
        Bundle.enableAppLocalizationOverride()
        self.services = AppServices()
        self.model = MainWindowModel(services: self.services)
        self.appDelegate.playerService = self.services.player
        self.appDelegate.scrobblingCoordinator = self.services.scrobbling
    }

    var body: some Scene {
        Window("Kaset", id: MainWindowLayout.sceneIdentifier) {
            if UITestConfig.isRunningUnitTests, !UITestConfig.isUITestMode {
                Color.clear.frame(width: 1, height: 1)
            } else {
                self.mainWindow
            }
        }
        .defaultSize(width: MainWindowLayout.defaultWidth, height: MainWindowLayout.defaultHeight)
        .windowResizability(.contentMinSize)
        .handlesExternalEvents(matching: ["*"])

        MenuBarExtra(isInserted: Binding(
            get: { self.settings.showMenuBarPlayer },
            set: { self.settings.showMenuBarPlayer = $0 }
        )) {
            MenuBarPlayerView(services: self.services, onOpenKaset: self.showMainWindow)
                .environment(\.locale, self.settings.contentLanguage.locale)
                .inject(self.services)
        } label: {
            Image(systemName: self.services.isPlaying ? "waveform" : "music.note")
                .accessibilityLabel(String(localized: "Kaset Menu Bar Player"))
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .id(self.settings.contentLanguage)
                .environment(\.locale, self.settings.contentLanguage.locale)
                .inject(self.services)
        }
        .commands {
            KasetCommands(model: self.model, textInput: self.textInput, showMainWindow: self.showMainWindow, settings: self.settings)
        }
    }

    private var mainWindow: some View {
        MainWindow(model: self.model)
            .id(self.settings.contentLanguage)
            .environment(\.locale, self.settings.contentLanguage.locale)
            .environment(\.usesLegacyMacOS15UI, self.settings.useLegacyMacOS15UI)
            .inject(self.services)
            .background {
                WindowAccessor { [weak appDelegate] in appDelegate?.registerMainWindow($0) }
            }
            .onAppear {
                self.textInput.startMonitoring()
                self.spaceKeyMonitor.start(isPlaybackCommandEnabled: { self.services.canPlayPause }, onPlayPause: self.services.playPause)
                AppIntentsBridge.shared.setShowMainWindowHandler { self.showMainWindow() }
            }
            .task(id: self.services.auth.startupState) { await self.completeStartup() }
            .onChange(of: self.settings.contentLanguage) { self.model.rebuildForLanguageChange() }
            .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            .modifier(PlaybackWindows(
                model: self.model,
                showMainWindow: self.showMainWindow,
                hideMainWindow: { [weak appDelegate] in appDelegate?.hideMainWindow() }
            ))
    }

    private func completeStartup() async {
        let auth = self.services.auth
        guard let state = auth.startupState else { return }
        let didSignOut = auth.didSignOut
        guard await auth.checkLoginStatusForStartup(expectedState: state), !Task.isCancelled,
              auth.startupState == state, auth.didSignOut == didSignOut
        else { return }
        if !self.model.isStartupComplete {
            self.clearStartupPlayback()
            self.model.isStartupComplete = true
            AppIntentsBridge.shared.markStartupComplete()
            self.appDelegate.urlHandler = self.open
        }
        await self.services.accounts.fetchAccounts()
        if self.settings.appExperience.includesMusic, !self.settings.useLegacyMacOS15UI, #available(macOS 26.0, *),
           !FoundationModelsService.shared.isWarmedUp
        {
            await FoundationModelsService.shared.warmup()
        }
    }

    private func clearStartupPlayback() {
        let session = self.services.player.session
        if self.services.auth.didSignOut {
            session.clearPlaybackForSignOut()
            self.services.youtubePlayer.stop()
        } else if self.services.auth.state.isLoggedIn {
            session.clearGuestPlaybackForAuthenticatedStartup()
        } else {
            session.clearPlaybackForGuestStartup()
            self.services.youtubePlayer.stop()
        }
    }

    private func open(_ url: URL) {
        guard let content = URLHandler.parse(url) else {
            DiagnosticsLogger.app.warning("Unrecognized URL format: \(url.absoluteString)")
            return
        }
        guard self.settings.appExperience.allows(content) else { return }
        self.showMainWindow()
        self.services.play(content)
    }

    private func showMainWindow() {
        guard !self.appDelegate.revealMainWindow(activating: true) else { return }
        self.openWindow(id: MainWindowLayout.sceneIdentifier)
        NSApplication.shared.activate(ignoringOtherApps: true)
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            self.appDelegate.revealMainWindow(activating: true)
        }
    }
}
