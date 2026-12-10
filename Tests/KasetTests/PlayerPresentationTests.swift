import Foundation
import Testing
@testable import Kaset

@Suite("Player presentation", .serialized, .tags(.service))
@MainActor
struct PlayerPresentationTests {
    @Test("Closing a mini player opened from the main window asks to restore it once")
    func miniPlayerRestoresMainWindow() {
        let player = PlayerService()
        player.presentation.openMiniPlayer(mode: .switchFromMainWindow)
        #expect(player.isMiniPlayerVisible)

        #expect(player.presentation.toggleMiniPlayer(mode: .switchFromMainWindow))
        #expect(!player.isMiniPlayerVisible)
        #expect(player.presentation.consumeMiniPlayerMainWindowRestoreRequest())
        #expect(!player.presentation.consumeMiniPlayerMainWindowRestoreRequest())

        player.presentation.openMiniPlayer()
        #expect(!player.presentation.closeMiniPlayer())
    }

    @Test("Mini player panel toggles between compact and expanded, leaving lyrics for expanded")
    func panelToggle() {
        let player = PlayerService()
        player.miniPlayerPanel = .lyrics
        player.presentation.toggleMiniPlayerPanel()
        #expect(player.miniPlayerPanel == .expanded)
        player.presentation.toggleMiniPlayerPanel()
        #expect(player.miniPlayerPanel == .compact)
    }

    @Test("Artist navigation requests are consumed once")
    func artistNavigation() throws {
        let player = PlayerService()
        player.presentation.requestArtistNavigation()
        let request = try #require(player.artistNavigationRequest)
        #expect(!player.presentation.consumeArtistNavigationRequest(UUID()))
        #expect(player.presentation.consumeArtistNavigationRequest(request))
        #expect(player.artistNavigationRequest == nil)
    }

    @Test("A track change closes video mode except right after the video window opens")
    func trackChangeClosesVideo() async {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        harness.player.showVideo = true
        harness.player.presentation.videoWindowDidOpen()
        await harness.player.play(song: TestFixtures.makeSong(id: "a"))
        #expect(harness.player.showVideo)

        harness.player.presentation.videoWindowDidClose()
        await harness.player.play(song: TestFixtures.makeSong(id: "b"))
        #expect(!harness.player.showVideo)
    }
}
