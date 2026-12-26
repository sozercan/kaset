import AVFoundation
import Testing
@testable import Kaset

@MainActor
@Suite("Native track transitions", .serialized, .tags(.service))
struct NativeTrackTransitionTests {
    private let harness = PlayerHarness()

    private var player: PlayerService {
        self.harness.player
    }

    private func configure(_ style: NativeTrackTransition.Style, url: URL) {
        self.player.volume = 0
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.nativeTransition = { NativeTrackTransition(style: style, seconds: 2) }
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
    }

    private func start(_ style: NativeTrackTransition.Style, songs: [Song], url: URL) async throws -> NativeMusicPlayback {
        self.configure(style, url: url)
        await self.player.playQueue(songs, startingAt: 0)
        let audio = try #require(self.player.nativeAudio)
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying && audio.prepared != nil })
        return audio
    }

    private func stop(_ url: URL) {
        self.player.transport.stop()
        self.harness.tearDown()
        try? FileManager.default.removeItem(at: url)
    }

    @Test("Playback details follow the promoted stream, not the prefetch", arguments: [NativeTrackTransition.Style.gapless, .smooth])
    func streamHandoff(style: NativeTrackTransition.Style) async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { self.stop(url) }
        self.configure(style, url: url)
        self.player.transport.resolveAudio = { id, _ in
            switch id {
            case "a": TestFixtures.audioStream(url)
            case "b": NativeAudioStream(url: url, bitrate: 130_677)
            default: throw URLError(.resourceUnavailable)
            }
        }
        await self.player.playQueue(PlayerHarness.songs("a", "b", "c"), startingAt: 0)
        let audio = try #require(self.player.nativeAudio)
        try #require(await eventually { audio.prepared != nil })
        #expect(audio.stream == TestFixtures.audioStream(url))
        #expect(audio.next?.transition.style == style)
        if style == .smooth {
            #expect(await eventually { audio.next?.status == .ready })
        }
        await self.player.next()
        try #require(await eventually { audio.next?.status == .unavailable })
        #expect(audio.stream == NativeAudioStream(url: url, bitrate: 130_677))
        #expect(audio.stream?.format == "AAC · \(131.0.formatted()) kbps")
        #expect(self.player.binding.load?.route == .native(low: false))
        self.player.repeatMode = .one
        audio.prepareNext()
        #expect(audio.next?.status == nil)
    }

    @Test("Verification loss keeps a paused guest item and removes only an account prefetch", arguments: [false, true])
    func pausedVerificationLoss(accountPrefetch: Bool) async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { self.stop(url) }
        self.configure(.gapless, url: url)
        self.player.transport.resolveAudio = { id, _ in
            NativeAudioStream(url: url, bitrate: 128_000, requiresAccount: accountPrefetch && id == "b")
        }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        let audio = try #require(self.player.nativeAudio)
        try #require(await eventually(timeout: .seconds(5)) { self.player.progress > 0 && audio.prepared != nil })
        self.player.transport.pause()
        let position = self.player.progress
        let entries = self.player.queueEntries
        let current = try #require(audio.engine.currentItem)
        self.player.session.leaveBrowserSession(replacesDataStore: true)
        #expect(self.player.queueEntries == entries)
        #expect(self.player.state == .paused)
        #expect(self.player.progress == position)
        #expect(self.player.nativeAudio === audio)
        #expect(audio.engine.currentItem === current)
        #expect(audio.engine.items().count == (accountPrefetch ? 1 : 2))
    }

    @Test("Gapless advances exactly once through repeated recordings without interrupting the queue")
    func automaticAdvance() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 2)
        defer { self.stop(url) }
        let audio = try await self.start(.gapless, songs: PlayerHarness.songs("a", "a", "b"), url: url)
        let engine = audio.engine
        let second = try #require(audio.prepared?.item)
        #expect(engine.actionAtItemEnd == .advance)
        let entries = self.player.queueEntries
        try #require(await eventually(timeout: .seconds(4)) { self.player.nowPlaying?.queuedID == entries[1].id && audio.prepared != nil })
        #expect(engine.currentItem === second)
        #expect(audio.prepared?.target.entryID == entries[2].id)
        try #require(await eventually(timeout: .seconds(4)) { self.player.nowPlaying?.queuedID == entries[2].id })
        #expect(audio.engine === engine)
        #expect(engine.actionAtItemEnd == .pause)
        #expect(await eventually(timeout: .seconds(4)) { self.player.state == .ended })
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Replaying a track that finished or was ended early is reported as a new play", arguments: [false, true])
    func replayReport(endedEarly: Bool) async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 2)
        defer { self.stop(url) }
        var plays = 0
        var closed = 0
        self.configure(.gapless, url: url)
        self.player.transport.playReports.begin = { _ in
            plays += 1
            return PlayReport(schedule: [1], interval: 1) { closed += $0.final ? 1 : 0 }
        }
        await self.player.play(videoId: "a")
        try #require(await eventually(timeout: .seconds(6)) { plays == 1 && (endedEarly || self.player.state == .ended) })
        if endedEarly {
            self.player.transport.markEnded()
        }
        await self.player.resume()
        #expect(await eventually(timeout: .seconds(4)) { plays == 2 && closed >= 1 })
    }

    @Test("Each pass of a repeated track is reported as a new play")
    func repeatReport() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 2)
        defer { self.stop(url) }
        var plays = 0
        var closed = 0
        self.configure(.gapless, url: url)
        self.player.repeatMode = .one
        self.player.transport.playReports.begin = { _ in
            plays += 1
            return PlayReport(schedule: [1], interval: 1) { closed += $0.final ? 1 : 0 }
        }
        await self.player.play(videoId: "a")
        #expect(await eventually(timeout: .seconds(8)) { plays == 2 && closed >= 1 })
    }

    @Test("A queued item whose clock has already advanced starts at the beginning")
    func prematureProgress() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 8)
        defer { self.stop(url) }
        let audio = try await self.start(.gapless, songs: PlayerHarness.songs("a", "b"), url: url)
        let engine = audio.engine
        engine.pause()
        engine.advanceToNextItem()
        let at = CMTime(seconds: 4, preferredTimescale: 600)
        try #require(await engine.seek(to: at, toleranceBefore: .zero, toleranceAfter: .zero))
        try #require(engine.currentTime().seconds > 3)
        await self.player.next()
        #expect(await eventually { self.player.isPlaying && engine.currentTime().seconds < 1 && self.player.progress < 1 })
        #expect(self.player.currentIndex == 1)
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Changing style during a gapless handoff keeps the playing item and applies to the following track")
    func changeStyleDuringHandoff() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 8)
        defer { self.stop(url) }
        let audio = try await self.start(.gapless, songs: PlayerHarness.songs("a", "b", "c"), url: url)
        let engine = audio.engine
        let first = try #require(engine.currentItem)
        let second = try #require(audio.prepared?.item)
        engine.advanceToNextItem()
        try #require(engine.currentItem === second)
        self.player.transport.nativeTransition = { .init(style: .smooth, seconds: 2) }
        audio.prepareNext()
        #expect(self.player.currentIndex == 0)
        #expect(engine.rate > 0)
        #expect(engine.currentItem === second)
        #expect(audio.prepared?.item === second)
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: first)
        try #require(await eventually { self.player.currentIndex == 1 && self.player.isPlaying && audio.prepared?.incoming != nil })
        #expect(engine.currentItem === second)
        #expect(audio.prepared?.target.entryID == self.player.queueEntries[2].id)
        #expect(audio.prepared?.target.transition.style == .smooth)
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Repeat One during a gapless handoff replays the displayed track and respects pause", arguments: [false, true])
    func repeatOneDuringHandoff(paused: Bool) async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 8)
        defer { self.stop(url) }
        self.player.repeatMode = .all
        let audio = try await self.start(.gapless, songs: PlayerHarness.songs("a", "b"), url: url)
        let engine = audio.engine
        let first = try #require(engine.currentItem)
        let second = try #require(audio.prepared?.item)
        if paused {
            await self.player.pause()
        }
        engine.advanceToNextItem()
        try #require(engine.currentItem === second)
        self.player.cycleRepeatMode()
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: first)
        try #require(await eventually { engine.currentItem !== second && engine.currentItem?.status == .readyToPlay })
        #expect(self.player.repeatMode == .one)
        #expect(self.player.currentIndex == 0)
        #expect(self.player.binding.load?.videoId == "a")
        #expect(audio.prepared == nil)
        #expect(engine.actionAtItemEnd == .pause)
        if paused {
            #expect(self.player.state == .paused)
            #expect(engine.rate == 0)
            await self.player.resume()
        }
        #expect(await eventually { self.player.isPlaying && engine.currentTime().seconds > 0 })
        #expect(engine.currentTime().seconds < 1)
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("A playlist page replaces the Repeat All wraparound before loading finishes", arguments: [NativeTrackTransition.Style.gapless, .linear])
    func appendDuringRepeatAll(style: NativeTrackTransition.Style) async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 8)
        defer { self.stop(url) }
        self.configure(style, url: url)
        self.player.repeatMode = .all
        let token = try #require(await self.player.playQueue(
            PlayerHarness.songs("a", "b"), startingAt: 1, deferringSmartShuffleFill: true, intent: self.player.beginMusicPlaybackIntent()
        ))
        let audio = try #require(self.player.nativeAudio)
        try #require(await eventually { audio.prepared?.target.videoID == "a" })
        self.player.queueLoader.appendOriginalTracks(PlayerHarness.songs("c"))
        try #require(await eventually { audio.prepared?.target.videoID == "c" })
        let next = try #require(audio.prepared?.item)
        await self.player.queueLoader.endQueueLoading(token)
        await self.player.next()
        #expect(audio.engine.currentItem === next)
        #expect(self.player.currentTrack?.videoId == "c")
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Changing repeat or transition style removes the old automatic successor")
    func changeTransition() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 8)
        defer { self.stop(url) }
        let audio = try await self.start(.gapless, songs: PlayerHarness.songs("a", "b"), url: url)
        self.player.repeatMode = .one
        self.player.webSync.syncInjection()
        #expect(audio.engine.items().count == 1)
        #expect(audio.engine.actionAtItemEnd == .pause)
        self.player.repeatMode = .off
        self.player.transport.nativeTransition = { .init(style: .linear, seconds: 2) }
        audio.prepareNext()
        try #require(await eventually { audio.prepared?.incoming != nil })
        let incoming = try #require(audio.prepared?.incoming)
        self.player.transport.nativeTransition = { .gapless }
        audio.prepareNext()
        #expect(await eventually { audio.engine.items().count == 2 })
        #expect(incoming.currentItem == nil)
        #expect(audio.engine.actionAtItemEnd == .advance)
    }
}

extension NativeTrackTransitionTests {
    @Test("A retired native player's Mix continuation cannot skip a replayed track")
    func retireDuringMix() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 2)
        defer { self.stop(url) }
        self.configure(.gapless, url: url)
        self.player.transport.resolveAudio = { _, _ in NativeAudioStream(url: url, bitrate: 256_000, requiresAccount: true) }
        let gate = await self.harness.playMixWithDelayedContinuation()
        try #require(await eventually(timeout: .seconds(5)) { self.harness.client.getMixQueueContinuationCallCount == 1 })
        self.player.session.leaveBrowserSession(replacesDataStore: true)
        self.configure(.gapless, url: url)
        await self.player.seek(to: 0)
        self.player.transport.resume()
        await gate.open()
        #expect(await eventually { self.player.queue.count == 2 && self.player.isPlaying })
        #expect(self.player.currentTrack?.videoId == "a")
    }

    @Test("Overlap survives a duration change and pause, then promotes without restarting", arguments: [NativeTrackTransition.Style.linear, .smooth])
    func crossfade(style: NativeTrackTransition.Style) async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 6)
        defer { self.stop(url) }
        let audio = try await self.start(style, songs: PlayerHarness.songs("a", "b", "c"), url: url)
        let outgoing = audio.engine
        outgoing.isMuted = true
        let incoming = try #require(audio.prepared?.incoming)
        incoming.isMuted = true
        self.player.setVolumeImmediately(0.6)
        #expect(incoming.volume == 0)
        await self.player.seek(to: 4)
        try #require(await eventually(timeout: .seconds(4)) { incoming.volume > 0.04 && outgoing.volume > 0 })
        #expect(incoming.rate > 0 && outgoing.rate > 0)
        #expect(self.player.currentIndex == 0)
        self.player.transport.nativeTransition = { .init(style: style, seconds: 3) }
        audio.prepareNext()
        try #require(audio.prepared?.incoming === incoming)
        #expect(incoming.rate > 0)
        await self.player.pause()
        #expect(incoming.rate == 0 && outgoing.rate == 0)
        let pausedAt = incoming.currentTime().seconds
        self.player.setVolumeImmediately(0)
        #expect(incoming.volume == 0 && outgoing.volume == 0)
        self.player.setVolumeImmediately(0.4)
        #expect(abs(incoming.volume + outgoing.volume - 0.4) < 0.001)
        await self.player.resume()
        try #require(await eventually(timeout: .seconds(5)) { self.player.currentIndex == 1 && self.player.isPlaying })
        #expect(audio.engine === incoming)
        #expect(outgoing.currentItem == nil)
        #expect(incoming.volume == 0.4)
        #expect(self.player.progress > pausedAt)
        #expect(await eventually { audio.prepared?.target.transition.seconds == 3 })
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("A delayed incoming player fades over the time left on the outgoing track")
    func delayedFade() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 8)
        defer { self.stop(url) }
        let audio = try await self.start(.linear, songs: PlayerHarness.songs("a", "b"), url: url)
        let outgoing = audio.engine
        let prepared = try #require(audio.prepared)
        let incoming = try #require(prepared.incoming)
        outgoing.isMuted = true
        incoming.isMuted = true
        self.player.setVolumeImmediately(1)
        await self.player.seek(to: 6)
        try #require(await eventually { prepared.isFading })
        incoming.pause()
        try #require(await eventually { outgoing.currentTime().seconds >= 7 })
        incoming.play()
        try #require(await eventually { incoming.currentTime().seconds >= 0.4 })
        let elapsed = incoming.currentTime().seconds
        let remaining = 8 - outgoing.currentTime().seconds
        #expect(abs(Double(incoming.volume) - elapsed / (elapsed + remaining)) < 0.1)
        #expect(abs(incoming.volume + outgoing.volume - 1) < 0.001)
    }

    @Test("Next during a crossfade starts the selected track from zero")
    func skipDuringFade() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 8)
        defer { self.stop(url) }
        let audio = try await self.start(.smooth, songs: PlayerHarness.songs("a", "b"), url: url)
        let incoming = try #require(audio.prepared?.incoming)
        await self.player.seek(to: 6)
        try #require(await eventually { incoming.currentTime().seconds > 0.7 })
        await self.player.next()
        try #require(await eventually { self.player.currentIndex == 1 && self.player.isPlaying })
        #expect(audio.engine === incoming)
        #expect(incoming.currentTime().seconds < 0.5)
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("Seeking, queue edits and WebKit fallback discard overlapping audio")
    func invalidateOverlap() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 8)
        defer { self.stop(url) }
        let audio = try await self.start(.linear, songs: PlayerHarness.songs("a", "b", "c"), url: url)
        let outgoing = audio.engine
        for pass in 0 ... 2 {
            try #require(await eventually { audio.prepared?.incoming?.currentItem?.status == .readyToPlay })
            await self.player.seek(to: 6)
            try #require(await eventually(timeout: .seconds(3)) { (audio.prepared?.incoming?.currentTime().seconds ?? 0) > 0.05 })
            let incoming = try #require(audio.prepared?.incoming)
            switch pass {
            case 0:
                await self.player.seek(to: 1)
            case 1:
                self.player.queueEditor.commit { $0 = PlaybackQueue(entries: [$0.entries[0], $0.entries[2]]) }
            default:
                self.player.showVideo = true
                self.player.transport.syncVideoRecording()
            }
            #expect(incoming.rate == 0)
            #expect(incoming.currentItem == nil)
        }
        #expect(outgoing.currentItem == nil)
        #expect(self.player.nativeAudio == nil)
        #expect(self.harness.web.loads.count == 1)
    }

    @Test("Transitions default to gapless and persist the selected style and bounded duration")
    func settings() throws {
        let settings = try IsolatedSettings()
        defer { settings.tearDown() }
        let manager = settings.make()
        #expect(manager.nativeTransition == .gapless)
        #expect(manager.crossfadeSeconds == 5)
        manager.transitionStyle = .smooth
        manager.crossfadeSeconds = 22
        let restored = settings.make()
        #expect(restored.nativeTransition == .init(style: .smooth, seconds: 12))
        #expect(restored.nativeTransition.incomingGain(at: 0.25) == 0.15625)
        restored.crossfadeSeconds = 0
        restored.transitionStyle = .linear
        #expect(restored.crossfadeSeconds == 1)
        #expect(restored.nativeTransition.incomingGain(at: 0.25) == 0.25)
    }
}
