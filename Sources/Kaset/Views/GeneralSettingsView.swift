import SwiftUI

struct GeneralSettingsView: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(AuthService.self) private var authService
    @State private var settings = SettingsManager.shared
    @State private var cacheSize = String(localized: "Calculating...")
    @State private var isClearing = false
    @State private var signOutFailurePresented = false

    var updaterService: UpdaterService

    var body: some View {
        Form {
            self.accountSection
            self.appearanceSection
            self.behaviorSection
            Section(String(localized: "Language")) {
                Self.picker(String(localized: "Content Language"), self.$settings.contentLanguage, SettingsManager.ContentLanguage.allCases, \.displayName)
                    .help(String(localized: "Choose the language for content and search results"))
            }
            Section(String(localized: "Storage")) {
                Self.row(String(localized: "Image Cache"), self.cacheSize) {
                    Button(self.isClearing ? String(localized: "Clearing...") : String(localized: "Clear Cache")) {
                        Task { await self.clearCache() }
                    }
                    .disabled(self.isClearing)
                }
            }
            #if DEBUG
                Section(String(localized: "Debug")) {
                    Toggle(String(localized: "Use Legacy macOS 15 UI"), isOn: self.$settings.useLegacyMacOS15UI)
                        .help(String(localized: "Force macOS 15 fallback views and materials while running on macOS 26+ for compatibility debugging"))
                    Text(String(localized: "Disables Liquid Glass, the Command Bar, and Apple Intelligence UI surfaces until toggled off."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            #endif
            self.updatesSection
            self.aboutSection
        }
        .formStyle(.grouped)
        .alert(String(localized: "Sign Out Incomplete"), isPresented: self.$signOutFailurePresented) {
            Button(String(localized: "Retry")) { self.signOut() }
            Button(String(localized: "OK"), role: .cancel) { self.signOutFailurePresented = false }
        } message: {
            Text("Kaset could not remove saved sign-in data. Try signing out again before quitting.", comment: "Sign-out durable storage failure message")
        }
        .frame(minWidth: 400, minHeight: 300)
        .localizedNavigationTitle("General")
        .task { await self.updateCacheSize() }
    }

    private var accountSection: some View {
        Section(String(localized: "Account")) {
            let isLoggedIn = self.authService.state.isLoggedIn
            Self.row(String(localized: "Account"), isLoggedIn ? String(localized: "Signed in to YouTube") : String(localized: "Not signed in"), headline: true) {
                if isLoggedIn {
                    Button(String(localized: "Sign Out")) { self.signOut() }
                }
            }
        }
    }

    private var appearanceSection: some View {
        Section(String(localized: "Appearance")) {
            Self.picker(String(localized: "App Appearance"), self.$settings.appearance, AppAppearance.allCases, \.displayName)
                .help(String(localized: "Choose light or dark mode for Kaset, or match the macOS setting"))
            Self.picker(String(localized: "Main Window Scale"), self.$settings.mainWindowScale, MainWindowScale.allCases, \.displayName)
            Toggle(isOn: self.$settings.deepColorMatchEnabled) {
                Text(String(localized: "Color Match"))
                Text(String(localized: "Colors the window, text, and controls to match the current page or what’s playing"))
            }
            Toggle(isOn: self.$settings.matchesHomeBackground) {
                Text(String(localized: "Home Background"))
                Text(String(localized: "Colors the background of Home and other browsing pages to match what’s playing"))
            }
            Self.picker(String(localized: "Background Style"), self.$settings.backgroundStyle, ColorMatchStyle.allCases, \.displayName)
                .help(String(localized: "Static keeps the background still. Animated moves it gently. Live follows video colors during playback."))
            self.progressiveBlurToggle
        }
    }

    private var progressiveBlurToggle: some View {
        let availability = ProgressiveBlur.Availability.current(reduceTransparency: self.reduceTransparency)
        let isAvailable = availability == .available
        return Toggle(isOn: isAvailable ? self.$settings.progressiveBlurEnabled : .constant(false)) {
            Text(String(localized: "Progressive Blur"))
            switch availability {
            case .available: Text(String(localized: "Gradually blurs content under the page title and behind the player"))
            case .reducedTransparency: Text(String(localized: "Unavailable while Reduce Transparency is on in System Settings"))
            case .unsupported: Text(String(localized: "Not supported by this version of macOS"))
            }
        }
        .disabled(!isAvailable)
    }

    private var behaviorSection: some View {
        Section(String(localized: "Behavior")) {
            Self.picker(String(localized: "App Mode"), self.$settings.appExperience, AppExperience.allCases, \.displayName)
                .help(String(localized: "Choose whether to show YouTube Music, YouTube, or both"))
            Toggle("Haptic Feedback", isOn: self.$settings.hapticFeedbackEnabled)
                .help(String(localized: "Provide tactile feedback for actions on Force Touch trackpads"))
            Toggle(String(localized: "Swipe to Go Back"), isOn: self.$settings.swipeToGoBackEnabled)
                .help(String(localized: "Swipe right on the trackpad to return to the previous page, using the Swipe between pages gesture from System Settings"))
            if self.settings.appExperience.includesMusic {
                Self.picker(String(localized: "Default Page on Launch"), self.$settings.defaultLaunchPage, SettingsManager.LaunchPage.allCases, \.displayName)
            }
        }
    }

    private var updatesSection: some View {
        Section(String(localized: "Updates")) {
            @Bindable var updater = self.updaterService
            Toggle("Automatically check for updates", isOn: $updater.automaticChecksEnabled)
            let lastCheck = self.updaterService.lastUpdateCheckDate.map { String(localized: "Last checked: \($0, format: .relative(presentation: .named))") }
            Self.row(String(localized: "Software Update"), lastCheck ?? String(localized: "Never checked")) {
                Button(String(localized: "Check Now")) { self.updaterService.checkForUpdates() }
                    .disabled(!self.updaterService.canCheckForUpdates)
            }
        }
    }

    private var aboutSection: some View {
        Section(String(localized: "About")) {
            LabeledContent(String(localized: "Version"), value: Self.appVersion)
            if let url = URL(string: "https://github.com/sozercan/kaset") {
                Link(destination: url) {
                    HStack {
                        Text(String(localized: "GitHub"))
                        Spacer()
                        Image(systemName: "arrow.up.forward.square").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "Unknown"
        let build = info?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? version : "\(version) (\(build))"
    }

    private static func picker<Value: Hashable & Identifiable>(
        _ title: String,
        _ selection: Binding<Value>,
        _ values: [Value],
        _ name: KeyPath<Value, String>
    ) -> some View {
        Picker(title, selection: selection) {
            ForEach(values) { Text($0[keyPath: name]).tag($0) }
        }
    }

    private static func row(_ title: String, _ detail: String, headline: Bool = false, @ViewBuilder trailing: () -> some View) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(headline ? .headline : .body)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            trailing()
        }
        .padding(.vertical, 4)
    }

    private func signOut() {
        Task { self.signOutFailurePresented = await self.authService.signOut() == false }
    }

    private func updateCacheSize() async {
        self.cacheSize = await ByteCountFormatter.string(fromByteCount: ImageCache.shared.diskCacheSize(), countStyle: .file)
    }

    private func clearCache() async {
        self.isClearing = true
        await ImageCache.shared.clearAllCaches()
        await self.updateCacheSize()
        self.isClearing = false
    }
}
