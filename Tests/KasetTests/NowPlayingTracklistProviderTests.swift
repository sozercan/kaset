import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct NowPlayingTracklistProviderTests {
    private func makeWatchNextData(chapters: [YouTubeChapter]) -> WatchNextData {
        WatchNextData(
            videoTitle: "Long Mix",
            viewCountText: nil,
            publishedText: nil,
            channel: nil,
            related: [],
            chapters: chapters
        )
    }

    private func makeMixChapters(videoId: String = "mix1", count: Int = 3) -> [YouTubeChapter] {
        (0 ..< count).map { index in
            YouTubeChapter(
                videoId: videoId,
                title: "Artist \(index) - Track \(index)",
                startTime: TimeInterval(index) * 600,
                endTime: TimeInterval(index + 1) * 600,
                timeText: nil,
                thumbnailURL: nil
            )
        }
    }

    private func makeProvider(
        chapters: [YouTubeChapter],
        retryDelay: Duration = .seconds(1),
        maxTransientRetryAttempts: Int = 1
    ) -> (NowPlayingTracklistProvider, MockYouTubeClient) {
        let mockYouTube = MockYouTubeClient()
        mockYouTube.watchNextData = self.makeWatchNextData(chapters: chapters)
        let parser = MixTracklistParser(youTubeClient: mockYouTube)
        return (
            NowPlayingTracklistProvider(
                parser: parser,
                retryDelay: retryDelay,
                maxTransientRetryAttempts: maxTransientRetryAttempts
            ),
            mockYouTube
        )
    }

    private func waitUntil(
        timeout: Duration = .seconds(5),
        _ condition: @MainActor () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("Fetch is deferred until duration is known, then fires exactly once")
    func fetchDeferredUntilDurationKnown() async {
        let (provider, mockYouTube) = self.makeProvider(chapters: self.makeMixChapters())
        let track = TestFixtures.makeSong(id: "mix1", title: "Long Mix", duration: nil)

        provider.update(track: track, duration: 0)
        #expect(mockYouTube.getWatchNextCallCount == 0)

        provider.update(track: track, duration: 3600)
        await self.waitUntil { mockYouTube.getWatchNextCallCount >= 1 }
        #expect(mockYouTube.getWatchNextCallCount == 1)

        provider.update(track: track, duration: 3601)
        await self.waitUntil(timeout: .milliseconds(200)) { mockYouTube.getWatchNextCallCount > 1 }
        #expect(mockYouTube.getWatchNextCallCount == 1)
    }

    @Test("A fresh player duration overrides a stale short baked-in track duration")
    func freshPlayerDurationOverridesStaleTrackDuration() async {
        let (provider, mockYouTube) = self.makeProvider(chapters: self.makeMixChapters())
        let track = TestFixtures.makeSong(id: "mix1", title: "Long Mix", duration: 180)

        provider.update(track: track, duration: 0)
        await self.waitUntil(timeout: .milliseconds(200)) { mockYouTube.getWatchNextCallCount >= 1 }
        #expect(mockYouTube.getWatchNextCallCount == 0)

        provider.update(track: track, duration: 3600)
        await self.waitUntil { mockYouTube.getWatchNextCallCount >= 1 }
        #expect(mockYouTube.getWatchNextCallCount == 1)
    }

    @Test("A transient fetch failure retries once for the current video")
    func transientFailureRetriesCurrentVideo() async {
        let (provider, mockYouTube) = self.makeProvider(
            chapters: self.makeMixChapters(),
            retryDelay: .milliseconds(100)
        )
        mockYouTube.error = URLError(.timedOut)
        let track = TestFixtures.makeSong(id: "retry-mix", title: "Retry Mix", duration: 3600)

        provider.update(track: track, duration: 3600)
        await self.waitUntil { mockYouTube.getWatchNextCallCount == 1 }
        mockYouTube.error = nil

        await self.waitUntil { mockYouTube.getWatchNextCallCount == 2 }
        await self.waitUntil { provider.tracklist != nil }

        #expect(mockYouTube.getWatchNextCallCount == 2)
        #expect(provider.tracklist?.videoId == "retry-mix")
    }

    @Test("A confirmed non-mix result does not retry")
    func confirmedNonMixDoesNotRetry() async {
        let (provider, mockYouTube) = self.makeProvider(
            chapters: self.makeMixChapters(count: 2),
            retryDelay: .milliseconds(20)
        )
        let track = TestFixtures.makeSong(id: "regular", title: "Regular", duration: 3600)

        provider.update(track: track, duration: 3600)
        await self.waitUntil { mockYouTube.getWatchNextCallCount == 1 }
        await self.waitUntil(timeout: .milliseconds(100)) { mockYouTube.getWatchNextCallCount > 1 }

        #expect(mockYouTube.getWatchNextCallCount == 1)
        #expect(!provider.isParsing)
        #expect(provider.tracklist == nil)
    }

    @Test("Fetch is not attempted for short tracks even once duration is known")
    func fetchSkippedForShortTracks() async {
        let (provider, mockYouTube) = self.makeProvider(chapters: self.makeMixChapters())
        let track = TestFixtures.makeSong(id: "short1", title: "Regular Song", duration: nil)

        provider.update(track: track, duration: 240)
        await self.waitUntil(timeout: .milliseconds(200)) { mockYouTube.getWatchNextCallCount >= 1 }
        #expect(mockYouTube.getWatchNextCallCount == 0)
    }

    @Test("A stale fetch does not block the next video's fetch")
    func staleFetchDoesNotBlockNextVideo() async {
        let firstRequestGate = AsyncGate()
        let (provider, mockYouTube) = self.makeProvider(chapters: self.makeMixChapters())
        mockYouTube.beforeWatchNextReturn = { videoId in
            if videoId == "mix1" {
                await firstRequestGate.wait()
            }
        }

        provider.update(track: TestFixtures.makeSong(id: "mix1", title: "First Mix", duration: 3600), duration: 3600)
        await self.waitUntil { mockYouTube.getWatchNextCallCount == 1 }
        #expect(mockYouTube.requestedWatchNextVideoIds == ["mix1"])

        provider.update(track: TestFixtures.makeSong(id: "mix2", title: "Second Mix", duration: 3600), duration: 3600)
        await self.waitUntil { mockYouTube.getWatchNextCallCount == 2 }

        #expect(mockYouTube.requestedWatchNextVideoIds == ["mix1", "mix2"])
        await firstRequestGate.open()
    }

    @Test("A cancelled ABA parse cannot clear the replacement parse")
    func cancelledABAParseDoesNotClearReplacement() async {
        let mix1Gate = AsyncGate()
        let (provider, mockYouTube) = self.makeProvider(chapters: self.makeMixChapters())
        mockYouTube.beforeWatchNextReturn = { videoId in
            if videoId == "mix1" {
                await mix1Gate.wait()
            }
        }

        provider.update(track: TestFixtures.makeSong(id: "mix1", duration: 3600), duration: 3600)
        await self.waitUntil { mockYouTube.getWatchNextCallCount == 1 }
        provider.update(track: TestFixtures.makeSong(id: "mix2", duration: 3600), duration: 3600)
        await self.waitUntil { mockYouTube.getWatchNextCallCount == 2 }
        provider.update(track: TestFixtures.makeSong(id: "mix1", duration: 3600), duration: 3600)
        await self.waitUntil { mockYouTube.getWatchNextCallCount == 3 }

        await mix1Gate.open()
        await self.waitUntil { provider.tracklist != nil }
        #expect(provider.tracklist?.videoId == "mix1")
        #expect(mockYouTube.getWatchNextCallCount == 3)
    }

    @Test("Invalid placeholder video IDs never start a parse")
    func invalidPlaceholderVideoIdsDoNotParse() {
        let (provider, mockYouTube) = self.makeProvider(chapters: self.makeMixChapters())

        for videoId in ["", " \n ", "unknown"] {
            provider.update(track: TestFixtures.makeSong(id: videoId, duration: 3600), duration: 3600)
        }

        #expect(mockYouTube.getWatchNextCallCount == 0)
        #expect(provider.tracklist == nil)
    }

    @Test("The ten-minute boundary remains below the mix gate")
    func exactMinimumDurationDoesNotParse() {
        let (provider, mockYouTube) = self.makeProvider(chapters: self.makeMixChapters())

        provider.update(track: TestFixtures.makeSong(id: "mix1", duration: 600), duration: 600)

        #expect(mockYouTube.getWatchNextCallCount == 0)
    }

    @Test("A parsed mix is exposed as a tracklist with resolvable entries")
    func exposesParsedTracklist() async throws {
        let (provider, _) = self.makeProvider(chapters: self.makeMixChapters(count: 3))
        let track = TestFixtures.makeSong(id: "mix1", title: "Long Mix", duration: 1800)

        provider.update(track: track, duration: 1800)
        await self.waitUntil { provider.tracklist != nil }

        let tracklist = try #require(provider.tracklist)
        #expect(tracklist.isMix)
        #expect(tracklist.entries.count == 3)
        #expect(provider.tracklist?.entry(at: 0)?.title == "Track 0")
        #expect(provider.tracklist?.entry(at: 650)?.title == "Track 1")
    }

    @Test("Switching to a non-mix track clears the previous tracklist")
    func videoChangeResetsTracklist() async {
        let (provider, _) = self.makeProvider(chapters: self.makeMixChapters())
        let mix = TestFixtures.makeSong(id: "mix1", title: "Long Mix", duration: 1800)
        provider.update(track: mix, duration: 1800)
        await self.waitUntil { provider.tracklist != nil }
        #expect(provider.tracklist != nil)

        let short = TestFixtures.makeSong(id: "short1", title: "Regular Song", duration: 200)
        provider.update(track: short, duration: 200)
        #expect(provider.tracklist == nil)
    }

    @Test("Playback observations correlated with the current track drive the provider")
    func correlatedObservationsDriveProvider() async {
        let (provider, mockYouTube) = self.makeProvider(chapters: self.makeMixChapters())
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        harness.player.setNowPlayingTracklistProvider(provider)
        await harness.player.play(song: TestFixtures.makeSong(id: "short1", duration: 3600))

        for videoId in ["", " \n ", "other"] {
            harness.confirm(videoId, duration: 3600)
        }
        harness.confirm(duration: 240)
        await self.waitUntil(timeout: .milliseconds(150)) { mockYouTube.getWatchNextCallCount > 0 }
        #expect(mockYouTube.getWatchNextCallCount == 0)
        #expect(harness.player.playbackStateVideoId == "short1")

        for progress in [0.0, 1800, 0, 1800] {
            harness.confirm(progress: progress, duration: 3600)
        }
        await self.waitUntil { provider.tracklist?.isMix == true }
        #expect(mockYouTube.requestedWatchNextVideoIds == ["short1"])
    }

    @Test("A new track resets the tracklist and does not inherit the previous duration")
    func newTrackDoesNotInheritDuration() async {
        let (provider, mockYouTube) = self.makeProvider(chapters: self.makeMixChapters())
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        harness.player.setNowPlayingTracklistProvider(provider)
        await harness.player.play(song: TestFixtures.makeSong(id: "mix1", duration: nil))
        harness.confirm(duration: 3600)
        await self.waitUntil { provider.tracklist != nil }

        await harness.player.play(song: TestFixtures.makeSong(id: "short1", duration: nil))
        #expect(provider.tracklist == nil)
        harness.confirm(duration: 240)
        await self.waitUntil(timeout: .milliseconds(150)) { mockYouTube.getWatchNextCallCount > 1 }
        #expect(mockYouTube.getWatchNextCallCount == 1)

        await harness.player.play(song: TestFixtures.makeSong(id: "mix2", duration: nil))
        harness.confirm(duration: 3600)
        await self.waitUntil { mockYouTube.getWatchNextCallCount == 2 }
        #expect(mockYouTube.requestedWatchNextVideoIds == ["mix1", "mix2"])
    }

    @Test("Restored duration is trusted for its restored video")
    func restoredDurationDrivesProvider() async {
        let (provider, mockYouTube) = self.makeProvider(chapters: self.makeMixChapters())
        let source = PlayerHarness()
        defer { source.tearDown() }
        let song = TestFixtures.makeSong(id: "mix1", duration: nil)
        source.player.playbackQueue = PlaybackQueue(songs: [song])
        source.player.currentTrack = song
        source.player.duration = 3600
        source.player.session.save()

        let restored = PlayerService()
        restored.queuePersistenceDefaults = source.defaults
        restored.webPlayer = FakeMusicWebPlayer()
        restored.setNowPlayingTracklistProvider(provider)
        restored.session.restore()
        await self.waitUntil { mockYouTube.getWatchNextCallCount == 1 }

        #expect(mockYouTube.requestedWatchNextVideoIds == ["mix1"])
    }
}
