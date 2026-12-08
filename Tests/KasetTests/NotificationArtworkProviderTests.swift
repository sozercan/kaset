import AppKit
import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
struct NotificationArtworkProviderTests {
    private static let thumbnailURL = URL(string: "https://example.com/cover.png")

    @Test("Writes cover artwork as a square PNG")
    func writesSquareArtwork() async throws {
        let artwork = try await Self.artworkData { _ in (200, 0) }
        let data = try #require(artwork)
        let bitmap = try #require(NSBitmapImageRep(data: data))
        #expect(bitmap.pixelsWide == 90)
        #expect(bitmap.pixelsHigh == 90)
    }

    @Test("Falls back to the video thumbnail when the cover fails")
    func fallsBackToVideoThumbnail() async throws {
        let data = try await Self.artworkData { url in
            (url == Self.thumbnailURL ? 404 : 200, 0)
        }
        #expect(data != nil)
    }

    @Test("Returns nil when no artwork can be loaded")
    func returnsNilOnFailure() async throws {
        let data = try await Self.artworkData { _ in (404, 0) }
        #expect(data == nil)
    }

    @Test("Stops waiting for slow artwork")
    func stopsWaitingForSlowArtwork() async throws {
        let data = try await Self.artworkData(timeout: .milliseconds(50)) { _ in (200, 1) }
        #expect(data == nil)
    }

    private static func artworkData(
        timeout: Duration = .seconds(10),
        respond: @escaping @Sendable (URL?) -> (statusCode: Int, delay: TimeInterval)
    ) async throws -> Data? {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotificationArtworkProviderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let imageData = try Self.makePNGData()
        let session = MockURLProtocol.makeMockSession()
        MockURLProtocol.setRequestHandler(for: session) { request in
            let (statusCode, delay) = respond(request.url)
            Thread.sleep(forTimeInterval: delay)
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: nil
            ))
            return (response, imageData)
        }
        defer { MockURLProtocol.reset(session: session) }

        let provider = NotificationArtworkProvider(
            imageCache: ImageCache(
                diskCacheURL: directory.appendingPathComponent("cache", isDirectory: true),
                startsEvictionTask: false,
                monitorsMemoryPressure: false,
                session: session
            ),
            directory: directory,
            timeout: timeout
        )
        let track = Song(
            id: "song",
            title: "Song",
            artists: [],
            thumbnailURL: Self.thumbnailURL,
            videoId: "song"
        )
        guard let file = await provider.artworkFile(for: track) else { return nil }
        return try Data(contentsOf: file)
    }

    private static func makePNGData() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 160,
            pixelsHigh: 90,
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
