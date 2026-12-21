import Foundation
import Testing
@testable import Kaset

@Suite("Music web sync", .serialized, .tags(.service))
@MainActor
struct MusicWebSyncTests {
    private let harness = PlayerHarness()

    private var player: PlayerService {
        self.harness.player
    }

    private func startConfirmed(_ ids: String...) async {
        await self.player.playQueue(ids.map { TestFixtures.makeSong(id: $0, duration: 200) }, startingAt: 0)
        self.harness.confirm()
    }

    private func injectionResult(_ videoId: String, reason: String) {
        self.harness.send([
            "type": "QUEUE_INJECTION_RESULT", "videoId": .string(videoId),
            "success": .bool(reason == "queue-readback-confirmed"), "reason": .string(reason),
        ])
    }

    @Test("A confirmed load injects the next entry, and a confirmed injection is adopted gaplessly")
    func gaplessHandoffAdoptsInjectedTrack() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a", "b", "c")
        #expect(self.harness.web.calls.contains(.inject(videoId: "b", after: "a")))
        self.injectionResult("b", reason: "queue-readback-confirmed")
        let token = self.harness.load?.token
        self.harness.web.reset()

        self.harness.end()
        #expect(self.player.state == .loading)
        self.harness.confirm("b", progress: 1)

        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.player.currentIndex == 1)
        #expect(self.harness.load?.token == token)
        #expect(self.harness.web.loads.isEmpty)
        #expect(await eventually { self.harness.web.calls.contains(.inject(videoId: "c", after: "b")) })
    }

    @Test("A handoff that never arrives falls back to loading the next track")
    func handoffTimeoutFallsBack() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a", "b")
        self.injectionResult("b", reason: "queue-readback-confirmed")
        self.harness.end()

        #expect(await eventually { self.harness.load?.videoId == "b" })
        #expect(self.harness.web.loads.last?.videoId == "b")
    }

    @Test("Injection retries only while the page queue is not ready")
    func injectionRetry() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a", "b")
        self.injectionResult("b", reason: "queue-source-not-ready")
        #expect(await eventually { self.player.webSync.injection == .pending(videoId: "b", attempt: 2) })

        self.injectionResult("b", reason: "menu-timeout")
        #expect(self.player.webSync.injection == .failed(videoId: "b"))
        self.harness.end()
        #expect(await eventually { self.harness.load?.videoId == "b" })
    }

    @Test("Unexpected page drift reloads the bound track, and drift near the end advances")
    func driftRecovery() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a", "b")
        self.harness.confirm(progress: 50)
        self.harness.web.reset()

        self.harness.confirm("other", progress: 0)
        #expect(self.harness.web.loads.map(\.videoId) == ["a"])
        #expect(self.harness.load?.startAt == 50)

        self.harness.confirm(progress: 50)
        self.harness.confirm(progress: 199)
        self.harness.confirm("other")
        #expect(await eventually { self.harness.load?.videoId == "b" })
    }

    @Test("A track end and a near-end drift for the same load advance only once")
    func duplicateEndSignalsAdvanceOnce() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a", "b", "c")
        self.harness.confirm(progress: 199)

        self.harness.end()
        self.harness.confirm("autoplay", progress: 199)

        #expect(await eventually { self.harness.load?.videoId == "b" })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.harness.web.loads.map(\.videoId).filter { $0 == "c" }.isEmpty)
    }

    @Test("Ads mark the player without moving the clock or ending the track")
    func adsAreIsolated() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a", "b")
        self.harness.confirm(progress: 30)
        self.harness.confirm("creative", progress: 2, duration: 15, isAd: true)

        #expect(self.player.isShowingAd)
        #expect(self.player.progress == 30)
        #expect(self.player.webSync.isAdProgressing)
        #expect(self.player.currentTrack?.videoId == "a")

        self.harness.confirm(progress: 31)
        #expect(!self.player.isShowingAd)
        #expect(self.player.progress == 31)
    }

    @Test("A deferred track keeps the page paused until the user resumes")
    func deferredBindingSuppressesPlayback() async {
        defer { self.harness.tearDown() }
        self.player.playbackQueue = PlaybackQueue(songs: PlayerHarness.songs("a"))
        self.player.currentTrack = self.player.queue.first
        self.player.binding = .deferred(resumeAt: 42)

        self.harness.send(["type": "STATE_UPDATE", "token": "home", "videoId": "x", "isPlaying": true])
        #expect(self.harness.web.calls == [.pause])

        await self.player.resume()
        #expect(self.harness.load?.startAt == 42)
        #expect(self.harness.load?.wantsPlayback == true)
    }

    @Test("WebKit recovery preserves the playback settings reason after loading or advancing", arguments: [false, true])
    func preferenceRecovery(advance: Bool) async {
        defer { self.harness.tearDown() }
        self.player.transport.nativeQuality = { nil }
        await self.startConfirmed("a", "b")
        if advance {
            self.injectionResult("b", reason: "queue-readback-confirmed")
            self.harness.end()
            self.harness.confirm("b", progress: 1)
        }
        let token = self.harness.load?.token
        self.player.webSync.contentProcessTerminated()
        #expect(self.harness.load?.token != token)
        #expect(self.harness.load?.videoId == (advance ? "b" : "a"))
        #expect(self.harness.load?.webReason == .preferences)
    }

    @Test("Navigation failure defers the track and a crashed page reloads it")
    func pageFailureRecovery() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a")
        self.harness.confirm(progress: 20)

        self.player.webSync.contentProcessTerminated()
        #expect(self.harness.load?.startAt == 20)
        #expect(self.harness.load?.wantsPlayback == true)

        self.player.webSync.navigationFailed()
        #expect(self.player.binding == .deferred(resumeAt: 20))
        #expect(self.player.state == .paused)
    }
}

extension MusicWebSyncTests {
    @Test("The later of AirPlay and Next wins while a Mix is loading", arguments: [false, true], [false, true])
    func airPlayAndNext(airPlayLast: Bool, confirmBeforeResponse: Bool) async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer {
            self.player.transport.stop()
            self.harness.tearDown()
            try? FileManager.default.removeItem(at: url)
        }
        let gate = AsyncGate()
        self.harness.client.mixQueueResult = RadioQueueResult(songs: PlayerHarness.songs("a"), continuationToken: "next")
        self.harness.client.mixQueueContinuationGate = gate
        self.harness.client.mixQueueContinuationResult = RadioQueueResult(songs: PlayerHarness.songs("b"), continuationToken: nil)
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        self.player.volume = 0
        await self.player.playWithMix(playlistId: "RDmix", startVideoId: nil)
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying && self.player.progress > 0 })
        if !airPlayLast {
            self.player.showAirPlayPicker()
        }
        let next = Task { await self.player.next() }
        #expect(await eventually { self.harness.client.getMixQueueContinuationCallCount == 1 })
        if airPlayLast {
            self.player.showAirPlayPicker()
        }
        #expect(!self.harness.web.calls.contains(.airPlayPicker))
        if confirmBeforeResponse {
            self.harness.confirm("a")
        }
        await gate.open()
        await next.value
        #expect(self.player.queue.map(\.videoId) == ["a", "b"])
        #expect(self.player.currentTrack?.videoId == (airPlayLast ? "a" : "b"))
        #expect(self.player.binding.wantsPlayback)
        let load = try #require(self.harness.web.loads.first)
        self.harness.send(["type": "STATE_UPDATE", "token": .string(load.token), "videoId": "a", "hasReadyMedia": true, "isPlaying": true])
        #expect(self.harness.web.calls.filter { $0 == .airPlayPicker }.count == (airPlayLast ? 1 : 0))
    }

    private func interruptAirPlay() async throws -> MusicWebLoad {
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in
            try await Task.sleep(for: .seconds(10))
            throw URLError(.cancelled)
        }
        await self.player.play(videoId: "a")
        await self.player.seek(to: 15)
        self.player.showAirPlayPicker()
        let first = try #require(self.harness.web.loads.first)
        self.player.webSync.navigationFailed()
        #expect(self.player.binding == .deferred(resumeAt: 15))
        return first
    }

    @Test("An interrupted AirPlay request retries on the same song and opens once", arguments: [false, true])
    func airPlayNavigationRetry(resume: Bool) async throws {
        defer {
            self.player.transport.stop()
            self.harness.tearDown()
        }
        let first = try await self.interruptAirPlay()
        if resume {
            await self.player.resume()
        } else {
            self.player.showAirPlayPicker()
        }
        #expect(self.player.nativeAudio == nil)
        #expect(self.harness.web.loads.count == 2)
        #expect(self.harness.load?.token != first.token)
        #expect(self.harness.load?.startAt == 15)
        #expect(self.player.binding.wantsPlayback == resume)
        self.harness.send(["type": "STATE_UPDATE", "token": .string(first.token), "videoId": "a", "hasReadyMedia": true])
        #expect(!self.harness.web.calls.contains(.airPlayPicker))
        self.harness.confirm(playing: resume)
        self.harness.confirm(playing: resume)
        #expect(self.harness.web.calls.filter { $0 == .airPlayPicker }.count == 1)
    }

    @Test("Changing songs cancels an interrupted AirPlay request")
    func replaceAirPlayTrack() async throws {
        defer { self.harness.tearDown() }
        _ = try await self.interruptAirPlay()
        self.player.transport.nativeQuality = { nil }
        await self.player.play(videoId: "b")
        self.harness.confirm()
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(!self.harness.web.calls.contains(.airPlayPicker))
    }

    @Test("Enabling native audio preserves WebKit during AirPlay or ads", arguments: [false, true])
    func keepsWebPlayback(duringAd: Bool) async {
        defer {
            self.player.transport.stop()
            self.harness.tearDown()
        }
        await self.player.play(videoId: "a")
        self.harness.confirm(progress: 13)
        if duringAd {
            self.harness.confirm("creative", isAd: true)
        } else {
            self.player.webSync.handle(.airPlay(isConnected: true))
        }
        let load = self.harness.load
        self.harness.web.reset()
        self.player.transport.nativeQuality = { .auto }
        self.player.transport.resolveAudio = { _, _ in throw URLError(.resourceUnavailable) }
        self.player.audioPreferenceChanged()
        #expect(self.harness.web.calls.isEmpty)
        #expect(self.harness.load == load)
        #expect(self.player.isPlaying)
        #expect(self.player.nativeAudio == nil)
    }

    @Test("AirPlay events update the player")
    func airPlayEvents() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a")
        self.harness.send(["type": "AIRPLAY_STATUS", "isConnected": true])
        #expect(self.player.isAirPlayConnected)
    }

    @Test("Accepted state updates and seeks drive the synced-lyrics line; ad samples hold it")
    func lyricsFollowAcceptedState() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a")
        self.player.lyricsTimeline.start(lineRanges: [
            SyncedLyricLineRange(startMs: 0, endMs: 1000),
            SyncedLyricLineRange(startMs: 1000, endMs: 5000),
        ])
        defer { self.player.lyricsTimeline.stop() }

        self.harness.confirm(progress: 1.5)
        #expect(self.player.currentLyricsLineIndex == 1)
        #expect((self.player.currentLyricsDisplayTimeMs ?? 0) >= 1500)

        self.harness.confirm(progress: 0.2, isAd: true)
        #expect(self.player.currentLyricsLineIndex == 1)

        await self.player.seek(to: 0.3)
        #expect(self.player.currentLyricsLineIndex == 0)
    }

    @Test("Changing tracks drops the previous track's lyrics position")
    func trackChangeResetsLyricsClock() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a", "b")
        self.player.lyricsTimeline.start(lineRanges: [SyncedLyricLineRange(startMs: 1000, endMs: 5000)])
        defer { self.player.lyricsTimeline.stop() }
        self.harness.confirm(progress: 1.5)
        #expect(self.player.currentLyricsLineIndex == 0)

        await self.player.next()
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.player.currentLyricsLineIndex == nil)
        #expect(self.player.lyricsTimeline.clock.anchor == nil)
    }

    @Test("Steady-state WebView ticks advance progress without invalidating discrete properties")
    func steadyStateTicksDoNotInvalidateDiscreteObservers() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a", "b")

        let stateChanges = observeChanges { _ = self.player.state }
        let durationChanges = observeChanges { _ = self.player.duration }
        let adChanges = observeChanges { _ = self.player.isShowingAd }
        let airPlayChanges = observeChanges { _ = self.player.isAirPlayConnected }
        let videoIdChanges = observeChanges { _ = self.player.playbackStateVideoId }
        let progressChanges = observeChanges { _ = self.player.progress }

        for progress in [1.0, 1.5, 2.0, 2.5] {
            self.harness.confirm(progress: progress, duration: 200)
            self.player.webSync.handle(.airPlay(isConnected: false))
        }
        #expect(self.player.progress == 2.5)
        #expect(progressChanges.count == 1)
        #expect(stateChanges.isEmpty)
        #expect(durationChanges.isEmpty)
        #expect(adChanges.isEmpty)
        #expect(airPlayChanges.isEmpty)
        #expect(videoIdChanges.isEmpty)

        self.player.transport.pause()
        let pausedProgressChanges = observeChanges { _ = self.player.progress }
        self.harness.confirm(playing: false, progress: 2.5, duration: 200)
        self.harness.confirm(playing: false, progress: 2.5, duration: 200)
        #expect(pausedProgressChanges.isEmpty)
    }

    @Test("WebView playback transitions immediately invalidate observed properties")
    func transitionsInvalidateDiscreteObservers() async {
        defer { self.harness.tearDown() }
        await self.startConfirmed("a", "b")

        let adStart = observeChanges { _ = self.player.isShowingAd }
        self.harness.confirm("creative", progress: 1, duration: 15, isAd: true)
        #expect(adStart.count == 1)

        let adSteady = observeChanges { _ = self.player.isShowingAd }
        self.harness.confirm("creative", progress: 2, duration: 15, isAd: true)
        #expect(adSteady.isEmpty)
        self.harness.confirm(progress: 3, duration: 200)
        #expect(adSteady.count == 1)

        let airPlayOn = observeChanges { _ = self.player.isAirPlayConnected }
        self.player.webSync.handle(.airPlay(isConnected: true))
        #expect(airPlayOn.count == 1)

        let airPlaySteady = observeChanges { _ = self.player.isAirPlayConnected }
        self.player.webSync.handle(.airPlay(isConnected: true))
        #expect(airPlaySteady.isEmpty)
        self.player.webSync.handle(.airPlay(isConnected: false))
        #expect(airPlaySteady.count == 1)

        let durationChanges = observeChanges { _ = self.player.duration }
        let videoIdChanges = observeChanges { _ = self.player.playbackStateVideoId }
        self.harness.confirm(progress: 4, duration: 240)
        #expect(durationChanges.count == 1)

        await self.player.next()
        self.harness.confirm("b", progress: 1, duration: 200)
        #expect(videoIdChanges.count == 1)
    }
}
