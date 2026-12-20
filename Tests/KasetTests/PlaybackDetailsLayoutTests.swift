import SwiftUI
import Testing
@testable import Kaset

@Suite("Playback Details layout", .serialized)
@MainActor
struct PlaybackDetailsLayoutTests {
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
