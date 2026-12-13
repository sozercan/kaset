import AppKit
import Foundation
import Testing
@testable import Kaset

private struct NotificationTestCache {
    let cache: ImageCache
    let session: URLSession
    let directory: URL
}

private func notificationResponse(for request: URLRequest, data: Data) throws -> (HTTPURLResponse, Data) {
    let url = try #require(request.url)
    let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
    return (response, data)
}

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

    @Test("Uses the song thumbnail in notification content")
    func thumbnailAttachment() async throws {
        let primaryURL = try #require(URL(string: "https://example.com/song-artwork.jpg"))
        let requested = LockedCounter()
        let primaryRequested = LockedCounter()
        let png = try Self.pngData()
        let fixture = try self.makeCache { request in
            requested.increment()
            if request.url == primaryURL {
                primaryRequested.increment()
            }
            return try notificationResponse(for: request, data: png)
        }
        defer {
            MockURLProtocol.reset(session: fixture.session)
            try? FileManager.default.removeItem(at: fixture.directory)
        }
        let player = PlayerService()
        let attachmentDirectory = fixture.directory.appending(path: "attachments")
        let service = NotificationService(playerService: player, imageCache: fixture.cache, attachmentDirectory: attachmentDirectory)
        var song = TestFixtures.makeSong(id: "artwork-track", title: "Artwork Song", artistName: "Artwork Artist")
        song.thumbnailURL = primaryURL
        player.currentTrack = song

        let content = await service.makeContent(for: song)
        let attachment = try #require(content.attachments.first)

        #expect(content.title == "Artwork Song")
        #expect(content.body == "Artwork Artist")
        #expect(content.attachments.count == 1)
        #expect(attachment.url.pathExtension == "png")
        #expect(FileManager.default.fileExists(atPath: attachment.url.path))
        #expect(NSImage(contentsOf: attachment.url) != nil)
        #expect(requested.count == 1)
        #expect(primaryRequested.count == 1)
    }

    @Test("Falls back to the video thumbnail when the song artwork is invalid")
    func fallbackThumbnail() async throws {
        let primaryURL = try #require(URL(string: "https://example.com/invalid-artwork.jpg"))
        let requested = LockedCounter()
        let png = try Self.pngData()
        let fixture = try self.makeCache { request in
            requested.increment()
            let data = request.url == primaryURL ? Data("invalid image".utf8) : png
            return try notificationResponse(for: request, data: data)
        }
        defer {
            MockURLProtocol.reset(session: fixture.session)
            try? FileManager.default.removeItem(at: fixture.directory)
        }
        let player = PlayerService()
        let service = NotificationService(
            playerService: player,
            imageCache: fixture.cache,
            attachmentDirectory: fixture.directory.appending(path: "attachments")
        )
        var song = TestFixtures.makeSong(id: "fallback-track")
        song.thumbnailURL = primaryURL
        player.currentTrack = song

        let content = await service.makeContent(for: song)

        #expect(content.attachments.count == 1)
        #expect(requested.count == 2)
    }

    @Test("Leaves notification text only when all artwork URLs are invalid")
    func unavailableArtwork() async throws {
        let requested = LockedCounter()
        let fixture = try self.makeCache { request in
            requested.increment()
            return try notificationResponse(for: request, data: Data("invalid image".utf8))
        }
        defer {
            MockURLProtocol.reset(session: fixture.session)
            try? FileManager.default.removeItem(at: fixture.directory)
        }
        let player = PlayerService()
        let service = NotificationService(
            playerService: player,
            imageCache: fixture.cache,
            attachmentDirectory: fixture.directory.appending(path: "attachments")
        )
        var song = TestFixtures.makeSong(id: "missing-artwork")
        song.thumbnailURL = nil
        player.currentTrack = song

        let content = await service.makeContent(for: song)

        #expect(content.title == "Test Song")
        #expect(content.body == "Test Artist")
        #expect(content.attachments.isEmpty)
        #expect(requested.count == 1)
    }

    @Test("Drops artwork when its download finishes after the current track changes")
    func staleArtwork() async throws {
        let requested = LockedCounter()
        let png = try Self.pngData()
        let fixture = try self.makeCache { request in
            requested.increment()
            Thread.sleep(forTimeInterval: 0.1)
            return try notificationResponse(for: request, data: png)
        }
        defer {
            MockURLProtocol.reset(session: fixture.session)
            try? FileManager.default.removeItem(at: fixture.directory)
        }
        let player = PlayerService()
        let service = NotificationService(
            playerService: player,
            imageCache: fixture.cache,
            attachmentDirectory: fixture.directory.appending(path: "attachments")
        )
        let song = TestFixtures.makeSong(id: "stale-track")
        player.currentTrack = song
        let contentTask = Task {
            let content = await service.makeContent(for: song)
            return content.attachments.isEmpty
        }
        while requested.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        player.currentTrack = TestFixtures.makeSong(id: "current-track")

        #expect(await contentTask.value)
    }

    private func makeCache(
        handler: @escaping MockURLProtocol.RequestHandler
    ) throws -> NotificationTestCache {
        let directory = FileManager.default.temporaryDirectory.appending(path: "NotificationServiceTests-\(UUID().uuidString)")
        let session = MockURLProtocol.makeMockSession(handler: handler)
        let cache = ImageCache(directory: directory.appending(path: "image-cache"), session: session)
        return NotificationTestCache(cache: cache, session: session, directory: directory)
    }

    private static func pngData() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 32,
            pixelsHigh: 32,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        bitmap.setColor(.systemBlue, atX: 0, y: 0)
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }
}
