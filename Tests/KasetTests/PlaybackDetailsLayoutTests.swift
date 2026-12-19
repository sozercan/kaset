import SwiftUI
import Testing
@testable import Kaset

@Suite("Playback Details layout", .serialized)
@MainActor
struct PlaybackDetailsLayoutTests {
    @Test("The music player bar menu offers Playback Details unchecked with Native Audio")
    func playerBarMenu() throws {
        _ = NSApplication.shared
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        let settings = isolated.make()
        let title = PlayerBarControl.playbackDetails.displayName
        func menu() -> NSMenu {
            let menu = NSHostingMenu(rootView: MusicPlayerBarCustomizationMenu(settings: settings))
            menu.update()
            return menu
        }

        settings.hiddenPlayerBarControls.insert(.lyrics)
        let standard = menu()
        #expect(standard.item(withTitle: title) == nil)
        let reset = try #require(standard.item(withTitle: String(localized: "Show All Controls")))
        standard.performActionForItem(at: standard.index(of: reset))
        #expect(settings.hiddenPlayerBarControls == [.playbackDetails])

        settings.nativeAudioEnabled = true
        let controls = menu()
        let item = try #require(controls.item(withTitle: title))
        #expect(item.state == .off)
        #expect(item.isEnabled)
        controls.performActionForItem(at: controls.index(of: item))
        let updated = menu()
        let checked = try #require(updated.item(withTitle: title))
        #expect(checked.state == .on)
        #expect(isolated.make().hiddenPlayerBarControls.isEmpty)
        updated.performActionForItem(at: updated.index(of: checked))
        #expect(isolated.make().hiddenPlayerBarControls == [.playbackDetails])
    }

    @Test("A longer translated fallback reason wraps within the popover")
    func translatedReasonWraps() throws {
        let harness = PlayerHarness()
        let originalLanguage = SettingsManager.shared.contentLanguage
        defer {
            AppLocalization.setLanguage(originalLanguage.languageCode)
            harness.tearDown()
        }
        var load = MusicWebLoad(videoId: "test", startAt: 0, wantsPlayback: false)
        load.webReason = .noAAC
        harness.player.binding = .loaded(load)

        func size(_ language: String) throws -> CGSize {
            AppLocalization.setLanguage(language)
            let view = PlaybackDetails()
                .environment(harness.player)
                .environment(\.locale, Locale(identifier: language))
            let image = try #require(ImageRenderer(content: view).nsImage)
            return image.size
        }

        let english = try size("en")
        let spanish = try size("es")
        #expect(spanish.width == english.width)
        #expect(spanish.height > english.height)
    }
}
