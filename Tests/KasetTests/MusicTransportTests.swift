import AppKit
import Testing
@testable import Kaset

@Suite("Music transport", .serialized, .tags(.service))
@MainActor
struct MusicTransportTests {
    private let harness = PlayerHarness()

    private var player: PlayerService {
        self.harness.player
    }

    private func start(_ ids: String..., at index: Int = 0) async {
        await self.player.playQueue(ids.map { TestFixtures.makeSong(id: $0, duration: 200) }, startingAt: index)
        self.harness.confirm()
    }

    private func sleepSystem() {
        let delegate = AppDelegate()
        delegate.playerService = self.player
        delegate.systemWillSleep(Notification(name: NSWorkspace.willSleepNotification))
    }

    @Test("Returning to native playback after a WebKit track ends waits for Replay and starts at zero")
    func replayAfterWebPlayback() async {
        defer {
            self.player.transport.stop()
            self.harness.tearDown()
        }
        await self.start("a")
        self.player.transport.markEnded()
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in throw URLError(.cancelled) }
        self.player.audioPreferenceChanged()
        #expect(self.player.state == .ended)
        #expect(self.player.nativeAudio == nil)
        #expect(!self.player.binding.wantsPlayback)
        self.player.transport.resume()
        #expect(self.player.nativeAudio != nil)
        #expect(self.harness.load?.startAt == 0)
        #expect(self.player.binding.wantsPlayback)
        #expect(self.harness.web.loads.count == 1)
    }

    @Test("Sleep supersedes a pending Next request before radio results arrive")
    func sleepDuringNext() async {
        defer {
            self.player.transport.stop()
            self.harness.tearDown()
        }
        let gate = AsyncGate()
        self.harness.client.getRadioQueueGate = gate
        self.harness.client.radioQueueSongs["a"] = PlayerHarness.songs("b")
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in
            try await Task.sleep(for: .seconds(10))
            throw URLError(.cancelled)
        }
        await self.player.play(videoId: "a")
        let next = Task { await self.player.next() }
        #expect(await eventually { self.harness.client.getRadioQueueCalled })
        self.sleepSystem()
        await gate.open()
        await next.value
        #expect(self.player.currentTrack?.videoId == "a")
        #expect(!self.player.binding.wantsPlayback)
        #expect(self.player.state == .paused)
    }

    @Test("The equalizer and explicit video requests use WebKit without resolving native audio")
    func webPlaybackRoutes() async {
        defer { self.harness.tearDown() }
        let manager = SettingsManager(defaults: self.harness.defaults, applyLocalization: { _ = $0 })
        self.player.transport.nativeQuality = { manager.nativeAudioQuality(equalizerEnabled: true) }
        var resolved = false
        self.player.transport.resolveAudio = { _, _ in
            resolved = true
            throw URLError(.resourceUnavailable)
        }
        await self.player.play(videoId: "a")
        #expect(self.harness.web.loads.first?.videoId == "a")
        self.player.transport.nativeQuality = { manager.nativeAudioQuality(equalizerEnabled: false) }
        self.player.showVideo = true
        self.player.presentation.videoWindowDidOpen()
        await self.player.play(videoId: "b")
        #expect(self.harness.web.loads.last?.videoId == "b")
        #expect(self.player.nativeAudio == nil)
        #expect(!resolved)
    }

    @Test("Sleep keeps an unconfirmed WebKit fallback paused when media becomes ready")
    func sleepDuringFallback() async throws {
        defer { self.harness.tearDown() }
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in throw URLError(.resourceUnavailable) }
        await self.player.play(videoId: "a")
        try #require(await eventually { self.harness.web.loads.count == 1 })
        #expect(PlayerControl.playPause(self.player).symbol == "pause.fill")
        self.sleepSystem()
        #expect(PlayerControl.playPause(self.player).symbol == "play.fill")
        self.harness.confirm(playing: true)
        #expect(!self.player.binding.wantsPlayback)
        #expect(self.player.state == .paused)
        #expect(self.harness.web.calls.last == .pause)
    }

    @Test("Playing a queue loads the start entry and confirms only on matching ready media")
    func playQueueLoadsAndConfirms() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 1)
        let load = self.harness.load
        #expect(load?.videoId == "b")
        #expect(load?.wantsPlayback == true)
        #expect(self.harness.web.loads == [load].compactMap(\.self))
        #expect(self.player.state == .loading)

        self.harness.send(["type": "STATE_UPDATE", "token": "stale", "videoId": "b", "isPlaying": true, "hasReadyMedia": true])
        self.harness.confirm("a")
        #expect(self.player.state == .loading)

        self.harness.confirm(progress: 12)
        #expect(self.player.binding == .loaded(load ?? MusicWebLoad(videoId: "", startAt: 0, wantsPlayback: false, route: .web(.preferences))))
        #expect(self.player.state == .playing)
        #expect(self.player.progress == 12)
    }

    @Test("Buffering native playback offers pause and respects it until resumed")
    func buffering() async throws {
        defer {
            self.player.transport.stop()
            self.harness.tearDown()
        }
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in
            try await Task.sleep(for: .seconds(10))
            throw URLError(.cancelled)
        }
        await self.player.play(videoId: "a")
        let track = try #require(self.player.currentTrack)
        let loading = NowPlayingTimeline(duration: 0, elapsed: 0, rate: 0)
        #expect(NowPlayingManager.desiredClaim(for: self.player, activeVideo: nil) == .claim(title: track.playerTitle, artist: track.artistsDisplay, playbackState: .playing, timeline: loading))
        self.player.state = .playing
        self.player.updatePlaybackState(isPlaying: false, progress: 3, duration: 10, observedVideoId: "a", isBuffering: true)
        #expect(self.player.state == .buffering)
        let stalled = NowPlayingTimeline(duration: 10, elapsed: 3, rate: 0)
        #expect(NowPlayingManager.desiredClaim(for: self.player, activeVideo: nil) == .claim(title: track.playerTitle, artist: track.artistsDisplay, playbackState: .playing, timeline: stalled))
        #expect(PlayerControl.playPause(self.player).symbol == "pause.fill")
        await self.player.playPause()
        #expect(self.player.state == .paused)
        #expect(!self.player.binding.wantsPlayback)
        #expect(NowPlayingManager.desiredClaim(for: self.player, activeVideo: nil) == .claim(title: track.playerTitle, artist: track.artistsDisplay, playbackState: .paused, timeline: stalled))
        #expect(PlayerControl.playPause(self.player).symbol == "play.fill")
    }

    @Test("Repeat All restarts a resolving native load at zero without seeking an empty player")
    func repeatDuringResolution() async throws {
        defer {
            self.player.transport.stop()
            self.harness.tearDown()
        }
        let gate = AsyncGate()
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in
            await gate.wait()
            throw URLError(.resourceUnavailable)
        }
        self.player.repeatMode = .all
        await self.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        await self.player.seek(to: 15)
        let token = self.harness.load?.token
        await self.player.next()
        #expect(self.player.state == .loading)
        #expect(self.harness.load?.startAt == 0)
        #expect(self.harness.load?.token == token)
        #expect(self.player.binding.wantsPlayback)
        await gate.open()
        try #require(await eventually { self.harness.web.loads.count == 1 })
        #expect(self.harness.web.loads.first?.startAt == 0)
    }

    @Test("Pause and resume drive the page without reloading it")
    func pauseResume() async {
        defer { self.harness.tearDown() }
        await self.start("a")
        self.harness.web.reset()

        await self.player.pause()
        #expect(self.player.state == .paused)
        #expect(self.player.binding.wantsPlayback == false)
        self.harness.confirm(playing: true, progress: 5)
        #expect(self.harness.web.calls == [.pause, .pause])
        #expect(self.player.state == .paused)

        await self.player.resume()
        #expect(self.harness.web.calls.last == .play)
        #expect(self.harness.web.loads.isEmpty)
        self.harness.confirm(progress: 6)
        #expect(self.player.state == .playing)
    }

    @Test("Next and previous move through the queue, and previous restarts after three seconds")
    func nextPrevious() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b", "c")
        await self.player.next()
        #expect(self.harness.load?.videoId == "b")
        self.harness.confirm(progress: 10)

        await self.player.previous()
        #expect(self.harness.web.calls.last == .seek(0))
        #expect(self.player.currentTrack?.videoId == "b")

        self.harness.confirm(progress: 1)
        await self.player.previous()
        #expect(self.harness.load?.videoId == "a")
        #expect(self.player.currentIndex == 0)
    }

    @Test("A matching track end advances, a stale one is ignored, and the queue end stops")
    func trackEndAdvances() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b")
        self.harness.send(["type": "TRACK_ENDED", "token": "stale", "videoId": "a"])
        self.harness.end("other")
        try? await Task.sleep(for: .milliseconds(30))
        #expect(self.player.currentTrack?.videoId == "a")

        self.harness.end()
        #expect(await eventually { self.harness.load?.videoId == "b" })
        self.harness.confirm()
        self.harness.end()
        #expect(await eventually { self.player.state == .ended })
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.player.binding.wantsPlayback == false)
    }

    @Test("Repeat all wraps to the first entry and repeat one restarts in place")
    func repeatModes() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b", at: 1)
        self.player.repeatMode = .all
        await self.player.seek(to: 200)
        #expect(self.harness.load?.videoId == "a")

        self.harness.confirm(progress: 50)
        self.player.repeatMode = .one
        let token = self.harness.load?.token
        self.harness.web.reset()
        self.harness.end()
        #expect(await eventually { self.harness.web.calls == [.seek(0), .play] })
        #expect(self.harness.load?.token == token)
        #expect(self.player.state == .playing)
    }

    @Test("Reaching the end while paused advances or repeats without starting playback")
    func pausedEndStaysPaused() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b")
        self.harness.confirm(progress: 50)
        await self.player.pause()

        await self.player.seek(to: 200)
        #expect(self.harness.load?.videoId == "b")
        #expect(self.harness.load?.wantsPlayback == false)
        #expect(self.player.state == .paused)

        self.harness.confirm(playing: false, progress: 50)
        self.player.repeatMode = .one
        self.harness.web.reset()
        await self.player.seek(to: 200)
        #expect(self.harness.web.calls == [.seek(0), .pause])
        #expect(self.player.state == .paused)
        #expect(self.player.binding.wantsPlayback == false)
    }
}

extension MusicTransportTests {
    @Test("Skipping past a single song with no queue starts its radio")
    func nextStartsRadio() async {
        defer { self.harness.tearDown() }
        self.harness.client.radioQueueSongs["solo"] = PlayerHarness.songs("solo", "r1", "r2")
        await self.player.play(song: TestFixtures.makeSong(id: "solo", duration: 200))
        self.harness.confirm()

        await self.player.next()

        #expect(self.harness.client.getRadioQueueVideoIds == ["solo"])
        #expect(self.player.queue.map(\.videoId) == ["solo", "r1", "r2"])
        #expect(self.player.currentTrack?.videoId == "r1")
    }

    @Test("Next survives a natural end while radio loads and respects a later pause", arguments: [false, true])
    func nextAcrossTrackEnd(pause: Bool) async {
        defer { self.harness.tearDown() }
        let gate = AsyncGate()
        self.harness.client.getRadioQueueGate = gate
        self.harness.client.radioQueueSongs["a"] = PlayerHarness.songs("b")
        await self.player.play(videoId: "a")
        self.harness.confirm()
        let next = Task { await self.player.next() }
        #expect(await eventually { self.harness.client.getRadioQueueCalled })
        self.harness.end()
        #expect(await eventually { self.player.state == .ended })
        if pause {
            await self.player.pause()
        }
        await gate.open()
        await next.value
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.player.binding.wantsPlayback == !pause)
    }

    @Test("A delayed Mix advances from the playing entry after queue edits", arguments: [false, true], [false, true])
    func editDuringMix(insertNext: Bool, pause: Bool) async throws {
        defer { self.harness.tearDown() }
        await self.start("a", "b", at: 1)
        let first = try #require(self.player.queueEntries.first)
        let gate = AsyncGate()
        self.player.queueLoader.mix = .init(token: "next", requiresAuth: false)
        self.harness.client.mixQueueContinuationGate = gate
        self.harness.client.mixQueueContinuationResult = RadioQueueResult(songs: PlayerHarness.songs("c"), continuationToken: nil)
        self.harness.end()
        #expect(await eventually { self.harness.client.getMixQueueContinuationCallCount == 1 })
        self.player.queueEditor.removeFromQueue(entryIDs: [first.id])
        if insertNext {
            self.player.queueEditor.insertNextInQueue(PlayerHarness.songs("c"))
        }
        if pause {
            await self.player.pause()
        }
        await gate.open()
        #expect(await eventually { self.player.currentTrack?.videoId == "c" })
        #expect(self.player.queue.map(\.videoId) == ["b", "c"])
        #expect(self.player.currentIndex == 1)
        #expect(self.player.binding.wantsPlayback == !pause)
    }

    @Test("Seeking while deferred or loading updates the start position")
    func seekBeforeConfirmation() async {
        defer { self.harness.tearDown() }
        await self.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        await self.player.seek(to: 40)
        #expect(self.harness.load?.startAt == 40)

        self.harness.web.reset()
        self.harness.confirm(progress: 0)
        #expect(self.harness.web.calls.first == .seek(40))
        #expect(self.player.progress == 40)
    }

    @Test("An episode replaces the queue and plays without queue ownership")
    func episodePlayback() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b")
        let episode = ArtistEpisode(videoId: "ep1", title: "Episode")
        await self.player.playEpisode(episode)
        #expect(self.player.queue.isEmpty)
        #expect(self.player.currentTrack == episode.playbackSong)
        #expect(self.player.queueEntryIDOwningCurrentPlayback == nil)
        #expect(self.harness.load?.videoId == "ep1")
    }

    @Test("A stale playback intent cannot replace the queue")
    func staleIntentIgnored() async {
        defer { self.harness.tearDown() }
        let stale = self.player.beginMusicPlaybackIntent()
        await self.start("a")
        let result = await self.player.playQueue(PlayerHarness.songs("x"), startingAt: 0, deferringSmartShuffleFill: true, intent: stale)
        #expect(result == nil)
        #expect(self.player.queue.map(\.videoId) == ["a"])
    }

    @Test("Volume is clamped, forwarded to the page, and mute restores the previous level")
    func volume() async {
        defer { self.harness.tearDown() }
        await self.player.setVolume(0.4)
        await self.player.toggleMute()
        #expect(self.player.volume == 0)
        await self.player.toggleMute()
        #expect(self.player.volume == 0.4)
        await self.player.setVolume(3)
        #expect(self.harness.web.calls.last == .volume(1))
    }

    @Test("Stop clears playback but keeps the queue")
    func stop() async {
        defer { self.harness.tearDown() }
        await self.start("a", "b")
        await self.player.stop()
        #expect(self.player.state == .idle)
        #expect(self.player.currentTrack == nil)
        #expect(self.player.binding == .idle)
        #expect(self.player.queue.count == 2)
    }
}
