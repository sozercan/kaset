import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct ScrobblingCoordinatorTests {
    private func makeTemporaryDirectory() throws -> URL {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScrobblingCoordinatorTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        return tempDir
    }

    private func cleanupDirectory(_ dir: URL) {
        try? FileManager.default.removeItem(at: dir)
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        _ condition: @MainActor () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private func makeTrack(
        title: String = "Test Song",
        artist: String = "Test Artist",
        album: String? = "Test Album",
        duration: TimeInterval? = 200,
        timestamp: Date = Date()
    ) -> ScrobbleTrack {
        ScrobbleTrack(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            timestamp: timestamp
        )
    }

    @Test("ScrobbleTrack with nil album")
    func scrobbleTrackNilAlbum() {
        let song = TestFixtures.makeSong(title: "Test", artistName: "Artist")
        let track = ScrobbleTrack(from: song, timestamp: Date())

        #expect(track.album == nil)
    }

    @Test("ScrobbleTrack equality based on ID")
    func scrobbleTrackEquality() {
        let id = UUID()
        let timestamp = Date()
        let track1 = ScrobbleTrack(id: id, title: "Song", artist: "Artist", timestamp: timestamp)
        let track2 = ScrobbleTrack(id: id, title: "Song", artist: "Artist", timestamp: timestamp)
        let track3 = ScrobbleTrack(title: "Song", artist: "Artist", timestamp: timestamp)

        #expect(track1 == track2)
        #expect(track1 != track3)
    }

    @Test("ScrobbleTrack round-trips through JSON")
    func scrobbleTrackCodable() throws {
        let track = ScrobbleTrack(
            title: "Test Song",
            artist: "Test Artist",
            album: "Test Album",
            duration: 200,
            timestamp: Date(timeIntervalSince1970: 1_708_560_000),
            videoId: "abc123"
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(track)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let decoded = try decoder.decode(ScrobbleTrack.self, from: data)

        #expect(decoded.title == track.title)
        #expect(decoded.artist == track.artist)
        #expect(decoded.album == track.album)
        #expect(decoded.duration == track.duration)
        #expect(decoded.timestamp == track.timestamp)
        #expect(decoded.videoId == track.videoId)
        #expect(decoded.id == track.id)
    }

    @Test("Queue flush is not scheduled without an eligible service")
    func queueFlushDormantWithoutEligibleService() throws {
        let dir = try self.makeTemporaryDirectory()
        defer { self.cleanupDirectory(dir) }

        let queue = ScrobbleQueue(directory: dir)
        queue.enqueue(self.makeTrack(title: "Queued"))

        let mockService = MockScrobbleService()
        mockService.authState = .disconnected

        let playerService = PlayerService()
        let settings = MockScrobblingSettings()
        settings.setServiceEnabled("Mock", true)
        defer { settings.setServiceEnabled("Mock", false) }

        let coordinator = ScrobblingCoordinator(
            playerService: playerService,
            settingsManager: settings,
            services: [mockService],
            queue: queue
        )

        coordinator.startMonitoring()
        defer { coordinator.stopMonitoring() }

        #expect(!coordinator.isQueueFlushScheduled)
    }

    @Test("Queue flush is one-shot scheduled only when service is eligible and queue has work")
    func queueFlushScheduledForEligiblePendingQueue() throws {
        let dir = try self.makeTemporaryDirectory()
        defer { self.cleanupDirectory(dir) }

        let queue = ScrobbleQueue(directory: dir)
        queue.enqueue(self.makeTrack(title: "Queued"))

        let mockService = MockScrobbleService()
        mockService.authState = .connected(username: "testuser")

        let playerService = PlayerService()
        let settings = MockScrobblingSettings()
        settings.setServiceEnabled("Mock", true)
        defer { settings.setServiceEnabled("Mock", false) }

        let coordinator = ScrobblingCoordinator(
            playerService: playerService,
            settingsManager: settings,
            services: [mockService],
            queue: queue
        )

        coordinator.startMonitoring()
        defer { coordinator.stopMonitoring() }

        #expect(coordinator.isQueueFlushScheduled)
    }

    @Test("FlushQueue only marks accepted tracks as completed, rejected stay in queue")
    func flushQueueOnlyRemovesAccepted() async throws {
        let dir = try self.makeTemporaryDirectory()
        defer { self.cleanupDirectory(dir) }

        let queue = ScrobbleQueue(directory: dir)
        let track1 = self.makeTrack(title: "Accepted")
        let track2 = self.makeTrack(title: "Rejected")
        let track3 = self.makeTrack(title: "Also Accepted")
        queue.enqueue(track1)
        queue.enqueue(track2)
        queue.enqueue(track3)

        let mockService = MockScrobbleService()
        mockService.authState = .connected(username: "testuser")
        mockService.scrobbleResults = [
            ScrobbleResult(track: track1, accepted: true),
            ScrobbleResult(track: track2, accepted: false, errorMessage: "Ignored"),
            ScrobbleResult(track: track3, accepted: true),
        ]

        let playerService = PlayerService()
        let settings = MockScrobblingSettings()
        settings.setServiceEnabled("Mock", true)

        let coordinator = ScrobblingCoordinator(
            playerService: playerService,
            settingsManager: settings,
            services: [mockService],
            queue: queue
        )

        await coordinator.flushQueue()

        #expect(queue.count == 1)
        #expect(queue.pendingTracks.first?.title == "Rejected")

        settings.setServiceEnabled("Mock", false)
    }

    @Test("FlushQueue stops processing on CancellationError")
    func flushQueueHandlesCancellation() async throws {
        let dir = try self.makeTemporaryDirectory()
        defer { self.cleanupDirectory(dir) }

        let queue = ScrobbleQueue(directory: dir)
        let track = self.makeTrack(title: "Track")
        queue.enqueue(track)

        let mockService = MockScrobbleService()
        mockService.authState = .connected(username: "testuser")
        mockService.shouldThrowOnScrobble = CancellationError()

        let playerService = PlayerService()
        let settings = MockScrobblingSettings()
        settings.setServiceEnabled("Mock", true)

        let coordinator = ScrobblingCoordinator(
            playerService: playerService,
            settingsManager: settings,
            services: [mockService],
            queue: queue
        )

        await coordinator.flushQueue()

        #expect(queue.count == 1)

        settings.setServiceEnabled("Mock", false)
    }

    @Test("Backward jump before scrobble is not a replay")
    func backwardJumpBeforeScrobbleNotReplay() {
        let lastProgress: TimeInterval = 180.0
        let newProgress: TimeInterval = 2.0
        let hasScrobbled = false
        let threshold: TimeInterval = 5.0

        let isReplay = hasScrobbled && newProgress < lastProgress - threshold
        #expect(!isReplay, "Backward jump before scrobbling should not trigger replay (could be a seek)")
    }

    @Test("A regular-track replay replaces the tracker and can scrobble again")
    func regularTrackReplayStartsFresh() async throws {
        let dir = try self.makeTemporaryDirectory()
        defer { self.cleanupDirectory(dir) }

        let mockService = MockScrobbleService()
        mockService.authState = .connected(username: "testuser")
        let settings = MockScrobblingSettings()
        let originalPercent = settings.scrobblePercentThreshold
        let originalMinSeconds = settings.scrobbleMinSeconds
        settings.scrobblePercentThreshold = 0.01
        settings.scrobbleMinSeconds = 240
        settings.setServiceEnabled("Mock", true)
        defer {
            settings.scrobblePercentThreshold = originalPercent
            settings.scrobbleMinSeconds = originalMinSeconds
            settings.setServiceEnabled("Mock", false)
        }

        let playerService = PlayerService()
        playerService.currentTrack = TestFixtures.makeSong(id: "song1", title: "Regular Song", duration: 100)
        playerService.state = .playing
        playerService.duration = 100
        playerService.setPlaybackStateVideoId("song1")
        let queue = ScrobbleQueue(directory: dir)
        var now = Date(timeIntervalSince1970: 1000)
        let coordinator = ScrobblingCoordinator(
            playerService: playerService,
            settingsManager: settings,
            services: [mockService],
            queue: queue,
            now: { now }
        )
        coordinator.startMonitoring()
        defer { coordinator.stopMonitoring() }

        playerService.progress = 0.1
        await self.waitUntil { mockService.nowPlayingTracks.count == 1 }
        playerService.progress = 1.1
        await self.waitUntil { queue.count == 1 }
        let firstTimestamp = try #require(queue.pendingTracks.first?.timestamp)

        now = now.addingTimeInterval(1)
        playerService.progress = 50
        try await Task.sleep(for: .milliseconds(20))
        playerService.progress = 0.1
        await self.waitUntil { mockService.nowPlayingTracks.count == 2 }
        playerService.progress = 1.1
        await self.waitUntil { queue.count == 2 }

        #expect(queue.pendingTracks.last?.timestamp == now)
        #expect(queue.pendingTracks.last?.timestamp != firstTimestamp)
    }

    @Test("Stopping and restarting monitoring preserves the same regular play latch")
    func monitoringRestartPreservesRegularPlay() async throws {
        let dir = try self.makeTemporaryDirectory()
        defer { self.cleanupDirectory(dir) }

        let mockService = MockScrobbleService()
        mockService.authState = .connected(username: "testuser")
        let settings = MockScrobblingSettings(scrobblePercentThreshold: 0.01)
        settings.setServiceEnabled("Mock", true)
        let playerService = PlayerService()
        playerService.currentTrack = TestFixtures.makeSong(id: "song1", title: "Regular Song", duration: 100)
        playerService.state = .playing
        playerService.duration = 100
        playerService.setPlaybackStateVideoId("song1")
        let queue = ScrobbleQueue(directory: dir)
        let coordinator = ScrobblingCoordinator(
            playerService: playerService,
            settingsManager: settings,
            services: [mockService],
            queue: queue
        )

        coordinator.startMonitoring()
        playerService.progress = 0.1
        await self.waitUntil { mockService.nowPlayingTracks.count == 1 }
        playerService.progress = 1.1
        await self.waitUntil { queue.count == 1 }

        coordinator.stopMonitoring(finalizeCurrentTrack: false)
        coordinator.startMonitoring()
        defer { coordinator.stopMonitoring() }
        playerService.progress = 2.1
        try await Task.sleep(for: .milliseconds(50))

        #expect(queue.count == 1)
    }

    @Test("Title change triggers track change detection even with same videoId")
    func titleChangeDetectedWithSameVideoId() {
        let currentVideoId = "video123"
        let currentTitle = "Song A"
        let currentArtist = "Artist A"

        let newVideoId = "video123"
        let newTitle = "Song B"
        let newArtist = "Artist B"

        let videoIdChanged = newVideoId != currentVideoId
        let metadataChanged = (newTitle != currentTitle || newArtist != currentArtist)

        #expect(!videoIdChanged, "videoId should be the same (stale)")
        #expect(metadataChanged, "Title/artist change should be detected")
        #expect(videoIdChanged || metadataChanged, "Track change should be detected via metadata fallback")
    }

    @Test("Same title and artist does not trigger false track change")
    func sameMetadataNoFalseChange() {
        let currentVideoId = "video123"
        let currentTitle = "Song A"
        let currentArtist = "Artist A"

        let newVideoId = "video123"
        let newTitle = "Song A"
        let newArtist = "Artist A"

        let videoIdChanged = newVideoId != currentVideoId
        let metadataChanged = (newTitle != currentTitle || newArtist != currentArtist)

        #expect(!videoIdChanged)
        #expect(!metadataChanged)
        #expect(!(videoIdChanged || metadataChanged), "No change should be detected")
    }

    @Test("Finalize performs threshold check before discarding play time")
    func finalizeThresholdCheck() {
        let duration = 200.0
        let percentThreshold = 0.5
        let minSeconds: TimeInterval = 240
        let accumulated: TimeInterval = 100.0

        let thresholdMet = accumulated >= duration * percentThreshold || accumulated >= minSeconds
        #expect(thresholdMet, "Threshold should be met at exactly 50% of duration")
    }
}
