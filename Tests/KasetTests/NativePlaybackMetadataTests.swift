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

    private static func song(_ id: String, type: MusicVideoType?, hasVideo: Bool = false, likeStatus: LikeStatus? = .indifferent) -> Song {
        var song = TestFixtures.makeSong(id: id, duration: 200)
        song.musicVideoType = type
        song.videoAvailability = VideoAvailability(hasVideo)
        song.likeStatus = likeStatus
        song.feedbackTokens = FeedbackTokens(add: "add-\(id)", remove: "remove-\(id)")
        return song
    }

    private static func unresolved(_ id: String, type: MusicVideoType?) -> Song {
        var song = Self.song(id, type: type)
        song.videoAvailability = .unresolved
        return song
    }

    @Test("Video types have video content, audio tracks and podcasts do not; hasVideo is the fallback when the type is unknown")
    func videoContentFollowsMusicVideoType() {
        #expect(Self.song("omv", type: .omv).hasVideoContent)
        #expect(Self.song("ugc", type: .ugc).hasVideoContent)
        #expect(Self.song("official-source", type: .officialSourceMusic).hasVideoContent)
        #expect(!Self.song("atv", type: .atv, hasVideo: true).hasVideoContent)
        #expect(!Self.song("podcast", type: .podcastEpisode, hasVideo: true).hasVideoContent)
        #expect(Self.song("legacy", type: nil, hasVideo: true).hasVideoContent)
        #expect(!Self.song("unknown", type: nil).hasVideoContent)
    }

    @Test("Starting a track sets video availability from its metadata")
    func trackStartUsesNativeVideoAvailability() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue([Self.song("atv", type: .atv, hasVideo: true), Self.song("omv", type: .omv)], startingAt: 0)
        #expect(!self.player.currentTrackHasVideo)

        await self.player.next()
        #expect(self.player.currentTrackHasVideo)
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

    @Test("A track with feedback tokens but no known like status fetches it once")
    func missingLikeStatusIsFetched() async {
        defer { self.harness.tearDown() }
        self.harness.client.playback.songResponses["unrated"] = Self.song("unrated", type: .atv, likeStatus: .like)
        await self.player.playQueue([Self.song("unrated", type: .atv, likeStatus: nil), Self.song("rated", type: .atv)], startingAt: 0)
        #expect(await eventually { self.player.currentTrackLikeStatus == .like })

        await self.player.next()
        await self.player.playFromQueue(at: 0)

        #expect(self.player.currentTrackLikeStatus == .like)
        #expect(self.harness.client.playback.getSongVideoIds == ["unrated"])
    }

    @Test("A track with account metadata but no video metadata fetches it")
    func missingVideoMetadataIsFetched() async {
        defer { self.harness.tearDown() }
        self.harness.client.playback.songResponses["untyped"] = Self.song("untyped", type: .omv)
        await self.player.playQueue([Self.unresolved("untyped", type: nil)], startingAt: 0)

        #expect(await eventually { self.player.currentTrackHasVideo })
        #expect(self.harness.client.playback.getSongVideoIds == ["untyped"])
    }

    private static func audioTrackWithVideo(_ id: String) -> Song {
        var song = Self.song(id, type: .atv, hasVideo: true)
        song.videoCounterpartId = "\(id)-video"
        return song
    }

    @Test("An audio track whose video counterpart is unknown fetches it once and enables video")
    func unresolvedAudioTrackFetchesCounterpart() async {
        defer { self.harness.tearDown() }
        self.harness.client.playback.songResponses["a"] = Self.audioTrackWithVideo("a")
        await self.player.playQueue([Self.unresolved("a", type: .atv), Self.song("b", type: .atv)], startingAt: 0)
        #expect(!self.player.currentTrackHasVideo)
        #expect(await eventually { self.player.currentTrackHasVideo })

        await self.player.next()
        #expect(!self.player.currentTrackHasVideo)
        await self.player.playFromQueue(at: 0)

        #expect(self.player.currentTrackHasVideo)
        #expect(self.player.currentTrack?.videoCounterpartId == "a-video")
        #expect(self.harness.client.playback.getSongVideoIds == ["a"])
    }

    @Test("Showing video on an audio track plays its video counterpart from the same position, and hiding it returns")
    func showingVideoSwitchesRecording() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue([Self.audioTrackWithVideo("a")], startingAt: 0)
        self.harness.confirm(progress: 40)

        self.player.showVideo = true
        self.player.transport.syncVideoRecording()
        #expect(self.harness.load?.videoId == "a-video")
        #expect(self.harness.load?.startAt == 40)
        #expect(self.harness.load?.wantsPlayback == true)

        self.harness.confirm(progress: 40)
        self.harness.confirm(progress: 45, duration: 210)
        #expect(self.player.currentTrack?.videoId == "a")
        #expect(self.player.state == .playing)
        #expect(self.player.progress == 45)
        #expect(self.player.duration == 210)
        #expect(self.player.playbackStateVideoId == "a")
        self.player.transport.syncVideoRecording()
        #expect(self.harness.web.loads.map(\.videoId) == ["a", "a-video"])

        self.player.showVideo = false
        self.player.transport.syncVideoRecording()
        #expect(self.harness.load?.videoId == "a")
        #expect(self.harness.load?.startAt == 45)
    }

    @Test("A video counterpart found while the video window is open replaces the audio recording")
    func counterpartFoundWhileShowingVideo() async {
        defer { self.harness.tearDown() }
        self.harness.client.playback.songResponses["a"] = Self.audioTrackWithVideo("a")
        self.player.presentation.videoWindowDidOpen()
        self.player.showVideo = true

        await self.player.playQueue([Self.unresolved("a", type: .atv)], startingAt: 0)

        #expect(await eventually { self.harness.load?.videoId == "a-video" })
        #expect(self.player.showVideo)
        #expect(self.harness.web.loads.map(\.videoId) == ["a", "a-video"])
    }

    @Test("Replaying the playing song by ID keeps its video counterpart; requesting the counterpart plays it as its own track")
    func fastPathComparesLogicalSong() async {
        defer { self.harness.tearDown() }
        await self.player.play(song: Self.audioTrackWithVideo("a"))
        self.harness.confirm()
        self.player.showVideo = true
        self.player.transport.syncVideoRecording()
        self.harness.confirm(progress: 40)

        await self.player.play(videoId: "a")
        #expect(self.harness.web.loads.map(\.videoId) == ["a", "a-video"])
        #expect(self.player.currentTrack?.videoCounterpartId == "a-video")
        #expect(self.player.progress == 40)

        await self.player.play(videoId: "a-video")
        #expect(self.harness.web.loads.map(\.videoId) == ["a", "a-video", "a-video"])
        #expect(self.player.currentTrack?.videoId == "a-video")
    }

    @Test("Closing the video window after the track ended keeps it ended, and Play starts the audio recording from zero")
    func closingVideoAfterEndKeepsEnded() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue([Self.audioTrackWithVideo("a")], startingAt: 0)
        self.harness.confirm()
        self.player.showVideo = true
        self.player.transport.syncVideoRecording()
        self.harness.confirm(progress: 199)
        self.harness.end()
        #expect(await eventually { self.player.state == .ended })

        self.player.showVideo = false
        self.player.transport.syncVideoRecording()
        #expect(self.player.state == .ended)
        #expect(self.harness.web.loads.map(\.videoId) == ["a", "a-video"])

        await self.player.resume()
        #expect(self.harness.load?.videoId == "a")
        #expect(self.harness.load?.startAt == 0)
    }

    @Test("A seek after the video window closed on an ended track resumes from the seek position")
    func seekAfterEndedVideoCloseResumesThere() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue([Self.audioTrackWithVideo("a")], startingAt: 0)
        self.harness.confirm()
        self.player.showVideo = true
        self.player.transport.syncVideoRecording()
        self.harness.confirm(progress: 199)
        self.harness.end()
        #expect(await eventually { self.player.state == .ended })
        self.player.showVideo = false
        self.player.transport.syncVideoRecording()

        await self.player.seek(to: 40)
        #expect(self.player.state == .paused)
        await self.player.resume()

        #expect(self.harness.load?.videoId == "a")
        #expect(self.harness.load?.startAt == 40)
    }

    @Test("A gapless handoff while the video window is open plays the next song's video counterpart")
    func gaplessHandoffSelectsCounterpart() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue([Self.song("a", type: .atv), Self.audioTrackWithVideo("b")], startingAt: 0)
        self.harness.confirm()
        self.harness.send(["type": "QUEUE_INJECTION_RESULT", "videoId": "b", "success": true, "reason": "queue-readback-confirmed"])
        self.player.presentation.videoWindowDidOpen()
        self.player.showVideo = true
        self.player.transport.syncVideoRecording()

        self.harness.end()
        self.harness.confirm("b", progress: 1)

        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.player.showVideo)
        #expect(self.harness.load?.videoId == "b-video")
        #expect(self.harness.load?.startAt == 1)
    }

    @Test("A decoded audio track without a counterpart treats a stored false video state as unresolved")
    func decodedAudioTrackVideoStateIsUnresolved() throws {
        let decode = { (song: Song) throws -> Song in try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(song)) }
        #expect(try decode(Self.song("atv", type: .atv, hasVideo: false)).videoAvailability == .unresolved)
        #expect(try decode(Self.audioTrackWithVideo("atv")).videoAvailability == .available)
        #expect(try decode(Self.song("ugc", type: .ugc, hasVideo: false)).videoAvailability == .unavailable)
    }

    @Test("Showing video keeps the recording for a track that is itself a video or has no counterpart")
    func showingVideoKeepsOwnRecording() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue([Self.song("omv", type: .omv), Self.song("atv", type: .atv)], startingAt: 0)
        self.harness.confirm()
        self.player.showVideo = true
        self.player.transport.syncVideoRecording()

        await self.player.playFromQueue(at: 1)
        self.player.transport.syncVideoRecording()

        #expect(self.harness.web.loads.map(\.videoId) == ["omv", "atv"])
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
