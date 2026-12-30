import AppKit
import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
final class ImageCacheTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "ImageCacheTests-\(UUID().uuidString)")
    private static let url = URL(string: "https://example.com/artwork.png") ?? URL(filePath: "/")

    deinit {
        try? FileManager.default.removeItem(at: self.directory)
    }

    @Test("Same URL at different target sizes shares one cold download")
    func sizesShareOneDownload() async throws {
        let requests = LockedCounter()
        let cache = try self.cache { requests.increment() == 1 ? (200, 0.1) : (200, 0) }
        async let small = cache.image(for: Self.url, targetSize: CGSize(width: 40, height: 40))
        async let large = cache.image(for: Self.url, targetSize: CGSize(width: 320, height: 180))
        let images = await [small, large]
        #expect(images.allSatisfy { $0 != nil })
        #expect(requests.count == 1)
        #expect(cache.cachedImage(for: Self.url, targetSize: CGSize(width: 40, height: 40)) != nil)
    }

    @Test("Failed download is not cached and retries")
    func failedDownloadRetries() async throws {
        let requests = LockedCounter()
        let cache = try self.cache { (requests.increment() == 1 ? 500 : 200, 0) }
        #expect(await cache.image(for: Self.url, targetSize: CGSize(width: 40, height: 40)) == nil)
        #expect(await cache.image(for: Self.url, targetSize: CGSize(width: 40, height: 40)) != nil)
        #expect(requests.count == 2)
    }

    @Test("Disk data decodes every size without network and clears")
    func diskHitAndClear() async throws {
        let requests = LockedCounter()
        let cache = try self.cache { requests.increment()
            return (200, 0)
        }
        let existingFile = self.directory.appending(path: "ea25768cca83b6b839010afae849c6ad417219afe06ceb6cdc9bccf51ce79ec6")
        try Self.pngData().write(to: existingFile)
        #expect(await cache.image(for: Self.url, targetSize: CGSize(width: 40, height: 40)) != nil)
        #expect(await cache.image(for: Self.url) != nil)
        #expect(requests.isEmpty)
        #expect(await cache.diskCacheSize() > 0)
        await cache.clearAllCaches()
        #expect(await cache.diskCacheSize() == 0)
        #expect(cache.cachedImage(for: Self.url) == nil)
    }

    @Test("Trim removes the oldest files until under the limit")
    func trimRemovesOldestFiles() throws {
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        let files = (0 ..< 4).map { self.directory.appending(path: "\($0)") }
        for (index, file) in files.enumerated() {
            try Data(count: 100).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: TimeInterval(index))], ofItemAtPath: file.path)
        }
        ImageCache.trim(self.directory, to: 400)
        #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        ImageCache.trim(self.directory, to: 250)
        #expect(files.map { FileManager.default.fileExists(atPath: $0.path) } == [false, false, true, true])
    }

    @Test("Downloads trim the disk cache during a session")
    func downloadsTrimDuringSession() async throws {
        let cache = try self.cache(maxDiskSize: 1) { (200, 0) }
        #expect(await cache.image(for: Self.url) != nil)
        for _ in 0 ..< 200 where await cache.diskCacheSize() > 1 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await cache.diskCacheSize() <= 1)
    }

    private func cache(
        maxDiskSize: Int64 = 200 * 1024 * 1024,
        _ respond: @escaping @Sendable () -> (status: Int, delay: TimeInterval)
    ) throws -> ImageCache {
        let data = try Self.pngData()
        let session = MockURLProtocol.makeMockSession { request in
            let (status, delay) = respond()
            Thread.sleep(forTimeInterval: delay)
            let response = HTTPURLResponse(url: request.url ?? Self.url, statusCode: status, httpVersion: nil, headerFields: nil)
            return try (#require(response), data)
        }
        return ImageCache(directory: self.directory, maxDiskSize: maxDiskSize, session: session)
    }

    private static func pngData() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        bitmap.setColor(.systemBlue, atX: 0, y: 0)
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }
}
