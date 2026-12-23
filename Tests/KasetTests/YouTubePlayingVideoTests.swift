import Foundation
import Testing
@testable import Kaset

@Suite("YouTube playing video", .serialized, .tags(.service), .timeLimit(.minutes(1)))
@MainActor
struct YouTubePlayingVideoTests {
    private let controller = MockYouTubeWatchPlaybackController()
    private let player: YouTubePlayerService

    init() {
        self.player = YouTubePlayerService(playbackController: self.controller, shouldPopOutOnNavigateAway: { true })
    }

    @Test("A linked video learns its title and channel from the page and its watch data")
    func linkLearnsDetails() async {
        let client = MockYouTubeClient()
        client.watchNextData = WatchNextData(videoTitle: "Watch title", channel: YouTubeChannel(channelId: "UClinked", name: "Linked channel"))
        self.player.play(video: YouTubePlayingVideo(videoId: "linked"))
        #expect(self.player.currentVideo?.title == nil)

        self.player.playback.update(playbackSample("linked", configure: { $0.title = "Page title" }))
        #expect(self.player.currentVideo?.displayTitle == "Page title")

        let model = YouTubeWatchViewModel(video: YouTubePlayingVideo(videoId: "linked"), client: client)
        await model.load()
        YouTubeWatchPlaybackLifecycle.synchronizeLoadedData(videoId: "linked", player: self.player, data: model.data)
        #expect(model.video.title == "Watch title")
        #expect(self.player.currentVideo?.title == "Watch title")
        #expect(self.player.currentVideo?.channelName == "Linked channel")
        #expect(self.player.currentVideo?.channelId == "UClinked")
    }

    @Test("Restarting the current video keeps what is already known about it")
    func restartKeepsCompanionData() {
        self.player.play(video: YouTubePlayingVideo(videoId: "a"))
        self.player.setUpNext([MockYouTubeClient.makeVideo(videoId: "b")])
        self.player.options.setChapters([YouTubeChapter(videoId: "a", title: "Intro", startTime: 0)])
        YouTubeWatchPlaybackLifecycle.openLink(.init(videoId: "a", startAt: 30), player: self.player, usesCookieFreeDataStore: false)

        #expect(self.controller.loads.map(\.resumeAt) == [nil, 30])
        #expect(self.player.upNext.map(\.videoId) == ["b"])
        #expect(self.player.options.chapters.map(\.title) == ["Intro"])
    }

    @Test("A page that moves to another video drops the previous channel")
    func driftDropsChannel() {
        self.player.play(video: .init(MockYouTubeClient.makeVideo(videoId: "a", channelName: "First", channelId: "UCfirst")))
        self.player.playback.update(playbackSample("a"))
        self.player.playback.update(playbackSample("b", configure: { $0.title = "Next" }))

        #expect(self.player.currentVideo?.title == "Next")
        #expect(self.player.currentVideo?.channelName == nil)
        #expect(self.player.currentVideo?.channelId == nil)
    }

    @Test("A stale LIVE badge does not outlive the player's report")
    func staleLiveBadge() {
        self.player.play(video: .init(MockYouTubeClient.makeVideo(videoId: "a", isLive: true)))
        self.player.playback.update(playbackSample("a", configure: { $0.isLive = false }))

        #expect(!self.player.isLive)
        self.player.seek(to: 100)
        #expect(self.player.watchConclusion != nil)
    }
}
