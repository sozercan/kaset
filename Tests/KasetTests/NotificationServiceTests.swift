import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct NotificationServiceTests {
    private let player = PlayerService()

    private func settle() async {
        try? await Task.sleep(for: .milliseconds(30))
    }

    private func notified(_ service: NotificationService, _ id: String) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        while service.lastNotifiedTrackId != id, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        return service.lastNotifiedTrackId == id
    }

    private func set(_ id: String?, title: String = "Song", state: PlayerService.PlaybackState) async {
        self.player.currentTrack = id.map { TestFixtures.makeSong(id: $0, title: title) }
        self.player.state = state
        self.player.progress += 1
        await self.settle()
    }

    @Test("Notifies an already playing track on start")
    func initialTrack() async {
        await self.set("initial", state: .playing)
        let service = NotificationService(playerService: self.player)
        #expect(service.lastNotifiedTrackId == "initial")
    }

    @Test("Notifies each new track once while playing")
    func trackChanges() async {
        let service = NotificationService(playerService: self.player)
        await self.set(nil, state: .playing)
        #expect(service.lastNotifiedTrackId == nil)
        await self.set("one", state: .playing)
        #expect(await self.notified(service, "one"))
        await self.set("two", state: .playing)
        #expect(await self.notified(service, "two"))
    }

    @Test("Waits for a paused track to start playing")
    func pausedTrack() async {
        let service = NotificationService(playerService: self.player)
        await self.set("restored", state: .paused)
        #expect(service.lastNotifiedTrackId == nil)
        self.player.state = .playing
        #expect(await self.notified(service, "restored"))
    }

    @Test("Waits for a loading placeholder to resolve", arguments: [PlayerService.PlaybackState.loading, .playing])
    func loadingTrack(state: PlayerService.PlaybackState) async {
        let service = NotificationService(playerService: self.player)
        await self.set("song", title: "Loading...", state: state)
        #expect(service.lastNotifiedTrackId == nil)
        await self.set("song", title: "Real Song", state: .playing)
        #expect(await self.notified(service, "song"))
    }
}
