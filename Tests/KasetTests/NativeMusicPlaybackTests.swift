import AVFoundation
import MusicStream
import Testing
@testable import Kaset

@Suite("Experimental native music playback", .serialized, .tags(.service))
@MainActor
struct NativeMusicPlaybackTests {
    private let harness = PlayerHarness()
    private var player: PlayerService {
        self.harness.player
    }

    private func enable() throws -> IsolatedSettings {
        let settings = try IsolatedSettings()
        let manager = settings.make()
        manager.nativeAudioEnabled = true
        self.player.transport.nativeQuality = { manager.nativeAudioEnabled ? manager.playbackAudioQuality : nil }
        self.player.transport.resolveAudio = { _, _ in
            try await Task.sleep(for: .seconds(10))
            throw URLError(.timedOut)
        }
        self.player.volume = 0
        return settings
    }

    private func finish(_ settings: IsolatedSettings) {
        self.player.transport.stop()
        self.harness.tearDown()
        settings.tearDown()
    }

    private func silence(seconds: Int = 3) throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "kaset-\(UUID().uuidString).wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100))
        buffer.frameLength = buffer.frameCapacity
        let samples = try #require(buffer.floatChannelData)
        samples[0].update(repeating: 0, count: Int(buffer.frameLength))
        for _ in 0 ..< seconds {
            try file.write(from: buffer)
        }
        return url
    }
}

extension NativeMusicPlaybackTests {
    @Test("The guest client sends no credentials and chooses only direct AAC for the requested track")
    func streams() throws {
        let request = try MusicStream.request(videoID: "song")
        #expect(!request.httpShouldHandleCookies)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let mime: JSON = "audio/mp4; codecs=\"mp4a.40.2\""
        let url: JSON = "https://example.googlevideo.com/test"
        let formats: JSON = [
            ["mimeType": mime, "url": url, "bitrate": 50],
            ["mimeType": mime, "url": url, "bitrate": 130],
            ["mimeType": mime, "url": "https://example.org/test", "bitrate": 256],
            ["mimeType": mime, "url": url, "drmFamilies": ["mock"], "bitrate": 320],
            ["mimeType": "audio/webm", "url": url, "bitrate": 180],
            ["mimeType": mime, "bitrate": 200],
        ]
        var response: [String: JSON] = [
            "playabilityStatus": ["status": "OK"], "videoDetails": ["videoId": "song", "isLiveContent": false],
            "streamingData": ["adaptiveFormats": formats],
        ]
        let data = try JSON.object(response).data()
        #expect(try MusicStream.parse(data, videoID: "song", low: false).bitrate == 130)
        #expect(try MusicStream.parse(data, videoID: "song", low: true).bitrate == 50)
        #expect(throws: MusicStream.Failure.self) { try MusicStream.parse(data, videoID: "other", low: false) }
        response["adPlacements"] = [[:]]
        #expect(throws: MusicStream.Failure.self) { try MusicStream.parse(JSON.object(response).data(), videoID: "song", low: false) }
    }

    @Test("A failed resolution falls back once, honoring a seek and pause while loading")
    func fallback() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let response: JSON = ["playabilityStatus": ["status": "LOGIN_REQUIRED"]]
        let data = try response.data()
        #expect(throws: MusicStream.Failure.signInRequired) { try MusicStream.parse(data, videoID: "a", low: false) }
        self.player.transport.resolveAudio = { id, low in try MusicStream.parse(data, videoID: id, low: low).url }
        await self.player.play(videoId: "a")
        let token = self.harness.load?.token
        self.player.transport.pause()
        await self.player.seek(to: 17)
        #expect(await eventually { self.harness.web.loads.count == 1 })
        let load = try #require(self.harness.web.loads.first)
        #expect(load.token != token)
        #expect(load.startAt == 17)
        #expect(!load.wantsPlayback)
        #expect(self.player.nativeAudio == nil)
    }

    @Test("WebKit fallback leaves the next queue entry eligible for native playback")
    func nativeAfterFallback() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let url = try self.silence()
        defer { try? FileManager.default.removeItem(at: url) }
        var resolved: [String] = []
        self.player.transport.resolveAudio = { id, _ in
            resolved.append(id)
            guard id == "b" else { throw MusicStream.Failure.signInRequired }
            return url
        }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        try #require(await eventually { self.harness.web.loads.first?.videoId == "a" })
        self.harness.confirm(progress: 199)
        self.player.webSync.contentProcessTerminated()
        #expect(self.player.nativeAudio == nil)
        #expect(self.harness.web.loads.last?.startAt == 199)
        self.harness.confirm(progress: 199)
        #expect(!self.harness.web.calls.contains(.inject(videoId: "b", after: "a")))
        self.harness.end()
        try #require(await eventually(timeout: .seconds(5)) { self.player.nativeAudio != nil && self.player.isPlaying })
        #expect(resolved == ["a", "b"])
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.harness.web.loads.count == 2)
    }

    @Test("Native playback uses the actual audio clock, skips stale web events and returns to WebKit for video")
    func controls() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let url = try self.silence(seconds: 10)
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in url }
        await self.player.play(videoId: "a")
        let audio = try #require(self.player.nativeAudio)
        self.harness.confirm("other", progress: 300)
        #expect(await eventually(timeout: .seconds(5)) { self.player.isPlaying && self.player.progress > 0 })
        #expect(abs(self.player.duration - 10) < 0.1)
        let track = try #require(self.player.currentTrack)
        let playing = NowPlayingTimeline(duration: self.player.duration, elapsed: self.player.progress, rate: 1)
        #expect(NowPlayingManager.desiredClaim(for: self.player, activeVideo: nil) == .claim(title: track.title, artist: track.artistsDisplay, playbackState: .playing, timeline: playing))
        await self.player.seek(to: 4)
        self.player.transport.pause()
        #expect(self.player.lyricsTimeline.clock.anchor?.isAdvancing == false)
        let paused = NowPlayingTimeline(duration: self.player.duration, elapsed: 4, rate: 0)
        #expect(NowPlayingManager.desiredClaim(for: self.player, activeVideo: nil) == .claim(title: track.title, artist: track.artistsDisplay, playbackState: .paused, timeline: paused))
        self.player.transport.setVolume(0.2)
        #expect(audio.engine.volume == 0.2)
        #expect(await eventually { abs(audio.engine.currentTime().seconds - 4) < 0.1 })
        #expect(self.harness.web.loads.isEmpty)
        self.player.showVideo = true
        self.player.transport.syncVideoRecording()
        #expect(self.player.nativeAudio == nil)
        #expect(audio.engine.items().isEmpty)
        let load = try #require(self.harness.web.loads.first)
        #expect(abs(load.startAt - 4) < 0.1)
        #expect(!load.wantsPlayback)
    }

    @Test("Replacing the next entry discards prefetch and the real item end advances to the new entry")
    func handoff() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let url = try self.silence()
        defer { try? FileManager.default.removeItem(at: url) }
        var ids: [String] = []
        self.player.transport.resolveAudio = { id, _ in
            ids.append(id)
            return url
        }
        await self.player.playQueue(PlayerHarness.songs("a", "b", "c"), startingAt: 0)
        let audio = try #require(self.player.nativeAudio)
        #expect(await eventually(timeout: .seconds(5)) { audio.engine.items().count == 2 })
        self.player.queueEditor.commit { $0 = PlaybackQueue(entries: [$0.entries[0], $0.entries[2]]) }
        #expect(await eventually { ids == ["a", "b", "c"] && audio.engine.items().count == 2 })
        let prepared = try #require(audio.engine.items().last)
        await self.player.seek(to: 2.2)
        #expect(await eventually(timeout: .seconds(5)) { self.player.currentTrack?.videoId == "c" && self.player.isPlaying })
        #expect(audio.engine.currentItem === prepared)
        #expect(self.player.currentIndex == 1)
        #expect(ids == ["a", "b", "c"])
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Repeat All rewinds a one-song queue when the native item ends")
    func repeatAll() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let url = try self.silence()
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in url }
        self.player.repeatMode = .all
        await self.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        let audio = try #require(self.player.nativeAudio)
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        let item = try #require(audio.engine.currentItem)
        await self.player.seek(to: 2.2)
        try #require(await eventually { self.player.progress > 2.3 })
        #expect(await eventually(timeout: .seconds(4)) { self.player.isPlaying && self.player.progress > 0 && self.player.progress < 2 })
        #expect(audio.engine.currentItem === item)
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Pausing and seeking before native readiness preserves the seek and publishes the duration")
    func pausedLoad() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let url = try self.silence(seconds: 10)
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in url }
        await self.player.play(videoId: "a")
        self.player.transport.pause()
        await self.player.seek(to: 4)
        let audio = try #require(self.player.nativeAudio)
        try #require(await eventually(timeout: .seconds(5)) { abs(audio.engine.currentTime().seconds - 4) < 0.1 })
        #expect(abs(self.player.duration - 10) < 0.1)
        #expect(self.player.progress == 4)
        #expect(self.player.state == .paused)
        #expect(audio.engine.rate == 0)
    }

    @Test("An ended native song can replay and switching the experiment off preserves playback position")
    func replayAndDisable() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let url = try self.silence()
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in url }
        await self.player.play(videoId: "a")
        #expect(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        await self.player.seek(to: 2.2)
        #expect(await eventually(timeout: .seconds(5)) { self.player.state == .ended })
        await self.player.resume()
        #expect(await eventually { self.player.isPlaying && self.player.progress > 0 && self.player.progress < 2 })
        let position = self.player.progress
        self.player.transport.nativeQuality = { nil }
        self.player.audioPreferenceChanged()
        let fallback = try #require(self.harness.web.loads.first)
        #expect(fallback.startAt == position)
        #expect(fallback.wantsPlayback)
        #expect(self.player.nativeAudio == nil)
    }
}

extension NativeMusicPlaybackTests {
    @Test("The startup timeout includes pending guest stream resolution")
    func resolutionTimeout() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        await self.player.play(videoId: "a")
        let audio = try #require(self.player.nativeAudio)
        audio.stallTimeout = .milliseconds(100)
        await self.player.seek(to: 8)
        try #require(await eventually { self.player.nativeAudio == nil })
        #expect(self.harness.web.loads.first?.startAt == 8)
        #expect(self.harness.web.loads.first?.wantsPlayback == true)
    }

    @Test("A native item that cannot reach the resume position falls back at the requested time")
    func unreachableResumePosition() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let url = try self.silence()
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in url }
        await self.player.play(videoId: "a")
        await self.player.seek(to: 17)
        try #require(await eventually(timeout: .seconds(4)) { self.player.nativeAudio == nil })
        #expect(self.harness.web.loads.first?.startAt == 17)
        #expect(self.harness.web.loads.first?.wantsPlayback == true)
        #expect(self.player.progress == 17)
    }

    @Test("Buffering native playback offers pause and respects it until resumed")
    func buffering() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        await self.player.play(videoId: "a")
        let track = try #require(self.player.currentTrack)
        let loading = NowPlayingTimeline(duration: 0, elapsed: 0, rate: 0)
        #expect(NowPlayingManager.desiredClaim(for: self.player, activeVideo: nil) == .claim(title: track.title, artist: track.artistsDisplay, playbackState: .playing, timeline: loading))
        self.player.state = .playing
        self.player.updatePlaybackState(isPlaying: false, progress: 3, duration: 10, observedVideoId: "a", isBuffering: true)
        #expect(self.player.state == .buffering)
        let stalled = NowPlayingTimeline(duration: 10, elapsed: 3, rate: 0)
        #expect(NowPlayingManager.desiredClaim(for: self.player, activeVideo: nil) == .claim(title: track.title, artist: track.artistsDisplay, playbackState: .playing, timeline: stalled))
        #expect(PlayerControl.playPause(self.player).symbol == "pause.fill")
        await self.player.playPause()
        #expect(self.player.state == .paused)
        #expect(!self.player.binding.wantsPlayback)
        #expect(NowPlayingManager.desiredClaim(for: self.player, activeVideo: nil) == .claim(title: track.title, artist: track.artistsDisplay, playbackState: .paused, timeline: stalled))
        #expect(PlayerControl.playPause(self.player).symbol == "play.fill")
    }

    @Test("AirPlay opens once on the confirmed web player and keeps subsequent tracks there")
    func switchForAirPlay() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let url = try self.silence(seconds: 10)
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in url }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        self.player.transport.pause()
        await self.player.seek(to: 4)
        self.player.showAirPlayPicker()
        #expect(self.player.nativeAudio == nil)
        let load = try #require(self.harness.web.loads.first)
        #expect(load.startAt == 4)
        #expect(!load.wantsPlayback)
        #expect(!self.harness.web.calls.contains(.airPlayPicker))
        self.player.webSync.contentProcessTerminated()
        #expect(self.harness.web.loads.last?.token != load.token)
        #expect(self.player.nativeAudio == nil)
        self.harness.confirm(playing: false)
        self.harness.confirm(playing: false)
        #expect(self.harness.web.calls.filter { $0 == .airPlayPicker }.count == 1)
        self.player.webSync.handle(.airPlay(isConnected: true))
        await self.player.next()
        #expect(self.harness.web.loads.last?.videoId == "b")
        #expect(self.player.nativeAudio == nil)
    }

    private func waitForMixEnd(_ url: URL) async throws -> (NativeMusicPlayback, AsyncGate) {
        let gate = AsyncGate()
        self.harness.client.mixQueueResult = RadioQueueResult(songs: PlayerHarness.songs("a"), continuationToken: "next")
        self.harness.client.mixQueueContinuationGate = gate
        self.harness.client.mixQueueContinuationResult = RadioQueueResult(songs: PlayerHarness.songs("b"), continuationToken: nil)
        self.player.transport.resolveAudio = { _, _ in url }
        await self.player.playWithMix(playlistId: "RDmix", startVideoId: nil)
        let audio = try #require(self.player.nativeAudio)
        #expect(await eventually(timeout: .seconds(5)) { self.harness.client.getMixQueueContinuationCallCount == 1 })
        return (audio, gate)
    }

    @Test("Seeking back during a Mix continuation keeps the current track and restarts its clock", arguments: [false, true])
    func seekDuringMix(remote: Bool) async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let url = try self.silence(seconds: 2)
        defer { try? FileManager.default.removeItem(at: url) }
        let (_, gate) = try await self.waitForMixEnd(url)
        if remote {
            await NowPlayingManager.handleMusic(.absoluteSeek(position: 0), issuedAt: Date().timeIntervalSince1970 * 1000, player: self.player, usesSkipStyle: false)
        } else {
            await self.player.seek(to: 0)
        }
        await gate.open()
        #expect(await eventually { self.player.queue.count == 2 && self.player.isPlaying && self.player.progress > 0 })
        #expect(self.player.currentTrack?.videoId == "a")
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("A slow Mix continuation honors pause and resume without sending the ended item to WebKit", arguments: [false, true], [false, true])
    func slowMix(mediaKey: Bool, playBeforeResponse: Bool) async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        let url = try self.silence(seconds: 1)
        defer { try? FileManager.default.removeItem(at: url) }
        let (audio, gate) = try await self.waitForMixEnd(url)
        audio.stallTimeout = .milliseconds(50)
        try? await Task.sleep(for: .milliseconds(550))
        audio.stallTimeout = .seconds(10)
        if mediaKey {
            await NowPlayingManager.handleMusic(.pause, issuedAt: Date().timeIntervalSince1970 * 1000, player: self.player, usesSkipStyle: false)
        } else {
            await self.player.pause()
        }
        #expect(self.player.state == .paused)
        if !playBeforeResponse {
            await gate.open()
            try #require(await eventually { self.player.currentTrack?.videoId == "b" })
            #expect(!self.player.binding.wantsPlayback)
            #expect(self.player.state == .paused)
        }
        await NowPlayingManager.handleMusic(.play, issuedAt: Date().timeIntervalSince1970 * 1000, player: self.player, usesSkipStyle: false)
        if playBeforeResponse {
            #expect(self.player.state == .loading)
            await gate.open()
        }
        #expect(await eventually(timeout: .seconds(5)) { self.player.isPlaying && self.player.currentTrack?.videoId == "b" })
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("An obsolete failed load cannot replace the current item or restart after stop")
    func cancellation() async throws {
        let settings = try self.enable()
        defer { self.finish(settings) }
        await self.player.play(videoId: "a")
        await Task.yield()
        await self.player.play(videoId: "b")
        await Task.yield()
        self.player.transport.stop()
        await Task.yield()
        #expect(self.harness.web.loads.isEmpty)
        #expect(self.player.nativeAudio == nil)
        #expect(self.player.state == .idle)
    }
}
