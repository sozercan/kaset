import AppKit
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

    init() {
        let manager = SettingsManager(defaults: self.harness.defaults, applyLocalization: { _ = $0 })
        manager.nativeAudioEnabled = true
        self.player.transport.nativeQuality = { manager.nativeAudioEnabled ? manager.playbackAudioQuality : nil }
        self.player.transport.resolveAudio = { _, _ in
            try await Task.sleep(for: .seconds(10))
            throw URLError(.timedOut)
        }
        self.player.volume = 0
    }

    private func finish() {
        self.player.transport.stop()
        self.harness.tearDown()
    }

    @Test("A failed resolution falls back once, honoring a seek and pause while loading")
    func fallback() async throws {
        defer { self.finish() }
        self.player.transport.resolveAudio = { _, _ in throw MusicStream.Failure.signInRequired }
        await self.player.play(videoId: "a")
        let token = self.harness.load?.token
        self.player.transport.pause()
        await self.player.seek(to: 17)
        #expect(await eventually { self.harness.web.loads.count == 1 })
        let load = try #require(self.harness.web.loads.first)
        #expect(load.webReason == .signInRequired)
        #expect(load.token != token)
        #expect(load.startAt == 17)
        #expect(!load.wantsPlayback)
        #expect(self.player.nativeAudio == nil)
    }

    @Test("A native play is reported once it is heard and closed when the track is left")
    func reportsPlay() async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        var flushes: [PlayReport.Flush] = []
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        self.player.transport.reportPlay = { _ in PlayReport(schedule: [1], interval: 1) { flushes.append($0) } }
        await self.player.play(videoId: "a")
        #expect(await eventually(timeout: .seconds(6)) { flushes.contains { !$0.final && $0.to > $0.from } })
        self.player.transport.stop()
        #expect(await eventually(timeout: .seconds(3)) { flushes.count(where: \.final) == 1 })
    }

    @Test("WebKit fallback leaves the next queue entry eligible for native playback")
    func nativeAfterFallback() async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        var resolved: [String] = []
        self.player.transport.resolveAudio = { id, _ in
            resolved.append(id)
            guard id == "b" else { throw MusicStream.Failure.signInRequired }
            return TestFixtures.audioStream(url)
        }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        try #require(await eventually { self.harness.web.loads.first?.videoId == "a" })
        self.harness.confirm(progress: 199)
        self.player.webSync.contentProcessTerminated()
        #expect(self.player.nativeAudio == nil)
        #expect(self.player.binding.load?.webReason == .signInRequired)
        #expect(self.harness.web.loads.last?.startAt == 199)
        self.harness.confirm(progress: 199)
        #expect(!self.harness.web.calls.contains(.inject(videoId: "b", after: "a")))
        self.harness.end()
        try #require(await eventually(timeout: .seconds(5)) { self.player.nativeAudio != nil && self.player.isPlaying })
        #expect(self.player.binding.load?.webReason == nil)
        #expect(resolved == ["a", "b"])
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.harness.web.loads.count == 2)
    }

    @Test("Native playback uses the actual audio clock, skips stale web events and returns to WebKit for video")
    func controls() async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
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
        #expect(load.webReason == .video)
        #expect(abs(load.startAt - 4) < 0.1)
        #expect(!load.wantsPlayback)
    }

    @Test("Replacing the next entry discards prefetch and the real item end advances to the new entry")
    func handoff() async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        var ids: [String] = []
        self.player.transport.resolveAudio = { id, _ in
            ids.append(id)
            return TestFixtures.audioStream(url)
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

    @Test("Repeat All rewinds a single native item and fetches any Mix continuation", arguments: [false, true])
    func repeatAll(mix: Bool) async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        self.player.repeatMode = .all
        if mix {
            self.harness.client.mixQueueResult = RadioQueueResult(songs: PlayerHarness.songs("a"), continuationToken: "next")
            self.harness.client.mixQueueContinuationResult = RadioQueueResult(songs: PlayerHarness.songs("b"), continuationToken: nil)
            await self.player.playWithMix(playlistId: "RDmix", startVideoId: nil)
        } else {
            await self.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        }
        let audio = try #require(self.player.nativeAudio)
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        let item = try #require(audio.engine.currentItem)
        await self.player.seek(to: 2.2)
        try #require(await eventually { self.player.progress > 2.3 })
        #expect(await eventually(timeout: .seconds(4)) { self.player.isPlaying && self.player.progress > 0 && self.player.progress < 2 })
        #expect(audio.engine.currentItem === item)
        #expect(await eventually { self.player.queue.map(\.videoId) == (mix ? ["a", "b"] : ["a"]) })
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Pausing and seeking before native readiness preserves the seek and publishes the duration")
    func pausedLoad() async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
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

    @Test("Replay honors the current quality and disabling native audio preserves position", arguments: [false, true], [false, true])
    func replayAndDisable(changeQuality: Bool, seekToEnd: Bool) async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        var requestedLow: [Bool] = []
        self.player.transport.resolveAudio = { _, low in
            requestedLow.append(low)
            return TestFixtures.audioStream(url)
        }
        await self.player.play(videoId: "a")
        #expect(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        await self.player.seek(to: seekToEnd ? self.player.duration : 2.2)
        #expect(await eventually(timeout: .seconds(5)) { self.player.state == .ended })
        #expect(self.player.lyricsTimeline.clock.anchor?.isAdvancing == false)
        #expect(self.player.lyricsTimeline.clock.anchor?.positionMs == self.player.duration * 1000)
        if changeQuality {
            self.player.transport.nativeQuality = { .low }
            self.player.audioPreferenceChanged()
            #expect(self.player.state == .ended)
            #expect(!self.player.binding.wantsPlayback)
        }
        #expect(requestedLow == [false])
        await self.player.resume()
        #expect(await eventually { self.player.isPlaying && self.player.progress > 0 && self.player.progress < 2 })
        #expect(requestedLow == (changeQuality ? [false, true] : [false]))
        let position = self.player.progress
        self.player.transport.nativeQuality = { nil }
        self.player.audioPreferenceChanged()
        let fallback = try #require(self.harness.web.loads.first)
        #expect(fallback.startAt == position)
        #expect(fallback.wantsPlayback)
        #expect(self.player.nativeAudio == nil)
        #expect(self.player.lyricsTimeline.clock.anchor?.isAdvancing == false)
        self.harness.confirm(progress: position)
        #expect(self.player.lyricsTimeline.clock.anchor?.isAdvancing == true)
    }
}

extension NativeMusicPlaybackTests {
    @Test("The startup timeout includes pending guest stream resolution")
    func resolutionTimeout() async throws {
        defer { self.finish() }
        await self.player.play(videoId: "a")
        let audio = try #require(self.player.nativeAudio)
        audio.stallTimeout = .milliseconds(100)
        await self.player.seek(to: 8)
        try #require(await eventually { self.player.nativeAudio == nil })
        #expect(self.player.binding.load?.webReason == .stalled)
        #expect(self.harness.web.loads.first?.startAt == 8)
        #expect(self.harness.web.loads.first?.wantsPlayback == true)
    }

    @Test("A native item that cannot reach the resume position falls back at the requested time")
    func unreachableResumePosition() async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio()
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        await self.player.play(videoId: "a")
        await self.player.seek(to: 17)
        try #require(await eventually(timeout: .seconds(4)) { self.player.nativeAudio == nil })
        #expect(self.player.binding.load?.webReason == .seek)
        #expect(self.harness.web.loads.first?.startAt == 17)
        #expect(self.harness.web.loads.first?.wantsPlayback == true)
        #expect(self.player.progress == 17)
    }

    @Test("AirPlay opens once on the confirmed web player and keeps subsequent tracks there")
    func switchForAirPlay() async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { try? FileManager.default.removeItem(at: url) }
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        self.player.transport.pause()
        await self.player.seek(to: 4)
        self.player.showAirPlayPicker()
        #expect(self.player.nativeAudio == nil)
        let load = try #require(self.harness.web.loads.first)
        #expect(load.webReason == .airPlay)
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
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        await self.player.playWithMix(playlistId: "RDmix", startVideoId: nil)
        let audio = try #require(self.player.nativeAudio)
        #expect(await eventually(timeout: .seconds(5)) { self.harness.client.getMixQueueContinuationCallCount == 1 })
        return (audio, gate)
    }

    @Test("AirPlay on a finished native song survives a delayed Mix continuation")
    func airPlayDuringMix() async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio(seconds: 1)
        defer { try? FileManager.default.removeItem(at: url) }
        let (_, gate) = try await self.waitForMixEnd(url)
        self.player.showAirPlayPicker()
        await gate.open()
        try #require(await eventually { self.player.queue.count == 2 })
        #expect(self.player.currentTrack?.videoId == "a")
        #expect(self.harness.load?.startAt == 0)
        #expect(!self.player.binding.wantsPlayback)
        self.harness.confirm(playing: false)
        #expect(self.harness.web.calls.filter { $0 == .airPlayPicker }.count == 1)
    }

    @Test("Sleep cancels a pending Mix advance and Resume replays the finished item", arguments: [false, true])
    func sleepDuringMix(resumeBeforeResponse: Bool) async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio(seconds: 2)
        defer { try? FileManager.default.removeItem(at: url) }
        let (audio, gate) = try await self.waitForMixEnd(url)
        let delegate = AppDelegate()
        delegate.playerService = self.player
        delegate.systemWillSleep(Notification(name: NSWorkspace.willSleepNotification))
        #expect(!self.player.binding.wantsPlayback)
        if resumeBeforeResponse {
            await self.player.resume()
        }
        await gate.open()
        #expect(await eventually { self.player.queue.count == 2 && audio.pendingEnd == nil })
        if !resumeBeforeResponse {
            #expect(!self.player.binding.wantsPlayback)
            await self.player.resume()
        }
        #expect(await eventually { self.player.isPlaying && self.player.progress > 0 && self.player.progress < 1.5 })
        #expect(self.player.currentTrack?.videoId == "a")
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Seeking back during a Mix continuation keeps the current track and restarts its clock", arguments: [false, true])
    func seekDuringMix(remote: Bool) async throws {
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio(seconds: 2)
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
        defer { self.finish() }
        let url = try TestFixtures.makeSilentAudio(seconds: 1)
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
    func cancellation() async {
        defer { self.finish() }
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
