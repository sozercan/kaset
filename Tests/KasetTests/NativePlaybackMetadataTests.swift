import Foundation
import Testing
@testable import Kaset

@Suite("Native playback metadata", .serialized, .tags(.service))
@MainActor
struct NativePlaybackMetadataTests {
    private let harness = PlayerHarness()

    private var player: PlayerService {
        self.harness.player
    }

    private static func song(_ id: String, type: MusicVideoType?, hasVideo: Bool = false, likeStatus: LikeStatus? = nil) -> Song {
        var song = TestFixtures.makeSong(id: id, duration: 200)
        song.musicVideoType = type
        song.hasVideo = hasVideo
        song.likeStatus = likeStatus
        song.feedbackTokens = FeedbackTokens(add: "add-\(id)", remove: "remove-\(id)")
        return song
    }

    @Test("Official music videos and audio tracks with a linked music video have video content")
    func videoContentFollowsMetadata() {
        #expect(Self.song("omv", type: .omv).hasVideoContent)
        #expect(Self.song("linked", type: .atv, hasVideo: true).hasVideoContent)
        #expect(!Self.song("atv", type: .atv).hasVideoContent)
        #expect(!Self.song("unknown", type: nil).hasVideoContent)
    }

    @Test("A saved entry whose linked-video state is unknown fetches it once and enables the Video button")
    func unknownLinkedVideoStateIsFetched() async {
        defer { self.harness.tearDown() }
        self.harness.client.playback.songResponses["a"] = Self.song("a", type: .atv, hasVideo: true)
        var saved = Self.song("a", type: .atv)
        saved.hasVideo = nil
        await self.player.playQueue([saved], startingAt: 0)

        #expect(await eventually { self.player.currentTrackHasVideo })
        #expect(self.player.queueEntries.first?.song.hasVideo == true)
        #expect(self.harness.client.playback.getSongVideoIds == ["a"])
    }

    @Test("Starting a track sets video availability from its metadata")
    func trackStartUsesNativeVideoAvailability() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue([Self.song("atv", type: .atv), Self.song("omv", type: .omv), Self.song("linked", type: .atv, hasVideo: true)], startingAt: 0)
        #expect(!self.player.currentTrackHasVideo)

        await self.player.next()
        #expect(self.player.currentTrackHasVideo)

        await self.player.next()
        #expect(self.player.currentTrackHasVideo)
        #expect(self.harness.client.playback.getSongVideoIds.isEmpty)
    }

    @Test("Page state updates do not change like status or video availability")
    func stateUpdatesIgnoreScrapedMetadata() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue([Self.song("a", type: .atv, likeStatus: .indifferent)], startingAt: 0)
        self.harness.send([
            "type": "STATE_UPDATE", "videoId": "a", "isPlaying": true, "progress": 1, "duration": 200,
            "hasReadyMedia": true, "likeStatus": "LIKE", "hasVideo": true,
        ])

        #expect(self.player.state == .playing)
        #expect(self.player.currentTrackLikeStatus == .indifferent)
        #expect(!self.player.currentTrackHasVideo)
    }

    @Test("Replaying a fetched queue entry keeps its video availability without another request")
    func replayedEntryKeepsFetchedVideoType() async {
        defer { self.harness.tearDown() }
        self.harness.client.playback.songResponses["a"] = Self.song("a", type: .omv)
        await self.player.playQueue([TestFixtures.makeSong(id: "a", duration: 200), Self.song("b", type: .atv)], startingAt: 0)
        #expect(await eventually { self.player.currentTrackHasVideo })

        await self.player.next()
        #expect(!self.player.currentTrackHasVideo)
        await self.player.playFromQueue(at: 0)

        #expect(self.player.currentTrack?.videoId == "a")
        #expect(self.player.currentTrackHasVideo)
        #expect(self.harness.client.playback.getSongVideoIds == ["a"])
    }

    @Test("A duplicate queue entry gets the fetched video type along with the shared tokens")
    func duplicateEntryKeepsFetchedVideoType() async {
        defer { self.harness.tearDown() }
        self.harness.client.playback.songResponses["a"] = Self.song("a", type: .omv)
        let entry = TestFixtures.makeSong(id: "a", duration: 200)
        await self.player.playQueue([entry, Self.song("b", type: .atv), entry], startingAt: 0)
        #expect(await eventually { self.player.currentTrackHasVideo })

        await self.player.playFromQueue(at: 2)

        #expect(self.player.currentIndex == 2)
        #expect(self.player.currentTrackHasVideo)
        #expect(self.harness.client.playback.getSongVideoIds == ["a"])
    }

    @Test("A gapless handoff to a track without account metadata fetches its like and video state")
    func handoffFetchesMissingMetadata() async {
        defer { self.harness.tearDown() }
        var fetched = Self.song("b", type: .omv, likeStatus: .like)
        fetched.title = "Fetched"
        self.harness.client.playback.songResponses["b"] = fetched
        var next = TestFixtures.makeSong(id: "b", duration: 200)
        next.musicVideoType = nil
        await self.player.playQueue([Self.song("a", type: .atv), next], startingAt: 0)
        self.harness.confirm()
        self.harness.send([
            "type": "QUEUE_INJECTION_RESULT", "videoId": "b", "success": true, "reason": "queue-readback-confirmed",
        ])

        self.harness.end()
        self.harness.confirm("b", progress: 1)

        #expect(self.player.currentTrack?.videoId == "b")
        #expect(await eventually { self.player.currentTrackLikeStatus == .like && self.player.currentTrackHasVideo })
        #expect(self.harness.client.playback.getSongVideoIds.contains("b"))
    }
}
