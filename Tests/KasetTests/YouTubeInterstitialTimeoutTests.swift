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

    @Test("A sign-in interstitial holds the loading timeout until the video page commits")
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
}
