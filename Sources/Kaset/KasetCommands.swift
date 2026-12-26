import SwiftUI

struct KasetCommands: Commands {
    let model: MainWindowModel
    let textInput: TextInputFocusState
    let showMainWindow: () -> Void
    @Bindable var settings: SettingsManager

    private var services: AppServices {
        self.model.services
    }

    private var player: PlayerService {
        self.services.player
    }

    private var music: Bool {
        self.settings.appExperience.includesMusic
    }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(String(localized: "Check for Updates...")) { self.services.updater.checkForUpdates() }
                .disabled(!self.services.updater.canCheckForUpdates)
            Divider()
            Button(String(localized: "What's New in Kaset")) {
                Task { await self.model.presentWhatsNew(respectingPresentedVersions: false) }
            }
        }
        CommandMenu("Playback") {
            self.transport
            if self.music {
                Divider()
                Button(self.player.shuffleEnabled ? "Shuffle Off" : "Shuffle On") { self.player.toggleShuffle() }
                    .keyboardShortcut("s", modifiers: .command)
                Button(self.repeatTitle) { self.player.cycleRepeatMode() }
                    .keyboardShortcut("r", modifiers: .command)
                Divider()
                Button(self.player.showLyrics ? "Hide Lyrics" : "Show Lyrics") {
                    withAnimation(.easeInOut(duration: 0.2)) { self.player.showLyrics.toggle() }
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(self.settings.appSource != .music)
            }
        }
        CommandGroup(replacing: .sidebar) { self.navigation }
        CommandGroup(after: .windowArrangement) {
            if self.music {
                Button(String(localized: "Switch to Mini Player")) {
                    if self.player.isMiniPlayerVisible, self.player.miniPlayerMode == .switchFromMainWindow {
                        _ = self.player.presentation.closeMiniPlayer()
                    } else {
                        self.player.presentation.openMiniPlayer(mode: .switchFromMainWindow)
                    }
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                Divider()
            }
            Button(String(localized: "Kaset"), action: self.showMainWindow)
                .keyboardShortcut("0", modifiers: .command)
        }
    }

    @ViewBuilder private var transport: some View {
        Button(self.services.isPlaying ? "Pause" : "Play", action: self.services.playPause)
            .keyboardShortcut(self.shortcut(.space, []))
            .disabled(!self.services.canPlayPause)
        Divider()
        Button(String(localized: "Next")) { self.services.skip(forward: true) }
            .keyboardShortcut(self.shortcut(.rightArrow, .command))
            .disabled(!self.services.canSkip)
        Button(String(localized: "Previous")) { self.services.skip(forward: false) }
            .keyboardShortcut(self.shortcut(.leftArrow, .command))
            .disabled(!self.services.canSkip)
        Divider()
        Button(String(localized: "Volume Up")) { self.services.changeVolume(by: 0.1) }
            .keyboardShortcut(self.shortcut(.upArrow, .command))
        Button(String(localized: "Volume Down")) { self.services.changeVolume(by: -0.1) }
            .keyboardShortcut(self.shortcut(.downArrow, .command))
        if self.music {
            Button(self.player.isMuted ? "Unmute" : "Mute") { Task { await self.player.toggleMute() } }
        }
    }

    @ViewBuilder private var navigation: some View {
        Button(String(localized: "Refresh")) { Task { await self.model.refreshHome() } }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!self.model.canRefreshHome)
        Divider()
        Button(String(localized: "Home")) { self.model.show(.home, video: .home) }
            .keyboardShortcut("1", modifiers: .command)
        Button(String(localized: "Explore")) { self.model.show(.explore, video: .explore) }
            .keyboardShortcut("2", modifiers: .command)
        Button(String(localized: "Library")) { self.model.show(.library, video: .playlists) }
            .keyboardShortcut("3", modifiers: .command)
        if self.settings.appExperience.showsSourceToggle {
            Divider()
            Button(self.settings.appSource == .music ? "Switch to YouTube" : "Switch to Music", action: self.toggleSource)
                .keyboardShortcut("y", modifiers: [.command, .shift])
        }
        Divider()
        Button(String(localized: "Search"), action: self.model.activateSearch)
            .keyboardShortcut("f", modifiers: .command)
        if self.music, MainWindowModel.platformSupportsCommandBar {
            Button(String(localized: "Command Bar"), action: self.model.presentCommandBar)
                .keyboardShortcut("k", modifiers: .command)
        }
        if self.settings.appExperience.includesVideo {
            Divider()
            Toggle(String(localized: "Float on Top"), isOn: self.$settings.keepYouTubeVideoOnTop)
                .disabled(!YouTubeVideoWindowLevelPolicy.canToggleFloatOnTop(
                    isFloating: self.services.youtubePlayer.surfaceLocation == .floating,
                    isFullscreenOrTransitioning: self.services.youtubePlayer.isWindowFullscreen
                ))
        }
        Divider()
        self.zoomControls
        Divider()
        Picker(String(localized: "Appearance"), selection: self.$settings.appearance) {
            ForEach(AppAppearance.allCases) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.menu)
    }

    @ViewBuilder private var zoomControls: some View {
        let scale = self.settings.mainWindowScale
        Button(String(localized: "Zoom In")) { self.settings.mainWindowScale = scale.bigger ?? scale }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(scale.bigger == nil)
        Button(String(localized: "Zoom Out")) { self.settings.mainWindowScale = scale.smaller ?? scale }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(scale.smaller == nil)
        Button(String(localized: "Actual Size")) { self.settings.mainWindowScale = .standard }
            .keyboardShortcut("0", modifiers: [.command, .option])
            .disabled(scale == .standard)
    }

    private var repeatTitle: String {
        switch self.player.repeatMode {
        case .off: "Repeat All"
        case .all: "Repeat One"
        case .one: "Repeat Off"
        }
    }

    private func shortcut(_ key: KeyEquivalent, _ modifiers: EventModifiers) -> KeyboardShortcut? {
        self.textInput.isFocused ? nil : KeyboardShortcut(key, modifiers: modifiers)
    }

    private func toggleSource() {
        if self.settings.appSource == .video {
            self.services.youtubePlayer.prepareForSourceSwitch()
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            self.settings.appSource = self.settings.appSource == .music ? .video : .music
        }
    }
}
