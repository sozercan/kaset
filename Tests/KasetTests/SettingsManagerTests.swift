import Foundation
import Testing
@testable import Kaset

@MainActor
struct IsolatedSettings {
    let defaults: UserDefaults
    private let suiteName = "SettingsManagerTests.\(UUID().uuidString)"

    init() throws {
        self.defaults = try #require(UserDefaults(suiteName: self.suiteName))
    }

    func make() -> SettingsManager {
        SettingsManager(defaults: self.defaults, applyLocalization: { _ = $0 })
    }

    func set(_ value: Any, _ key: SettingsManager.Key) {
        self.defaults.set(value, forKey: key.name)
    }

    func stored(_ key: SettingsManager.Key) -> Any? {
        self.defaults.object(forKey: key.name)
    }

    func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }
}

@Suite(.serialized, .tags(.service))
@MainActor
struct SettingsManagerTests {
    @Test("Show Shorts inverts the existing preference without losing auto-advance")
    func shortsVisibility() throws {
        let settings = try IsolatedSettings()
        defer { settings.tearDown() }
        settings.set(true, .hideYouTubeShorts)
        settings.set(false, .autoAdvanceShorts)
        let manager = settings.make()
        #expect(!manager.showYouTubeShorts)
        manager.showYouTubeShorts = true
        #expect(settings.stored(.hideYouTubeShorts) as? Bool == false)
        #expect(!settings.make().autoAdvanceShorts)
        let videos = [MockYouTubeClient.makeVideo(videoId: "short", isShort: true), MockYouTubeClient.makeVideo(videoId: "regular")]
        #expect(videos.forDiscovery(showShorts: manager.showYouTubeShorts) == videos)
        manager.showYouTubeShorts = false
        #expect(videos.forDiscovery(showShorts: manager.showYouTubeShorts).map(\.videoId) == ["regular"])
        #expect(!settings.make().showYouTubeShorts)
    }

    @Test("Launch pages map to sidebar items, with Last Used opening Home")
    func launchPages() {
        let expected: [SettingsManager.LaunchPage: NavigationItem] = [
            .home: .home, .explore: .explore, .charts: .charts, .moodsAndGenres: .moodsAndGenres,
            .newReleases: .newReleases, .likedMusic: .likedMusic, .playlists: .library, .lastUsed: .home,
        ]
        #expect(SettingsManager.LaunchPage.allCases.count == expected.count)
        for (page, item) in expected {
            #expect(page.navigationItem == item)
        }
        #expect(SettingsManager.LaunchPage.moodsAndGenres.displayName == "Moods & Genres")
        #expect(SettingsManager.LaunchPage.lastUsed.displayName == "Last Used")
    }

    @Test("Option display names")
    func displayNames() {
        #expect(SettingsManager.MediaControlStyle.skipForwardBackward.displayName == "Skip Forward/Backward")
        #expect(SettingsManager.MediaControlStyle.nextPreviousTrack.displayName == "Next/Previous Track")
    }

    @Test("Music defaults to native playback even after an earlier opt-out", arguments: [false, true])
    func nativePlayback(previouslyDisabled: Bool) throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        if previouslyDisabled {
            isolated.defaults.set(false, forKey: "settings.nativeAudioEnabled")
        }
        let manager = isolated.make()
        #expect(manager.nativeAudioQuality(equalizerEnabled: false) == .auto)
        manager.playbackAudioQuality = .low
        #expect(manager.nativeAudioQuality(equalizerEnabled: true) == nil)
        #expect(manager.nativeAudioQuality(equalizerEnabled: false) == .low)
    }

    @Test("Fresh settings use the documented defaults")
    func defaults() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        let manager = isolated.make()

        #expect(manager.showNowPlayingNotifications)
        #expect(manager.hapticFeedbackEnabled)
        #expect(!manager.rememberPlaybackSettings)
        #expect(manager.playbackAudioQuality == .auto)
        #expect(manager.popOutVideoOnNavigateAway)
        #expect(manager.autoAdvanceShorts)
        #expect(!manager.hideYouTubeShorts)
        #expect(manager.swipeToGoBackEnabled)
        #expect(!manager.showYouTubeControlsOnVideo)
        #expect(!manager.keepYouTubeVideoOnTop)
        #expect(manager.mediaControlStyle == .nextPreviousTrack)
        #expect(manager.hiddenPlayerBarControls.isEmpty)
        #expect(manager.hiddenYouTubePlayerBarControls.isEmpty)
        #expect(manager.launchNavigationItem == .home)
    }

    @Test(
        "Boolean settings persist under their stable keys and reload",
        arguments: [
            SettingsManager.Key.popOutVideoOnNavigateAway, .autoAdvanceShorts, .hideYouTubeShorts, .swipeToGoBackEnabled,
            .showYouTubeControlsOnVideo, .keepYouTubeVideoOnTop,
        ]
    )
    func booleanPersistence(key: SettingsManager.Key) throws {
        let keyPath: ReferenceWritableKeyPath<SettingsManager, Bool> = switch key {
        case .popOutVideoOnNavigateAway: \.popOutVideoOnNavigateAway
        case .autoAdvanceShorts: \.autoAdvanceShorts
        case .hideYouTubeShorts: \.hideYouTubeShorts
        case .swipeToGoBackEnabled: \.swipeToGoBackEnabled
        case .showYouTubeControlsOnVideo: \.showYouTubeControlsOnVideo
        default: \.keepYouTubeVideoOnTop
        }
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        let manager = isolated.make()

        #expect(key.name == "settings.\(key.rawValue)")
        for value in [!manager[keyPath: keyPath], manager[keyPath: keyPath]] {
            manager[keyPath: keyPath] = value
            #expect(isolated.stored(key) as? Bool == value)
            #expect(isolated.make()[keyPath: keyPath] == value)
        }
    }

    @Test("Hidden player bar controls persist per source and ignore unknown values")
    func hiddenPlayerBarControls() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        let manager = isolated.make()

        manager.hiddenPlayerBarControls = [.lyrics, .shuffle]
        manager.hiddenPlayerBarControls.remove(.lyrics)
        manager.hiddenYouTubePlayerBarControls = [.captions, .volume]
        let reloaded = isolated.make()
        #expect(reloaded.hiddenPlayerBarControls == [.shuffle])
        #expect(reloaded.hiddenYouTubePlayerBarControls == [.captions, .volume])

        isolated.set(["queue", "removedControl"], .hiddenPlayerBarControls)
        #expect(isolated.make().hiddenPlayerBarControls == [.queue])
    }

    @Test("Collapsed sidebar sections persist and start expanded")
    func collapsedSidebarSections() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        let manager = isolated.make()
        #expect(manager.collapsedSidebarSections.isEmpty)

        manager.collapsedSidebarSections = [.discover, .videoCollection]
        manager.collapsedSidebarSections.remove(.discover)
        #expect(isolated.make().collapsedSidebarSections == [.videoCollection])

        isolated.set(["playlists", "removedSection"], .collapsedSidebarSections)
        #expect(isolated.make().collapsedSidebarSections == [.playlists])
    }

    @Test("Playback options width matches the visible button count")
    func playbackOptionsWidth() {
        #expect(PlayerBarLayout.playbackOptionsWidth(visibleCount: PlayerBarControl.playbackOptions.count) == 142)
        #expect(PlayerBarLayout.playbackOptionsWidth(visibleCount: 1) == 40)
        #expect(PlayerBarLayout.playbackOptionsWidth(visibleCount: 0) == 2)
    }

    @Test("Disabling rememberPlaybackSettings clears persisted values")
    func disablingRememberPlaybackSettingsClearsValues() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        let manager = isolated.make()
        isolated.defaults.set(true, forKey: "playerShuffleEnabled")
        isolated.defaults.set("all", forKey: "playerRepeatMode")

        manager.rememberPlaybackSettings = true
        manager.rememberPlaybackSettings = false

        #expect(isolated.defaults.object(forKey: "playerShuffleEnabled") == nil)
        #expect(isolated.defaults.object(forKey: "playerRepeatMode") == nil)
    }

    @Test("Launch navigation item follows the default launch page")
    func launchNavigationItem() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        let manager = isolated.make()

        manager.defaultLaunchPage = .likedMusic
        #expect(manager.launchNavigationItem == .likedMusic)
        #expect(isolated.stored(.defaultLaunchPage) as? String == "likedMusic")
        #expect(isolated.make().defaultLaunchPage == .likedMusic)
    }

    @Test("Smart shuffle values are clamped on load and on set")
    func smartShuffleClamping() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        isolated.set(99, .smartShuffleSuggestEveryN)
        let manager = isolated.make()
        #expect(manager.smartShuffleSuggestEveryN == 6)

        manager.smartShuffleSuggestionsAhead = 1
        #expect(manager.smartShuffleSuggestionsAhead == 5)
        #expect(isolated.stored(.smartShuffleSuggestionsAhead) as? Int == 5)
    }

    @Test("Legacy Last.fm flag migrates into enabled services")
    func lastFMMigration() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        isolated.set(true, .lastFMEnabled)

        #expect(isolated.make().lastFMEnabled)
        #expect(isolated.stored(.lastFMEnabled) == nil)
        #expect(isolated.stored(.enabledServices) as? [String: Bool] == ["Last.fm": true])
    }

    @Test("Content languages expose stable API codes in locale-code order")
    func contentLanguageCodes() {
        let expectedCodes = [
            "ar", "de", "en", "es", "fr", "id", "it", "ja", "ko", "nl", "pl", "pt", "ru", "sv", "tr", "uk",
            "zh-Hans", "zh-Hant",
        ]
        let languages = SettingsManager.ContentLanguage.allCases
        #expect(languages.first == .system)
        #expect(languages.dropFirst().compactMap(\.languageCode) == expectedCodes)
        #expect(SettingsManager.ContentLanguage.simplifiedChinese.apiLanguageCode == "zh-Hans")
        #expect(SettingsManager.ContentLanguage.traditionalChinese.apiLanguageCode == "zh-Hant")
        #expect(SettingsManager.ContentLanguage.system.apiLanguageCode
            == SettingsManager.ContentLanguage.system.apiLanguageCode(for: .current))
    }

    @Test(
        "System content language derives the API code from the locale",
        arguments: [("fr-FR", "fr"), ("pt-BR", "pt"), ("", "en"), ("zh-CN", "zh-Hans"), ("zh-TW", "zh-Hant"), ("zh-HK", "zh-Hant")]
    )
    func systemContentLanguage(localeIdentifier: String, expectedCode: String) {
        #expect(SettingsManager.ContentLanguage.system.apiLanguageCode(for: Locale(identifier: localeIdentifier)) == expectedCode)
    }

    @Test("Changing content language invalidates API cache and updates localization bundle")
    func changingContentLanguage() throws {
        let isolated = try IsolatedSettings()
        let manager = SettingsManager(defaults: isolated.defaults, applyLocalization: AppLocalization.setLanguage)
        let originalLanguage = SettingsManager.shared.contentLanguage
        defer {
            APICache.shared.invalidateAll()
            AppLocalization.setLanguage(originalLanguage.languageCode)
            isolated.tearDown()
        }

        manager.contentLanguage = .english
        #expect(SettingsManager.PlaybackAudioQuality.allCases.map(\.displayName) == ["Auto", "Low", "Normal", "High"])
        APICache.shared.set("browse:test-home", ["title": "Home"] as JSON, ttl: 60)
        #expect(APICache.shared.get("browse:test-home", as: JSON.self) != nil)

        manager.contentLanguage = .korean
        #expect(APICache.shared.get("browse:test-home", as: JSON.self) == nil)
        #expect(SettingsManager.PlaybackAudioQuality.allCases.map(\.displayName) == ["자동", "낮음", "보통", "높음"])
        #expect(AppLocalization.bundle.localizedString(forKey: "Home", value: nil, table: nil) == "홈")
    }
}
