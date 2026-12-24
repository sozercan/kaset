import AVFoundation
import Testing
@testable import Kaset

@Suite("Native music video", .serialized, .tags(.service))
@MainActor
struct NativeVideoTests {
    private let harness = PlayerHarness()
    private let audio: URL
    private let video: URL

    private var player: PlayerService {
        self.harness.player
    }

    init() throws {
        self.audio = try TestFixtures.makeSilentAudio(seconds: 10)
        self.video = try TestFixtures.makeSilentAudio(seconds: 8)
        self.player.transport.nativeQuality = { .high }
        self.player.volume = 0
        let (audio, video) = (self.audio, self.video)
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(audio) }
        self.player.transport.resolveVideo = { _ in TestFixtures.audioStream(video) }
    }

    private func finish() {
        self.harness.tearDown(removing: self.audio)
        try? FileManager.default.removeItem(at: self.video)
    }

    private func start(_ counterpart: String?) async throws -> NativeMusicPlayback {
        var songs = PlayerHarness.songs("a", "b")
        songs[0].musicVideoType = counterpart == nil ? .omv : .atv
        songs[0].videoCounterpartId = counterpart
        await self.player.playQueue(songs, startingAt: 0)
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying && self.player.progress > 0 })
        return try #require(self.player.nativeAudio)
    }

    private func setVideo(_ shown: Bool) {
        self.player.showVideo = shown
        self.player.transport.syncVideoRecording()
    }

    private func isPlaying(_ url: URL) -> Bool {
        let asset = self.player.nativeAudio?.engine.currentItem?.asset as? AVURLAsset
        return self.player.isPlaying && asset?.url == url
    }

    @Test("Opening the video plays its stream natively from the same position, and closing it returns to the song", arguments: ["a-video", nil])
    func switchesStreams(counterpart: String?) async throws {
        defer { self.finish() }
        let native = try await self.start(counterpart)
        await self.player.seek(to: 3)
        #expect(!native.engine.allowsExternalPlayback)

        self.setVideo(true)
        #expect(self.harness.load?.videoId == counterpart ?? "a")
        #expect(native.engine.allowsExternalPlayback)
        #expect(await eventually(timeout: .seconds(5)) { self.isPlaying(self.video) && self.player.progress > 3 })
        #expect(abs(self.player.duration - 8) < 0.1)
        #expect(self.player.playbackStateVideoId == "a")
        #expect(self.player.currentTrack?.videoId == "a")
        let load = self.harness.load
        self.player.transport.syncVideoRecording()
        #expect(self.harness.load == load)

        self.setVideo(false)
        #expect(self.harness.load?.videoId == "a")
        #expect(!native.engine.allowsExternalPlayback)
        #expect(await eventually(timeout: .seconds(5)) { self.isPlaying(self.audio) && self.player.progress > 3 })
        #expect(self.player.nativeAudio === native)
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Opening and closing the video while paused stays paused at the same position")
    func paused() async throws {
        defer { self.finish() }
        _ = try await self.start("a-video")
        self.player.transport.pause()
        await self.player.seek(to: 4)
        for shown in [true, false] {
            self.setVideo(shown)
            #expect(await eventually(timeout: .seconds(5)) { self.player.nativeAudio?.engine.currentItem?.status == .readyToPlay })
            #expect(await eventually { abs((self.player.nativeAudio?.engine.currentTime().seconds ?? 0) - 4) < 0.1 })
            #expect(self.player.state == .paused)
            #expect(self.player.nativeAudio?.engine.rate == 0)
        }
    }

    @Test("The song after a video plays as audio and closes the video")
    func nextTrack() async throws {
        defer { self.finish() }
        let native = try await self.start("a-video")
        self.setVideo(true)
        #expect(await eventually(timeout: .seconds(5)) { self.isPlaying(self.video) })
        #expect(native.next == nil)
        await self.player.seek(to: 7.2)
        #expect(await eventually(timeout: .seconds(5)) { self.player.currentTrack?.videoId == "b" && self.isPlaying(self.audio) })
        #expect(!self.player.showVideo)
        #expect(!native.showsVideo)
        #expect(!native.engine.allowsExternalPlayback)
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Closing the video after the track ended keeps it ended, and Play restarts the song")
    func closingAfterEnd() async throws {
        defer { self.finish() }
        _ = try await self.start("a-video")
        self.setVideo(true)
        #expect(await eventually(timeout: .seconds(5)) { self.isPlaying(self.video) })
        self.player.transport.markEnded()
        self.setVideo(false)
        #expect(self.player.state == .ended)
        await self.player.resume()
        #expect(self.harness.load?.videoId == "a")
        #expect(self.harness.load?.startAt == 0)
        #expect(await eventually(timeout: .seconds(5)) { self.isPlaying(self.audio) })
    }

    @Test("A video on a speaker keeps the song's speaker and needs no second picker")
    func speaker() async throws {
        defer { self.finish() }
        let native = try await self.start("a-video")
        try #require(self.player.nativeAirPlay.prepareContext())
        self.player.nativeAirPlay.hasRoute = { _ in true }
        self.player.nativeAirPlay.refresh()
        let route = try #require(native.engine.value(forKey: "outputContext") as? NSObject)
        for shown in [true, false] {
            self.setVideo(shown)
            #expect(await eventually(timeout: .seconds(5)) { self.isPlaying(shown ? self.video : self.audio) })
            #expect(self.player.nativeAudio?.engine.value(forKey: "outputContext") as? NSObject == route)
            #expect(self.player.isAirPlaying)
        }
        #expect(!self.harness.web.calls.contains(.airPlayPicker))
    }

    @Test("A video without a native stream moves to WebKit, and closing it returns to native audio", arguments: ["a-video", nil])
    func fallback(counterpart: String?) async throws {
        defer { self.finish() }
        self.player.transport.resolveVideo = { _ in throw URLError(.timedOut) }
        _ = try await self.start(counterpart)
        await self.player.seek(to: 3)
        self.setVideo(true)
        #expect(await eventually { self.harness.web.loads.count == 1 })
        let load = try #require(self.harness.web.loads.first)
        #expect(load.videoId == counterpart ?? "a")
        #expect(load.webReason == .network)
        #expect(abs(load.startAt - 3) < 0.5)
        #expect(load.wantsPlayback)
        #expect(self.player.showVideo)
        self.player.transport.syncVideoRecording()
        #expect(self.harness.web.loads.count == 1)
        self.setVideo(false)
        #expect(self.player.nativeAudio != nil)
        #expect(self.harness.load?.videoId == "a")
        #expect(await eventually(timeout: .seconds(5)) { self.isPlaying(self.audio) })
    }

    @Test("Opening and closing a video keeps the same web page when native audio is off")
    func webOnly() async {
        defer { self.finish() }
        self.player.transport.nativeQuality = { nil }
        var songs = PlayerHarness.songs("a")
        songs[0].musicVideoType = .omv
        await self.player.playQueue(songs, startingAt: 0)
        #expect(self.harness.web.loads.count == 1)
        for shown in [true, false] {
            self.setVideo(shown)
            #expect(self.harness.web.loads.count == 1)
        }
    }

    @Test("The video window draws the native player and releases it when closed")
    func layer() {
        let view = NativeVideoLayerView()
        #expect(view.layer === view.playerLayer)
        view.playerLayer.player = AVPlayer()
        NativeVideoView.dismantleNSView(view, coordinator: ())
        #expect(view.playerLayer.player == nil)
    }
}
