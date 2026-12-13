import AppKit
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

    @Test("Posts once when returning to a track whose artwork is still loading")
    func postsOnceAfterReturningToTrack() async throws {
        let gate = AsyncGate()
        var delivered: [String] = []
        var finishedLoads = 0
        let settings = try IsolatedSettings()
        defer { settings.tearDown() }
        let service = NotificationService(
            playerService: self.player,
            settingsManager: settings.make(),
            loadArtwork: { _ in
                await gate.wait()
                finishedLoads += 1
                return nil
            },
            deliverRequest: { delivered.append($0.content.title) }
        )

        for id in ["A", "B", "A"] {
            await self.set(id, title: id, state: .playing)
            #expect(await self.notified(service, id))
        }
        #expect(delivered.isEmpty)

        await gate.open()
        await self.waitUntil { finishedLoads == 3 }
        await self.settle()

        #expect(delivered == ["A"])
        #expect(service.lastNotifiedTrackId == "A")
    }

    @Test("Notifies again after a discarded attempt", arguments: [
        PlayerService.PlaybackState.playing, .loading, .paused,
    ])
    func notifiesAfterDiscardedAttempt(interveningState: PlayerService.PlaybackState) async throws {
        let gate = AsyncGate()
        var delivered: [String] = []
        let settings = try IsolatedSettings()
        defer { settings.tearDown() }
        let service = NotificationService(
            playerService: self.player,
            settingsManager: settings.make(),
            loadArtwork: { _ in
                await gate.wait()
                return nil
            },
            deliverRequest: { delivered.append($0.content.title) }
        )

        await self.set("A", title: "A", state: .playing)
        #expect(await self.notified(service, "A"))

        await self.set("B", title: "Loading...", state: interveningState)
        await gate.open()
        await self.waitUntil { service.lastNotifiedTrackId == nil }
        #expect(service.lastNotifiedTrackId == nil)
        #expect(delivered.isEmpty)

        await self.set("A", title: "A", state: .playing)
        await self.waitUntil { !delivered.isEmpty }

        #expect(delivered == ["A"])
    }

    @Test("Waits for playback to resume when paused while artwork loads")
    func pausedWhileArtworkLoads() async throws {
        let gate = AsyncGate()
        var delivered: [String] = []
        let settings = try IsolatedSettings()
        defer { settings.tearDown() }
        let service = NotificationService(
            playerService: self.player,
            settingsManager: settings.make(),
            loadArtwork: { _ in
                await gate.wait()
                return nil
            },
            deliverRequest: { delivered.append($0.content.title) }
        )

        await self.set("A", title: "A", state: .playing)
        #expect(await self.notified(service, "A"))

        self.player.state = .paused
        await self.settle()
        await gate.open()
        await self.waitUntil { service.lastNotifiedTrackId == nil }
        #expect(delivered.isEmpty)

        self.player.state = .playing
        await self.waitUntil { !delivered.isEmpty }

        #expect(delivered == ["A"])
    }

    @Test("Retries without artwork when the attachment is rejected")
    func retriesWithoutArtwork() async throws {
        let artwork = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotificationServiceTests-\(UUID().uuidString)")
            .appendingPathExtension("png")
        try Self.makePNGData().write(to: artwork)
        defer { try? FileManager.default.removeItem(at: artwork) }

        var attachmentCounts: [Int] = []
        let settings = try IsolatedSettings()
        defer { settings.tearDown() }
        let service = NotificationService(
            playerService: self.player,
            settingsManager: settings.make(),
            loadArtwork: { _ in artwork },
            deliverRequest: { request in
                attachmentCounts.append(request.content.attachments.count)
                if !request.content.attachments.isEmpty {
                    throw CocoaError(.fileWriteUnknown)
                }
            }
        )

        await self.set("A", title: "A", state: .playing)
        await self.waitUntil { attachmentCounts.count == 2 }

        #expect(service.lastNotifiedTrackId == "A")
        #expect(attachmentCounts == [1, 0])
    }

    private func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private static func makePNGData() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 4,
            pixelsHigh: 4,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }
}
