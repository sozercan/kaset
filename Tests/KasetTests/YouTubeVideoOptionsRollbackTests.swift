import Foundation
import Testing
@testable import Kaset

@Suite("YouTube video option rollback", .serialized, .tags(.service))
@MainActor
struct YouTubeVideoOptionsRollbackTests {
    private let client = MockYouTubeClient()
    private let player = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController(), shouldPopOutOnNavigateAway: { true })

    private func play(_ id: String) {
        self.player.play(video: MockYouTubeClient.makeVideo(videoId: id))
    }

    @Test("A rating that fails after the video changed leaves the new video alone")
    func lateRatingFailure() async {
        self.player.youtubeClient = self.client
        self.play("a")
        self.client.errors["rate(a,like)"] = URLError(.timedOut)
        self.client.gate = { call in
            guard call == "rate(a,like)" else { return }
            self.play("b")
            await self.player.options.toggleDislike()
        }
        await self.player.options.toggleLike()
        #expect(self.player.options.rating == .dislike)
    }

    @Test("A Watch Later edit that fails after the video changed leaves the new video alone")
    func lateWatchLaterFailure() async {
        self.player.youtubeClient = self.client
        self.play("a")
        await self.player.options.toggleWatchLater()
        self.client.errors["watchLater(false,a)"] = URLError(.timedOut)
        self.client.gate = { call in
            guard call == "watchLater(false,a)" else { return }
            self.play("b")
        }
        await self.player.options.toggleWatchLater()
        #expect(!self.player.options.isInWatchLater)
    }
}
