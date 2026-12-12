import AppKit
import Foundation
import Testing
@testable import Kaset

@Suite("ColorExtractor", .serialized)
final class ColorExtractorTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "ColorExtractorTests-\(UUID().uuidString)")

    deinit {
        try? FileManager.default.removeItem(at: self.directory)
    }

    @Test("Cached palettes match direct extraction, share one download, and retry after a failure")
    func cachedPalette() async throws {
        let data = try Self.pngData(color: NSColor(calibratedRed: 0.78, green: 0.20, blue: 0.12, alpha: 1))
        let direct = try ColorExtractor.extractPalette(from: #require(NSImage(data: data)))
        let url = try #require(URL(string: "https://example.com/art.png"))
        let requests = LockedCounter()
        let session = MockURLProtocol.makeMockSession { request in
            let count = requests.increment()
            Thread.sleep(forTimeInterval: count == 2 ? 0.05 : 0)
            let response = HTTPURLResponse(url: request.url ?? url, statusCode: count == 1 ? 500 : 200, httpVersion: nil, headerFields: nil)
            return try (#require(response), data)
        }
        let cache = ImageCache(directory: self.directory, session: session)

        #expect(await ColorExtractor.cachedPalette(for: url, imageCache: cache) == .default)
        async let first = ColorExtractor.cachedPalette(for: url, imageCache: cache)
        async let second = ColorExtractor.cachedPalette(for: url, imageCache: cache)
        #expect(await [first, second] == [direct, direct])
        #expect(await ColorExtractor.cachedPalette(for: url, imageCache: cache) == direct)
        #expect(requests.count == 2)
    }

    @Test("Near-black and near-white artwork uses the default palette while colored artwork does not", arguments: [
        (NSColor.black, true), (NSColor.white, true), (NSColor(calibratedRed: 0.2, green: 0.4, blue: 0.8, alpha: 1), false),
    ])
    func neutralArtworkUsesDefault(color: NSColor, isDefault: Bool) throws {
        let image = try #require(NSImage(data: Self.pngData(color: color)))
        #expect((ColorExtractor.extractPalette(from: image) == .default) == isDefault)
    }

    private static func pngData(color: NSColor) throws -> Data {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 64, bitsPerPixel: 32
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: 16, height: 16).fill()
        NSGraphicsContext.restoreGraphicsState()
        return try #require(rep.representation(using: .png, properties: [:]))
    }
}
