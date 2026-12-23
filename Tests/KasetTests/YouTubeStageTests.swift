import Foundation
import Testing
@testable import Kaset

@Suite("YouTube surface host", .serialized, .tags(.service), .timeLimit(.minutes(1)))
@MainActor
struct YouTubeStageTests {
    private let controller = MockYouTubeWatchPlaybackController()
    private let client = MockYouTubeClient()
    private let popsOut = MutableBox(true)
    private let player: YouTubePlayerService
    private let store: YouTubeViewModelStore

    init() {
        let popsOut = self.popsOut
        self.player = YouTubePlayerService(playbackController: self.controller, shouldPopOutOnNavigateAway: { popsOut.value })
        self.player.youtubeClient = self.client
        self.store = YouTubeViewModelStore(client: self.client)
    }

    private static func video(_ id: String) -> YouTubePlayingVideo {
        YouTubePlayingVideo(MockYouTubeClient.makeVideo(videoId: id))
    }

    private static let lineup = YouTubeSurfacePage.shorts(["s1", "s2", "s3"].map { Self.video($0) })

    private func watch(_ id: String) {
        self.store.navigationPath = [.watch(Self.video(id))]
        self.player.pageDidAppear(.watch(Self.video(id)))
        self.player.play(video: Self.video(id))
        self.player.playback.update(playbackSample(id))
    }

    private func openShorts(_ id: String) {
        self.player.pageDidAppear(Self.lineup)
        self.player.play(video: Self.video(id))
        self.player.playback.update(playbackSample(id))
    }

    private func showPage(replacingPath: Bool = false) -> [String] {
        self.store.showPage(hosting: self.player.surface, playing: self.player.currentVideo, replacingPath: replacingPath)
        return self.store.navigationPath.map { route in
            guard case let .watch(video) = route else { return "" }
            return video.videoId
        }
    }

    @Test("A Short popped out before leaving Shorts pops back into a watch page")
    func popInAfterLeavingShorts() {
        self.openShorts("s1")
        self.player.popOutToWindow()
        self.player.pageDidDisappear(Self.lineup)
        #expect(self.player.surface == .floating)

        self.player.popIn()
        #expect(self.player.surface == .docked(.watchPage(videoId: "s1")))
        #expect(self.showPage() == ["s1"])
    }

    @Test("Popping in from Music opens one watch page however often it is pressed", arguments: [[], [YouTubeRoute.channel(channelId: "UCother")]])
    func popInFromMusic(path: [YouTubeRoute]) {
        self.watch("a")
        self.player.popOutToWindow()
        self.player.pageDidDisappear(.watch(Self.video("a")))
        self.store.navigationPath = path

        self.player.popIn()
        self.player.popIn()
        #expect(self.showPage(replacingPath: true) == ["a"])
        #expect(self.showPage(replacingPath: true) == ["a"])
        #expect(self.store.isTopPage(videoId: "a"))
        self.player.pageDidAppear(.watch(Self.video("a")))
        #expect(self.player.surface == .docked(.watchPage(videoId: "a")))
    }

    @Test("Next and Previous move through the Shorts pager without a watch page")
    func skipInsideShorts() async {
        self.client.watchNextData.related = [MockYouTubeClient.makeVideo(videoId: "related")]
        self.openShorts("s2")
        await self.player.skipForward()
        #expect(self.player.surface == .docked(.shorts(videoId: "s3")))
        await self.player.skipForward()
        #expect(self.player.currentVideo?.videoId == "s3")
        self.player.skipBackward()
        self.player.skipBackward()
        #expect(self.player.surface == .docked(.shorts(videoId: "s1")))
        self.player.skipBackward()
        #expect(self.controller.log.last == "recoverySeek(0.0,s1)")
        #expect(self.showPage().isEmpty)
        #expect(self.client.requestedWatchNextVideoIds.isEmpty)
    }

    @Test("A Short opened from a search result plays in the pager, not on a watch page")
    func openShortFromSearch() throws {
        let response = YouTubeFeedParser.search(YouTubeFeedItemTests.search([
            YouTubeFeedItemTests.short("s1"), YouTubeFeedItemTests.video("v1"), YouTubeFeedItemTests.short("s2"),
        ]))
        #expect(response.videos.map(\.videoId) == ["v1"])
        let page = YouTubeSurfacePage.shorts(response.shorts.map { YouTubePlayingVideo($0) })

        self.player.pageDidAppear(page)
        try self.player.play(video: YouTubePlayingVideo(#require(response.shorts.last)))
        #expect(self.player.surface == .docked(.shorts(videoId: "s2")))
        #expect(self.showPage().isEmpty)
    }

    @Test("A Short popped back in while its pager is still open returns to the pager")
    func popInToPager() {
        self.openShorts("s1")
        self.player.popOutToWindow()
        self.player.popIn()
        #expect(self.player.surface == .docked(.shorts(videoId: "s1")))
    }

    @Test("Leaving Shorts stops the Short docked there, also on a switch to Music", arguments: [false, true])
    func leavingShorts(switchesToMusic: Bool) {
        self.openShorts("s1")
        if switchesToMusic {
            self.player.parkForMusic()
        }
        self.player.pageDidDisappear(Self.lineup)
        #expect(self.player.currentVideo == nil)
        #expect(self.player.surface == .none)
        #expect(self.player.stage.page == nil)
    }

    @Test("Leaving a watch page pops out while playing, stops otherwise, and ignores other pages")
    func leavingWatchPage() {
        self.watch("a")
        self.player.pageDidDisappear(.watch(Self.video("other")))
        #expect(self.player.surface == .docked(.watchPage(videoId: "a")))

        self.player.pageDidDisappear(.watch(Self.video("a")))
        #expect(self.player.surface == .floating)

        self.player.pageDidAppear(.watch(Self.video("a")))
        self.popsOut.value = false
        self.player.pageDidDisappear(.watch(Self.video("a")))
        #expect(self.player.currentVideo == nil)
        #expect(self.player.surface == .none)
        #expect(self.controller.count("tearDown") == 1)
    }

    @Test("A switch to Music parks the video on its page and the page docks it on return")
    func parksForMusic() {
        self.watch("a")
        self.player.parkForMusic()
        self.player.pageDidDisappear(.watch(Self.video("a")))
        #expect(self.player.surface == .parked(.watchPage(videoId: "a")))
        #expect(self.controller.count("pause") == 1)
        #expect(self.showPage() == ["a"])

        self.player.pageDidAppear(.watch(Self.video("a")))
        #expect(self.player.surface == .docked(.watchPage(videoId: "a")))
    }

    @Test("Full view returns to the page and a floating window that goes full screen stays floating")
    func fullView() async {
        self.watch("a")
        self.player.enterFullView()
        #expect(self.player.surface == .fullView)
        #expect(self.player.isWindowFullscreen && !self.player.canFloatOnTop)

        self.player.setUpNext([MockYouTubeClient.makeVideo(videoId: "b")])
        await self.player.skipForward()
        #expect(self.player.surface == .fullView)
        self.player.windowFullscreenPhase = .windowed
        self.player.popIn()
        #expect(self.showPage() == ["a", "b"])

        self.player.popOutToWindow()
        self.player.enterFullView()
        #expect(self.player.surface == .floating)
        #expect(self.player.canFloatOnTop)
        self.player.windowFullscreenPhase = .fullscreen
        #expect(!self.player.canFloatOnTop)
    }

    @Test("A docked page follows the player to the next video, also when the page itself moved on", arguments: [false, true])
    func pageFollowsVideo(drifts: Bool) async {
        self.watch("a")
        self.player.setUpNext([MockYouTubeClient.makeVideo(videoId: "b")])
        if drifts {
            self.player.playback.update(playbackSample("b"))
        } else {
            await self.player.skipForward()
        }
        #expect(self.player.surface == .docked(.watchPage(videoId: "b")))
        #expect(self.showPage() == ["a", "b"])
        self.player.pageDidDisappear(.watch(Self.video("a")))
        #expect(self.player.surface == .docked(.watchPage(videoId: "b")))
    }

    @Test("A link opens a watch page, docks a floating video, and leaves a Short in its pager")
    func links() {
        self.watch("a")
        self.player.popOutToWindow()
        YouTubeWatchPlaybackLifecycle.openLink(.init(videoId: "a", startAt: nil), player: self.player, usesCookieFreeDataStore: false)
        #expect(self.player.surface == .docked(.watchPage(videoId: "a")))
        YouTubeWatchPlaybackLifecycle.openLink(.init(videoId: "b", startAt: nil), player: self.player, usesCookieFreeDataStore: false)
        #expect(self.showPage() == ["a", "b"])

        self.openShorts("s1")
        YouTubeWatchPlaybackLifecycle.openLink(.init(videoId: "s1", startAt: 5), player: self.player, usesCookieFreeDataStore: false)
        #expect(self.player.surface == .docked(.shorts(videoId: "s1")))
    }
}
