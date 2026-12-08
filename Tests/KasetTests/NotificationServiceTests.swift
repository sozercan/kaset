import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct NotificationServiceTests {
    var playerService: PlayerService
    var notificationService: NotificationService

    init() {
        self.playerService = PlayerService()
        self.notificationService = NotificationService(playerService: self.playerService)
    }

    private func waitForObservationDelivery() async {
        for _ in 0 ..< 5 {
            await Task.yield()
        }
        try? await Task.sleep(for: .milliseconds(50))
    }

    private func waitForObservationDelivery(until condition: @autoclosure @MainActor () -> Bool) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while !condition(), clock.now < deadline {
            for _ in 0 ..< 5 {
                await Task.yield()
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("observation is active after init")
    func observationActiveAfterInit() {
        #expect(self.notificationService.isObserving)
    }

    @Test("stopObserving disables observation")
    func stopObservingDisablesObservation() {
        self.notificationService.stopObserving()
        #expect(!self.notificationService.isObserving)
    }

    @Test("detects track change without polling delay when playback is active")
    func detectsTrackChangeWithoutPollingDelay() async {
        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-1", title: "First Song")
        self.playerService.state = .playing

        await self.waitForObservationDelivery(until: self.notificationService.lastNotifiedTrackId == "song-1")

        #expect(self.notificationService.lastNotifiedTrackId == "song-1")
    }

    @Test("notifies already playing track on initial observation")
    func notifiesAlreadyPlayingTrackOnInitialObservation() async {
        let playerService = PlayerService()
        playerService.currentTrack = TestFixtures.makeSong(id: "initial-song", title: "Initial Song")
        playerService.state = .playing

        let notificationService = NotificationService(playerService: playerService)
        await self.waitForObservationDelivery(until: notificationService.lastNotifiedTrackId == "initial-song")

        #expect(notificationService.lastNotifiedTrackId == "initial-song")
        notificationService.stopObserving()
    }

    @Test("detects multiple track changes while playing")
    func detectsMultipleTrackChanges() async {
        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-1", title: "First Song")
        self.playerService.state = .playing
        await self.waitForObservationDelivery(until: self.notificationService.lastNotifiedTrackId == "song-1")
        #expect(self.notificationService.lastNotifiedTrackId == "song-1")

        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-2", title: "Second Song")
        await self.waitForObservationDelivery(until: self.notificationService.lastNotifiedTrackId == "song-2")
        #expect(self.notificationService.lastNotifiedTrackId == "song-2")
    }

    @Test("does not notify for paused restored track")
    func doesNotNotifyForPausedTrack() async {
        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-1", title: "Restored Song")
        self.playerService.state = .paused

        await self.waitForObservationDelivery()

        #expect(self.notificationService.lastNotifiedTrackId == nil)
    }

    @Test("notifies when paused current track starts playing")
    func notifiesWhenPlaybackStartsForCurrentTrack() async {
        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-1", title: "Restored Song")
        self.playerService.state = .paused

        await self.waitForObservationDelivery()
        #expect(self.notificationService.lastNotifiedTrackId == nil)

        self.playerService.state = .playing

        await self.waitForObservationDelivery(until: self.notificationService.lastNotifiedTrackId == "song-1")
        #expect(self.notificationService.lastNotifiedTrackId == "song-1")
    }

    @Test("does not notify for same track twice")
    func doesNotNotifyForSameTrackTwice() async {
        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-1", title: "First Song")
        self.playerService.state = .playing
        await self.waitForObservationDelivery(until: self.notificationService.lastNotifiedTrackId == "song-1")
        #expect(self.notificationService.lastNotifiedTrackId == "song-1")

        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-2", title: "Second Song")
        await self.waitForObservationDelivery(until: self.notificationService.lastNotifiedTrackId == "song-2")

        #expect(self.notificationService.lastNotifiedTrackId == "song-2")
    }

    @Test("skips tracks with Loading... title")
    func skipsLoadingTracks() async {
        self.playerService.currentTrack = TestFixtures.makeSong(id: "loading-track", title: "Loading...")
        self.playerService.state = .playing
        await self.waitForObservationDelivery()

        #expect(self.notificationService.lastNotifiedTrackId == nil)
    }

    @Test("notifies when loading track resolves and playback starts")
    func notifiesAfterLoadingResolves() async {
        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-1", title: "Loading...")
        self.playerService.state = .loading
        await self.waitForObservationDelivery()
        #expect(self.notificationService.lastNotifiedTrackId == nil)

        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-1", title: "Real Song")
        self.playerService.state = .playing

        await self.waitForObservationDelivery(until: self.notificationService.lastNotifiedTrackId == "song-1")
        #expect(self.notificationService.lastNotifiedTrackId == "song-1")
    }

    @Test("notifies when loading track resolves while already playing")
    func notifiesWhenLoadingTrackResolvesWhilePlaying() async {
        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-1", title: "Loading...")
        self.playerService.state = .playing
        await self.waitForObservationDelivery()
        #expect(self.notificationService.lastNotifiedTrackId == nil)

        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-1", title: "Real Song")

        await self.waitForObservationDelivery(until: self.notificationService.lastNotifiedTrackId == "song-1")
        #expect(self.notificationService.lastNotifiedTrackId == "song-1")
    }

    @Test("no notification when track is nil")
    func noNotificationWhenTrackIsNil() async {
        self.playerService.currentTrack = nil
        await self.waitForObservationDelivery()

        #expect(self.notificationService.lastNotifiedTrackId == nil)
    }

    @Test("stopObserving prevents future notifications")
    func stopObservingPreventsFutureNotifications() async {
        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-1", title: "First Song")
        self.playerService.state = .playing
        await self.waitForObservationDelivery(until: self.notificationService.lastNotifiedTrackId == "song-1")
        #expect(self.notificationService.lastNotifiedTrackId == "song-1")

        self.notificationService.stopObserving()
        self.playerService.currentTrack = TestFixtures.makeSong(id: "song-2", title: "Second Song")
        await self.waitForObservationDelivery()

        #expect(self.notificationService.lastNotifiedTrackId == "song-1")
    }

    @Test("service remains active between event-driven notifications")
    func serviceRemainsActiveBetweenEvents() async {
        #expect(self.notificationService.isObserving)

        self.playerService.currentTrack = TestFixtures.makeSong(id: "late-song", title: "Late Song")
        self.playerService.state = .playing
        await self.waitForObservationDelivery(until: self.notificationService.lastNotifiedTrackId == "late-song")
        #expect(self.notificationService.lastNotifiedTrackId == "late-song")
    }

    @Test("posts once when returning to a track whose artwork is still loading")
    func postsOnceAfterReturningToTrack() async {
        let gate = AsyncGate()
        let playerService = PlayerService()
        var delivered: [String] = []
        var finishedLoads = 0
        let service = NotificationService(
            playerService: playerService,
            loadArtwork: { _ in
                await gate.wait()
                finishedLoads += 1
                return nil
            },
            deliverRequest: { delivered.append($0.content.title) }
        )
        defer { service.stopObserving() }

        playerService.state = .playing
        for id in ["A", "B", "A"] {
            playerService.currentTrack = TestFixtures.makeSong(id: id, title: id)
            await self.waitForObservationDelivery(until: service.lastNotifiedTrackId == id)
        }
        #expect(delivered.isEmpty)

        await gate.open()
        await self.waitForObservationDelivery(until: finishedLoads == 3)
        await self.waitForObservationDelivery()

        #expect(finishedLoads == 3)
        #expect(delivered == ["A"])
        #expect(service.lastNotifiedTrackId == "A")
    }

    @Test("notifies again after a discarded attempt", arguments: [
        PlayerService.PlaybackState.playing, .loading, .paused,
    ])
    func notifiesAfterDiscardedAttempt(interveningState: PlayerService.PlaybackState) async {
        let gate = AsyncGate()
        let playerService = PlayerService()
        var delivered: [String] = []
        let service = NotificationService(
            playerService: playerService,
            loadArtwork: { _ in
                await gate.wait()
                return nil
            },
            deliverRequest: { delivered.append($0.content.title) }
        )
        defer { service.stopObserving() }

        playerService.state = .playing
        playerService.currentTrack = TestFixtures.makeSong(id: "A", title: "A")
        await self.waitForObservationDelivery(until: service.lastNotifiedTrackId == "A")

        playerService.state = interveningState
        playerService.currentTrack = TestFixtures.makeSong(id: "B", title: "Loading...")
        await self.waitForObservationDelivery()
        await gate.open()
        await self.waitForObservationDelivery(until: service.lastNotifiedTrackId == nil)
        #expect(delivered.isEmpty)

        playerService.currentTrack = TestFixtures.makeSong(id: "A", title: "A")
        playerService.state = .playing
        await self.waitForObservationDelivery(until: !delivered.isEmpty)

        #expect(delivered == ["A"])
    }
}
