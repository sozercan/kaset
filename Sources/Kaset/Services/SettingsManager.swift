import Foundation
import Observation

@MainActor
@Observable
final class SettingsManager {
    static let shared = SettingsManager()

    enum Key: String {
        case appearance, appSource, appExperience, showNowPlayingNotifications, defaultLaunchPage
        case hapticFeedbackEnabled, rememberPlaybackSettings, lastFMEnabled, enabledServices
        case scrobblePercentThreshold, scrobbleMinSeconds, mediaControlStyle, playbackAudioQuality
        case syncedLyricsEnabled, romanizationEnabled, contentLanguage, keepMiniPlayerOnTop, keepYouTubeVideoOnTop
        case smartShuffleEnabled, smartShuffleSuggestEveryN, smartShuffleBurst, smartShuffleSuggestionsAhead
        case ambientBackdropEnabled, ambientBackdropStyle, popOutVideoOnNavigateAway, autoAdvanceShorts, hideYouTubeShorts
        case showYouTubeControlsOnVideo, swipeToGoBackEnabled, hiddenPlayerBarControls, hiddenYouTubePlayerBarControls
        case deepColorMatchEnabled, matchesHomeBackground, animatesBackground, backgroundStyle, progressiveBlurEnabled
        case useLegacyMacOS15UI, transitionStyle, crossfadeSeconds
        case collapsedSidebarSections

        var name: String {
            self == .useLegacyMacOS15UI ? "settings.debug.\(rawValue)" : "settings.\(rawValue)"
        }
    }

    static let smartShuffleSuggestEveryNRange = 1 ... 6
    static let smartShuffleBurstRange = 1 ... 5
    static let smartShuffleSuggestionsAheadRange = 5 ... 100

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let applyLocalization: (String?) -> Void

    var appearance: AppAppearance {
        didSet {
            guard self.appearance != oldValue else { return }
            self.save(self.appearance.rawValue, .appearance)
            self.appearance.apply()
        }
    }

    var appExperience: AppExperience {
        didSet {
            self.save(self.appExperience.rawValue, .appExperience)
            let resolved = self.appExperience.resolvedSource(for: self.appSource)
            if resolved != self.appSource {
                self.appSource = resolved
            }
        }
    }

    var appSource: AppSource {
        didSet {
            let resolved = self.appExperience.resolvedSource(for: self.appSource)
            guard resolved == self.appSource else {
                self.appSource = resolved
                return
            }
            self.save(self.appSource.rawValue, .appSource)
        }
    }

    var contentLanguage: ContentLanguage {
        didSet {
            self.save(self.contentLanguage.rawValue, .contentLanguage)
            self.applyLocalization(self.contentLanguage.languageCode)
            APICache.shared.invalidateAll()
        }
    }

    var rememberPlaybackSettings: Bool {
        didSet {
            self.save(self.rememberPlaybackSettings, .rememberPlaybackSettings)
            guard !self.rememberPlaybackSettings else { return }
            for key in ["playerShuffleEnabled", "playerShuffleMode", "playerRepeatMode"] {
                self.defaults.removeObject(forKey: key)
            }
        }
    }

    var smartShuffleSuggestEveryN: Int {
        didSet { self.saveClamped(\.smartShuffleSuggestEveryN, Self.smartShuffleSuggestEveryNRange, .smartShuffleSuggestEveryN) }
    }

    var smartShuffleBurst: Int {
        didSet { self.saveClamped(\.smartShuffleBurst, Self.smartShuffleBurstRange, .smartShuffleBurst) }
    }

    var smartShuffleSuggestionsAhead: Int {
        didSet { self.saveClamped(\.smartShuffleSuggestionsAhead, Self.smartShuffleSuggestionsAheadRange, .smartShuffleSuggestionsAhead) }
    }

    var hiddenPlayerBarControls: Set<PlayerBarControl> {
        didSet { self.save(self.hiddenPlayerBarControls.map(\.rawValue).sorted(), .hiddenPlayerBarControls) }
    }

    var hiddenYouTubePlayerBarControls: Set<YouTubePlayerBarControl> {
        didSet { self.save(self.hiddenYouTubePlayerBarControls.map(\.rawValue).sorted(), .hiddenYouTubePlayerBarControls) }
    }

    var collapsedSidebarSections: Set<SidebarSection> {
        didSet { self.save(self.collapsedSidebarSections.map(\.rawValue).sorted(), .collapsedSidebarSections) }
    }

    private var enabledServices: [String: Bool] {
        didSet { self.save(self.enabledServices, .enabledServices) }
    }

    var defaultLaunchPage: LaunchPage {
        didSet { self.save(self.defaultLaunchPage.rawValue, .defaultLaunchPage) }
    }

    var mediaControlStyle: MediaControlStyle {
        didSet { self.save(self.mediaControlStyle.rawValue, .mediaControlStyle) }
    }

    var transitionStyle: NativeTrackTransition.Style {
        didSet { self.save(self.transitionStyle.rawValue, .transitionStyle) }
    }

    var crossfadeSeconds: Int {
        didSet { self.saveClamped(\.crossfadeSeconds, NativeTrackTransition.secondsRange, .crossfadeSeconds) }
    }

    var nativeTransition: NativeTrackTransition {
        self.transitionStyle == .gapless ? .gapless : NativeTrackTransition(style: self.transitionStyle, seconds: self.crossfadeSeconds)
    }

    var playbackAudioQuality: PlaybackAudioQuality {
        didSet { self.save(self.playbackAudioQuality.rawValue, .playbackAudioQuality) }
    }

    func nativeAudioQuality(equalizerEnabled: Bool) -> PlaybackAudioQuality? {
        equalizerEnabled ? nil : self.playbackAudioQuality
    }

    var showNowPlayingNotifications: Bool {
        didSet { self.save(self.showNowPlayingNotifications, .showNowPlayingNotifications) }
    }

    var hapticFeedbackEnabled: Bool {
        didSet { self.save(self.hapticFeedbackEnabled, .hapticFeedbackEnabled) }
    }

    var scrobblePercentThreshold: Double {
        didSet { self.save(self.scrobblePercentThreshold, .scrobblePercentThreshold) }
    }

    var scrobbleMinSeconds: TimeInterval {
        didSet { self.save(self.scrobbleMinSeconds, .scrobbleMinSeconds) }
    }

    var syncedLyricsEnabled: Bool {
        didSet { self.save(self.syncedLyricsEnabled, .syncedLyricsEnabled) }
    }

    var romanizationEnabled: Bool {
        didSet { self.save(self.romanizationEnabled, .romanizationEnabled) }
    }

    var keepMiniPlayerOnTop: Bool {
        didSet { self.save(self.keepMiniPlayerOnTop, .keepMiniPlayerOnTop) }
    }

    var keepYouTubeVideoOnTop: Bool {
        didSet { self.save(self.keepYouTubeVideoOnTop, .keepYouTubeVideoOnTop) }
    }

    var smartShuffleEnabled: Bool {
        didSet { self.save(self.smartShuffleEnabled, .smartShuffleEnabled) }
    }

    var popOutVideoOnNavigateAway: Bool {
        didSet { self.save(self.popOutVideoOnNavigateAway, .popOutVideoOnNavigateAway) }
    }

    var autoAdvanceShorts: Bool {
        didSet { self.save(self.autoAdvanceShorts, .autoAdvanceShorts) }
    }

    var hideYouTubeShorts: Bool {
        didSet { self.save(self.hideYouTubeShorts, .hideYouTubeShorts) }
    }

    var showYouTubeShorts: Bool {
        get { !self.hideYouTubeShorts }
        set { self.hideYouTubeShorts = !newValue }
    }

    var swipeToGoBackEnabled: Bool {
        didSet { self.save(self.swipeToGoBackEnabled, .swipeToGoBackEnabled) }
    }

    var showYouTubeControlsOnVideo: Bool {
        didSet { self.save(self.showYouTubeControlsOnVideo, .showYouTubeControlsOnVideo) }
    }

    var deepColorMatchEnabled: Bool {
        didSet { self.save(self.deepColorMatchEnabled, .deepColorMatchEnabled) }
    }

    var matchesHomeBackground: Bool {
        didSet { self.save(self.matchesHomeBackground, .matchesHomeBackground) }
    }

    var backgroundStyle: ColorMatchStyle {
        didSet { self.save(self.backgroundStyle.rawValue, .backgroundStyle) }
    }

    var progressiveBlurEnabled: Bool {
        didSet { self.save(self.progressiveBlurEnabled, .progressiveBlurEnabled) }
    }

    var useLegacyMacOS15UI: Bool {
        didSet { self.save(self.useLegacyMacOS15UI, .useLegacyMacOS15UI) }
    }

    init(defaults: UserDefaults = .standard, applyLocalization: ((String?) -> Void)? = nil) {
        self.defaults = defaults
        let load = Loader(defaults: defaults)
        self.applyLocalization = applyLocalization ?? load.applyLocalization
        self.appearance = load.raw(.appearance, .system)
        let experience = load.raw(.appExperience, AppExperience.both)
        (self.appExperience, self.appSource) = (experience, load.source(for: experience))
        self.contentLanguage = load.raw(.contentLanguage, .system)
        self.defaultLaunchPage = load.raw(.defaultLaunchPage, .home)
        self.mediaControlStyle = load.raw(.mediaControlStyle, .nextPreviousTrack)
        self.transitionStyle = load.raw(.transitionStyle, .gapless)
        self.crossfadeSeconds = load.clamped(.crossfadeSeconds, 5, NativeTrackTransition.secondsRange)
        self.playbackAudioQuality = load.raw(.playbackAudioQuality, .auto)
        self.showNowPlayingNotifications = load.value(.showNowPlayingNotifications, true)
        self.hapticFeedbackEnabled = load.value(.hapticFeedbackEnabled, true)
        self.rememberPlaybackSettings = load.value(.rememberPlaybackSettings, false)
        self.scrobblePercentThreshold = load.value(.scrobblePercentThreshold, 0.5)
        self.scrobbleMinSeconds = load.value(.scrobbleMinSeconds, 240)
        self.syncedLyricsEnabled = load.value(.syncedLyricsEnabled, true)
        self.romanizationEnabled = load.value(.romanizationEnabled, true)
        self.keepMiniPlayerOnTop = load.value(.keepMiniPlayerOnTop, false)
        self.keepYouTubeVideoOnTop = load.value(.keepYouTubeVideoOnTop, false)
        self.smartShuffleEnabled = load.value(.smartShuffleEnabled, true)
        self.smartShuffleSuggestEveryN = load.clamped(.smartShuffleSuggestEveryN, 3, Self.smartShuffleSuggestEveryNRange)
        self.smartShuffleBurst = load.clamped(.smartShuffleBurst, 1, Self.smartShuffleBurstRange)
        self.smartShuffleSuggestionsAhead = load.clamped(.smartShuffleSuggestionsAhead, 20, Self.smartShuffleSuggestionsAheadRange)
        self.popOutVideoOnNavigateAway = load.value(.popOutVideoOnNavigateAway, true)
        self.autoAdvanceShorts = load.value(.autoAdvanceShorts, true)
        self.hideYouTubeShorts = load.value(.hideYouTubeShorts, false)
        self.showYouTubeControlsOnVideo = load.value(.showYouTubeControlsOnVideo, false)
        self.swipeToGoBackEnabled = load.value(.swipeToGoBackEnabled, true)
        self.hiddenPlayerBarControls = load.set(.hiddenPlayerBarControls)
        self.hiddenYouTubePlayerBarControls = load.set(.hiddenYouTubePlayerBarControls)
        self.collapsedSidebarSections = load.set(.collapsedSidebarSections)
        self.enabledServices = load.enabledServices()
        self.backgroundStyle = load.backgroundStyle()
        self.deepColorMatchEnabled = load.value(.deepColorMatchEnabled, false)
        self.matchesHomeBackground = load.value(.matchesHomeBackground, false)
        self.progressiveBlurEnabled = load.value(.progressiveBlurEnabled, false)
        self.useLegacyMacOS15UI = load.debugFlag(.useLegacyMacOS15UI)
        self.applyLocalization(self.contentLanguage.languageCode)
    }

    var lastFMEnabled: Bool {
        get { self.isServiceEnabled("Last.fm") }
        set { self.setServiceEnabled("Last.fm", newValue) }
    }

    var launchNavigationItem: NavigationItem {
        self.defaultLaunchPage.navigationItem
    }

    func isServiceEnabled(_ serviceName: String) -> Bool {
        self.enabledServices[serviceName] ?? false
    }

    func setServiceEnabled(_ serviceName: String, _ enabled: Bool) {
        self.enabledServices[serviceName] = enabled
    }

    private func save(_ value: some Any, _ key: Key) {
        self.defaults.set(value, forKey: key.name)
    }

    private func saveClamped(_ keyPath: ReferenceWritableKeyPath<SettingsManager, Int>, _ range: ClosedRange<Int>, _ key: Key) {
        let clamped = self[keyPath: keyPath].clamped(to: range)
        if clamped != self[keyPath: keyPath] {
            self[keyPath: keyPath] = clamped
        }
        self.save(clamped, key)
    }
}

private struct Loader {
    let defaults: UserDefaults

    @MainActor func applyLocalization(_ language: String?) {
        if self.defaults === UserDefaults.standard {
            AppLocalization.setLanguage(language)
        }
    }

    func value<Value>(_ key: SettingsManager.Key, _ fallback: Value) -> Value {
        self.defaults.object(forKey: key.name) as? Value ?? fallback
    }

    func raw<Value: RawRepresentable<String>>(_ key: SettingsManager.Key, _ fallback: Value) -> Value {
        self.defaults.string(forKey: key.name).flatMap(Value.init(rawValue:)) ?? fallback
    }

    func source(for experience: AppExperience) -> AppSource {
        let source = experience.resolvedSource(for: self.raw(.appSource, .music))
        self.defaults.set(source.rawValue, forKey: SettingsManager.Key.appSource.name)
        return source
    }

    func debugFlag(_ key: SettingsManager.Key) -> Bool {
        #if DEBUG
            self.value(key, false)
        #else
            false
        #endif
    }

    func clamped(_ key: SettingsManager.Key, _ fallback: Int, _ range: ClosedRange<Int>) -> Int {
        self.value(key, fallback).clamped(to: range)
    }

    func set<Control: RawRepresentable<String>>(_ key: SettingsManager.Key) -> Set<Control> {
        Set((self.defaults.stringArray(forKey: key.name) ?? []).compactMap(Control.init(rawValue:)))
    }

    func backgroundStyle() -> ColorMatchStyle {
        let key = SettingsManager.Key.backgroundStyle.name
        if self.defaults.object(forKey: key) != nil {
            return self.raw(.backgroundStyle, .still)
        }
        let legacyStyle = self.defaults.string(forKey: SettingsManager.Key.ambientBackdropStyle.name)
        let ambient = self.value(.ambientBackdropEnabled, ["soft", "glow", "live"].contains(legacyStyle ?? ""))
        let enabledKey = SettingsManager.Key.deepColorMatchEnabled.name
        if self.defaults.object(forKey: enabledKey) == nil, ambient {
            self.defaults.set(true, forKey: enabledKey)
        }
        let style: ColorMatchStyle = if ambient, legacyStyle == "live" {
            .live
        } else if self.value(.animatesBackground, false) || (ambient && legacyStyle == "glow") {
            .animated
        } else {
            .still
        }
        self.defaults.set(style.rawValue, forKey: key)
        return style
    }

    func enabledServices() -> [String: Bool] {
        if let stored = self.defaults.dictionary(forKey: SettingsManager.Key.enabledServices.name) as? [String: Bool] {
            return stored
        }
        let legacyKey = SettingsManager.Key.lastFMEnabled.name
        guard let legacy = self.defaults.object(forKey: legacyKey) as? Bool else { return [:] }
        self.defaults.set(["Last.fm": legacy], forKey: SettingsManager.Key.enabledServices.name)
        self.defaults.removeObject(forKey: legacyKey)
        return ["Last.fm": legacy]
    }
}

private extension Int {
    func clamped(to range: ClosedRange<Int>) -> Int {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
