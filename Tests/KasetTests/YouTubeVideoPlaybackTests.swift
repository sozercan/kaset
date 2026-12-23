import Foundation
import Testing
@testable import Kaset

@Suite("YouTubeVideoPlayback", .serialized, .tags(.service), .timeLimit(.minutes(1)))
@MainActor
struct YouTubeVideoPlaybackTests {
    private let controller = MockYouTubeWatchPlaybackController()
    private let sut: YouTubePlayerService

    init() {
        self.sut = YouTubePlayerService(
            playbackController: self.controller,
            shouldPopOutOnNavigateAway: { true },
            playbackLoadingTimeout: .milliseconds(50)
        )
    }

    private var playback: YouTubeVideoPlayback {
        self.sut.playback
    }

    private func start(_ id: String = "a", progress: Double = 10, playing: Bool = true) {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: id))
        self.playback.update(playbackSample(id, playing: playing, progress: progress))
    }

    @Test("Pausing an in-flight load defers it and resume reloads at the requested start")
    func pauseDuringLoadDefers() {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"), startAt: 30)
        self.controller.cancelsLoad = true
        self.sut.pause()
        #expect(self.playback.phase == .deferred)
        #expect(!self.sut.isPlaybackLoading)

        self.controller.cancelsLoad = false
        self.sut.resume()
        #expect(self.controller.loads.map(\.resumeAt) == [30, 30])
        #expect(self.playback.phase == .loading)
    }

    @Test("Pausing after the document settled keeps it live")
    func pauseAfterLoadKeepsDocument() {
        self.start()
        self.sut.pause()
        #expect(self.playback.phase == .live)
        self.sut.resume()
        #expect(self.controller.count("play") == 1)
        #expect(self.controller.loads.count == 1)
    }

    @Test("An identity switch reloads a playing video at its content position")
    func identitySwitchWhilePlaying() {
        self.start(progress: 42)
        self.sut.reloadForBrowserSession()
        #expect(self.controller.loads.last?.resumeAt == 42)
        #expect(self.sut.isPlaybackLoading)
    }

    @Test("Queued media keys survive profile confirmation but expire on an identity switch", arguments: [true, false])
    func queuedMediaKeys(confirmingProfile: Bool) async throws {
        let harness = PlayerHarness()
        let saved = UserDefaults.standard.string(forKey: "selectedBrandId")
        defer {
            UserDefaults.standard.set(saved, forKey: "selectedBrandId")
            harness.tearDown()
        }
        let webKit = MockWebKitManager()
        webKit.sapisidValue = "mock-session"
        let auth = AuthService(webKitManager: webKit)
        let accounts = AccountService(ytMusicClient: harness.client, authService: auth, webKitManager: webKit)
        AppServices.bindPlayback(auth: auth, accounts: accounts, player: harness.player, youtubePlayer: self.sut)
        await auth.checkLoginStatus()
        let primary = MockUserAccountData.primaryAccount
        let brand = MockUserAccountData.brandAccountWithSigninURL
        UserDefaults.standard.set(primary.id, forKey: "selectedBrandId")
        harness.client.accountsListResponse = AccountsListResponse(googleEmail: "first@example.test", accounts: [primary, brand], selectedAccountID: primary.id)
        if !confirmingProfile {
            await accounts.fetchAccounts()
            await accounts.waitForSessionPin()
        }
        self.start()
        self.sut.popOutToWindow()
        self.sut.setUpNext([MockYouTubeClient.makeVideo(videoId: "b")])
        var issuedAt = self.playback.clock.issuedAt.nextUp
        if confirmingProfile {
            await accounts.fetchAccounts()
            await accounts.waitForSessionPin()
        } else {
            webKit.switchGate = { @MainActor in issuedAt = self.playback.clock.issuedAt.nextUp }
            try await accounts.switchAccount(to: brand)
        }
        #expect(accounts.verifiedAccountId == (confirmingProfile ? nil : brand.id))
        #expect(self.controller.cookieFreeStores == (confirmingProfile ? [true, false] : [false, true, false]))
        self.sut.handleRemotePause(issuedAtMilliseconds: issuedAt)
        #expect(self.playback.intent.wantsPlayback == !confirmingProfile)
        await self.sut.handleRemoteSkipForward(issuedAtMilliseconds: issuedAt.nextUp)
        #expect(self.sut.currentVideo?.videoId == (confirmingProfile ? "b" : "a"))
        #expect(self.controller.cookieFreeStores.last == false)
    }

    @Test("A paused identity switch waits for resume, follows paused progress, and reloads on page playback")
    func identitySwitchWhilePaused() {
        self.start(progress: 42)
        self.sut.pause()
        self.sut.reloadForBrowserSession()
        #expect(self.playback.phase == .deferred)
        #expect(self.controller.loads.count == 1)

        self.playback.update(playbackSample("a", playing: false, progress: 50))
        self.sut.resume()
        #expect(self.controller.loads.last?.resumeAt == 50)

        self.playback.update(playbackSample("a"))
        self.playback.update(playbackSample("a", playing: false, progress: 60))
        self.sut.reloadForBrowserSession()
        #expect(self.playback.phase == .deferred)
        self.playback.update(playbackSample("a"))
        #expect(self.controller.loads.last?.resumeAt == 60)
    }

    @Test("Explicit pause suppresses late playing samples and re-issues the pause")
    func explicitPauseSuppressesPlayback() {
        self.start()
        self.sut.pause()
        self.controller.clearLog()
        self.playback.update(playbackSample("a"))
        #expect(!self.sut.isPlaying)
        #expect(self.controller.log == ["pause"])
    }

    @Test("A never-started ready page resumes on the first toggle and a second toggle pauses")
    func toggleFollowsIntent() {
        self.start(playing: false)
        #expect(self.playback.intent == .stalled)
        self.sut.playPause()
        #expect(self.controller.count("play") == 1)
        self.sut.playPause()
        #expect(self.controller.count("pause") == 1)
    }

    @Test("Resume is confirmed only by samples issued after it without a pending native pause")
    func resumeConfirmation() {
        self.start()
        self.sut.pause()
        self.sut.handleRemoteResume(issuedAtMilliseconds: YouTubeIntentClock.nowMilliseconds + 1000)
        guard case let .resume(issuedAt) = self.playback.intent else {
            Issue.record("expected a resume intent")
            return
        }
        self.playback.update(playbackSample("a", configure: { $0.eventIssuedAtMilliseconds = issuedAt - 1 }))
        self.playback.update(playbackSample("a", configure: {
            $0.eventIssuedAtMilliseconds = issuedAt
            $0.nativePausePending = true
        }))
        #expect(self.playback.intent == .resume(issuedAt: issuedAt))
        self.playback.update(playbackSample("a", configure: { $0.eventIssuedAtMilliseconds = issuedAt }))
        #expect(self.playback.intent == .play)
    }

    @Test("A page pause after established playback becomes a resumable pause")
    func pagePauseIsAuthoritative() {
        self.start()
        self.playback.update(playbackSample("a", playing: false))
        #expect(self.playback.intent == .pause(explicit: false))
        self.sut.playPause()
        #expect(self.controller.count("play") == 1)
    }

    @Test("An end concludes once, publishes a distinct video end, and replay can end again")
    func endConcludesOnce() {
        self.start()
        let now = YouTubeIntentClock.nowMilliseconds + 100
        #expect(self.playback.end(videoId: "a", eventIssuedAt: now))
        let firstEnd = self.sut.lastVideoEnd
        #expect(!self.playback.end(videoId: "a", eventIssuedAt: now + 1))
        #expect(self.sut.watchConclusion != nil)
        #expect(!self.sut.isPlaying)

        self.sut.resume()
        self.playback.update(playbackSample("a"))
        #expect(self.playback.end(videoId: "a", eventIssuedAt: YouTubeIntentClock.nowMilliseconds + 200))
        #expect(self.sut.lastVideoEnd != firstEnd)
        #expect(self.sut.lastVideoEnd?.videoId == "a")
    }

    @Test("Stale, foreign, and advertisement ends are ignored")
    func staleEndsIgnored() {
        self.start()
        self.sut.pause()
        #expect(!self.playback.end(videoId: "a", eventIssuedAt: YouTubeIntentClock.nowMilliseconds - 1000))
        #expect(!self.playback.end(videoId: "other", eventIssuedAt: nil))
        self.playback.update(playbackSample("a", configure: { $0.isAd = true }))
        #expect(!self.playback.end(videoId: "a", eventIssuedAt: nil))
        #expect(self.sut.watchConclusion == nil)
    }
}

extension YouTubeVideoPlaybackTests {
    @Test("A deferred seek survives late samples until the new document loads", arguments: [35.0, 100.0], [false, true])
    func seekAfterStoreChange(target: Double, changeStore: Bool) {
        let auth = AuthService(webKitManager: MockWebKitManager())
        auth.signIn()
        self.sut.authService = auth
        self.start(progress: 42)
        self.sut.pause()
        auth.publish(.selected(.primary, changeStore ? .unconfirmed : .reported))
        self.sut.reloadForBrowserSession()
        #expect(self.controller.cookieFreeStores == [false, changeStore])
        #expect(self.controller.loads.count == 1)
        self.controller.clearLog()
        self.sut.seek(to: target)
        self.playback.update(playbackSample("a", playing: false, progress: 42))
        self.playback.update(playbackSample("other", playing: false, progress: 12))
        #expect(self.controller.log.isEmpty)
        #expect(self.sut.currentVideo?.videoId == "a")
        #expect(self.sut.progress == target)
        #expect(self.playback.phase == .deferred)
        self.sut.resume()
        #expect(self.controller.loads.count == 2)
        #expect(self.controller.loads.last?.videoId == "a")
        #expect(self.controller.loads.last?.resumeAt == (target == 100 ? nil : target))
    }

    @Test("Seeking to the end pauses and concludes without publishing a natural end")
    func seekToEndConcludes() {
        self.start()
        self.controller.clearLog()
        self.sut.seek(to: 99.8)
        #expect(self.controller.log == ["cancelSeek", "seek(99.5)", "pause"])
        #expect(self.sut.watchConclusion != nil)
        #expect(self.sut.lastVideoEnd == nil)
        #expect(self.sut.progress == 100)
    }

    @Test("Relative seeks coalesce within a second and clamp at the start")
    func relativeSeeksCoalesce() {
        self.start(progress: 80)
        self.sut.seekBackward()
        self.playback.update(playbackSample("a", progress: 79))
        self.sut.seekBackward()
        self.sut.seekBackward(by: 500)
        #expect(self.controller.log.suffix(3) == ["recoverySeek(50.0,a)", "recoverySeek(20.0,a)", "recoverySeek(0.0,a)"])
    }

    @Test("Seeks are ignored while an ad plays and live media never seeks to the end")
    func seekGuards() {
        self.start()
        self.playback.update(playbackSample("a", configure: { $0.isAd = true }))
        self.sut.seek(to: 20)
        self.sut.handleRemoteSeek(to: 20, issuedAtMilliseconds: YouTubeIntentClock.nowMilliseconds + 10)
        #expect(!self.controller.log.contains { $0.hasPrefix("recoverySeek") })

        self.playback.update(playbackSample("a", configure: { $0.isLive = true }))
        self.sut.seek(to: 100)
        #expect(self.controller.log.last == "recoverySeek(100.0,a)")
    }

    @Test("A pending seek drives recovery until the page settles it")
    func pendingSeekSettles() {
        self.start(progress: 10)
        self.sut.seek(to: 50)
        #expect(self.playback.resumePoint == 50)
        self.playback.seekSettled(videoId: "a", target: 50)
        self.playback.update(playbackSample("a", progress: 52))
        #expect(self.playback.resumePoint == 52)
    }

    @Test("The page drifting to another video starts a new watch and reloads deferred identity")
    func driftFollows() {
        self.start()
        let activity = self.sut.watchActivity
        self.playback.update(playbackSample("b", ready: false, configure: { $0.title = "Next" }))
        #expect(self.sut.currentVideo?.videoId == "b")
        #expect(self.sut.currentVideo?.title == "Next")
        #expect(self.sut.isPlaybackLoading)
        #expect(self.sut.watchActivity != activity)

        self.playback.update(playbackSample("b", playing: false))
        self.sut.pause()
        self.sut.reloadForBrowserSession()
        self.playback.update(playbackSample("c", playing: false))
        #expect(self.sut.currentVideo?.videoId == "c")
        #expect(self.playback.phase == .deferred)
    }

    @Test("After an end, drift requires ready media bound to the new video")
    func concludedDriftNeedsBoundMedia() {
        self.start()
        self.playback.end(videoId: "a", eventIssuedAt: nil)
        self.playback.update(playbackSample("b", configure: { $0.boundVideoId = "a" }))
        #expect(self.sut.currentVideo?.videoId == "a")
        self.playback.update(playbackSample("b"))
        #expect(self.sut.currentVideo?.videoId == "b")
    }

    @Test("After a natural end a deferred reload follows a new paused video with ready media", arguments: [false, true])
    func deferredDriftAfterEnd(pauseAfterEnd: Bool) {
        self.start()
        self.playback.end(videoId: "a", eventIssuedAt: YouTubeIntentClock.nowMilliseconds + 100)
        if pauseAfterEnd {
            self.sut.pause()
        }
        self.sut.reloadForBrowserSession()
        self.playback.update(playbackSample("b", playing: false, progress: 24))
        #expect(self.sut.currentVideo?.videoId == "b")
        #expect(self.playback.phase == .deferred)
        self.sut.resume()
        #expect(self.controller.loads.last?.videoId == "b")
        #expect(self.controller.loads.last?.resumeAt == 24)
    }

    @Test("Only the current content's media errors defer a reload")
    func mediaErrorsDefer() {
        self.start()
        self.playback.update(playbackSample("a", configure: {
            $0.hasMediaError = true
            $0.isAd = true
        }))
        self.playback.update(playbackSample("a", configure: {
            $0.hasMediaError = true
            $0.boundVideoId = "old"
        }))
        #expect(self.playback.phase == .live)

        self.playback.update(playbackSample(nil, ready: false, configure: { $0.hasMediaError = true }))
        #expect(self.playback.phase == .deferred)
        self.sut.resume()
        #expect(self.controller.loads.last?.resumeAt == 10)
    }

    @Test("A load that never becomes ready is cancelled and deferred after the timeout")
    func loadingTimeoutDefers() async throws {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        try await waitUntil { self.playback.phase == .deferred }
        #expect(self.controller.count("cancelLoad") == 1)
        self.playback.update(playbackSample("a", playing: false))
        #expect(self.playback.phase == .deferred)
    }

    @Test("Media options wait for content while a preroll ad plays first")
    func mediaOptionsWaitForPrerollAd() async throws {
        self.sut.play(video: MockYouTubeClient.makeVideo(videoId: "a"))
        self.playback.update(playbackSample("a", configure: { $0.isAd = true }))
        self.playback.update(playbackSample("a", progress: 12, configure: { $0.isAd = true }))
        await Task.yield()
        #expect(self.controller.count("mediaOptions") == 0)

        self.playback.update(playbackSample("a"))
        try await waitUntil { self.controller.count("mediaOptions") == 1 }
    }

    @Test("Process termination reloads a playing video and defers a paused one")
    func processTermination() {
        self.start(progress: 33)
        self.playback.recoverAfterProcessTermination()
        #expect(self.controller.loads.last?.resumeAt == 33)

        self.sut.pause()
        self.playback.recoverAfterProcessTermination()
        #expect(self.playback.phase == .deferred)
        #expect(self.controller.loads.count == 2)
    }

    @Test("Liveness comes from ready bound media, not leading metadata")
    func livenessFromBoundMedia() {
        self.start()
        self.playback.update(playbackSample("a", configure: {
            $0.isLive = true
            $0.boundVideoId = "old"
        }))
        #expect(self.sut.currentVideo?.isLive == false)
        self.playback.update(playbackSample("a", configure: { $0.isLive = true }))
        #expect(self.sut.currentVideo?.isLive == true)
    }
}

@Suite("YouTubeIntentClock")
struct YouTubeIntentClockTests {
    @Test("Remote commands need a newer timestamp, an equal remote owner, and bounded skew")
    func remoteAdmission() {
        var clock = YouTubeIntentClock()
        clock.beginLocal(now: 1000)
        #expect(!clock.accepts(remoteAt: 999, now: 1000))
        let first = clock.admit(remoteAt: 1500, now: 1000)
        let repeated = clock.admit(remoteAt: 1500, now: 1000)
        #expect(first && repeated)
        #expect(!clock.accepts(remoteAt: 7000, now: 1000))
        clock.beginLocal(now: 1500)
        #expect(!clock.accepts(remoteAt: 1500, now: 1500))
        #expect(clock.isStale(eventAt: 1499.9))
        #expect(!clock.isStale(eventAt: 1500.4))
    }
}
