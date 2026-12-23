import Foundation
import Testing
@testable import Kaset

@Suite("YouTube ratings", .serialized, .tags(.service), .timeLimit(.minutes(1)))
@MainActor
struct YouTubeRatingTests {
    private let client = MockYouTubeClient()
    private let player: YouTubePlayerService

    init() {
        self.player = YouTubePlayerService(playbackController: MockYouTubeWatchPlaybackController(), shouldPopOutOnNavigateAway: { false })
        self.player.youtubeClient = self.client
        self.player.play(video: YouTubePlayingVideo(videoId: "a"))
    }

    private func load(_ rating: YouTubeRating?) {
        YouTubeWatchPlaybackLifecycle.synchronizeLoadedData(videoId: "a", player: self.player, data: WatchNextData(rating: rating))
    }

    private static func page(likeStatus: String) -> JSON {
        ["contents": ["twoColumnWatchNextResults": ["results": ["results": ["contents": [["videoPrimaryInfoRenderer": [
            "videoActions": ["menuRenderer": ["topLevelButtons": [["segmentedLikeDislikeButtonViewModel": ["likeButtonViewModel": [
                "likeButtonViewModel": ["likeStatusEntity": ["key": "mock-key", "likeStatus": .string(likeStatus)]],
            ]]]]]],
        ]]]]]]]]
    }

    @Test("The watch page reports the video's rating and leaves an unfamiliar one unknown")
    func parsesRating() {
        #expect(WatchNextParser.parse(Self.page(likeStatus: "LIKE"), videoId: "a").rating == .like)
        #expect(WatchNextParser.parse(Self.page(likeStatus: "DISLIKE"), videoId: "a").rating == .dislike)
        #expect(WatchNextParser.parse(Self.page(likeStatus: "INDIFFERENT"), videoId: "a").rating == .neutral)
        #expect(WatchNextParser.parse(Self.page(likeStatus: "SOMETHING_NEW"), videoId: "a").rating == nil)
        #expect(WatchNextParser.parse([:], videoId: "a").rating == nil)
    }

    @Test("A video that is already liked shows as liked and Like removes the rating")
    func seedsRating() async {
        #expect(self.player.options.rating == nil)
        self.load(.like)
        #expect(self.player.options.rating == .like)
        await self.player.options.toggleRating(.like)
        #expect(self.player.options.rating == .neutral)
        #expect(self.client.calls == ["rate(a,neutral)"])
    }

    @Test("A late page load keeps the rating chosen meanwhile, and a failed one goes back to unknown")
    func choiceWinsOverLateLoad() async {
        self.client.error = URLError(.notConnectedToInternet)
        await self.player.options.toggleRating(.like)
        await self.player.options.toggleWatchLater()
        #expect(self.player.options.rating == nil)
        #expect(self.player.options.watchLater == nil)

        self.client.error = nil
        await self.player.options.toggleRating(.dislike)
        self.load(.neutral)
        #expect(self.player.options.rating == .dislike)
    }

    @Test("Another account's rating and Watch Later state are forgotten")
    func accountSwitchForgetsState() async {
        self.load(.like)
        await self.player.options.toggleWatchLater()
        #expect(self.player.options.watchLater == .saved)
        self.player.reloadCurrentVideoForIdentitySwitch()
        #expect(self.player.options.rating == nil)
        #expect(self.player.options.watchLater == nil)
        self.load(.neutral)
        #expect(self.player.options.rating == .neutral)
    }

    @Test("Reloading the same account's page keeps its rating")
    func restorationKeepsState() {
        self.load(.like)
        self.player.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: false, preservingIntent: true)
        self.player.playback.recoverAfterProcessTermination()
        #expect(self.player.options.rating == .like)
    }
}
