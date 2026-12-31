import Foundation
import Testing
@testable import Kaset

@Suite("YouTube interstitial timeout", .serialized, .tags(.service))
@MainActor
struct YouTubeInterstitialTimeoutTests {
    private let controller = MockYouTubeWatchPlaybackController()
    private let sut: YouTubePlayerService

    init() {
        self.sut = YouTubePlayerService(
            playbackController: self.controller,
            shouldPopOutOnNavigateAway: { true },
            playbackLoadingTimeout: .milliseconds(50)
        )
    }

    @Test("A visible sign-in page holds the timeout until the next navigation starts")
    func interstitialHoldsLoadingTimeout() async throws {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        self.sut.playback.interstitialChanged(isShown: true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(self.sut.playback.phase == .loading)
        #expect(self.controller.count("cancelLoad") == 0)

        self.sut.playback.interstitialChanged(isShown: false)
        try await waitUntil { self.sut.playback.phase == .deferred }
        #expect(self.controller.count("cancelLoad") == 1)
    }

    @Test("Background redirects keep a timeout while sign-in and consent wait for the user")
    func interactivePages() {
        let interactive = { WebPlaybackDocumentGeneration.isInteractiveInterstitial(URL(string: $0)) }
        #expect(interactive("https://accounts.google.com/v3/signin/identifier"))
        #expect(interactive("https://consent.youtube.com/m"))
        #expect(!interactive("https://accounts.youtube.com/accounts/SetSID"))
        #expect(!interactive("https://accounts.google.com.br/accounts/SetSID"))
    }

    @Test("A navigation stalled before revealing sign-in still times out")
    func unrevealedPageTimesOut() async throws {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        for _ in 0 ..< 12 {
            self.sut.playback.interstitialChanged(isShown: false)
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(self.sut.playback.phase == .deferred)
        #expect(self.controller.count("cancelLoad") == 1)
    }
}
