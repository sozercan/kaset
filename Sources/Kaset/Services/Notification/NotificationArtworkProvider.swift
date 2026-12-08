import AppKit
import Foundation

struct NotificationArtworkProvider {
    private static let targetSize = CGSize(width: 226, height: 226)

    let imageCache: ImageCache
    let directory: URL
    let timeout: Duration

    init(
        imageCache: ImageCache = .shared,
        directory: URL = FileManager.default.temporaryDirectory,
        timeout: Duration = .seconds(2)
    ) {
        self.imageCache = imageCache
        self.directory = directory
        self.timeout = timeout
    }

    func artworkFile(for track: Song) async -> URL? {
        guard let image = await self.loadImage(for: track),
              let data = Self.squarePNGData(from: image)
        else { return nil }

        let fileURL = self.directory
            .appendingPathComponent("notification-artwork-\(UUID().uuidString)")
            .appendingPathExtension("png")
        do {
            try data.write(to: fileURL, options: .atomic)
            return fileURL
        } catch {
            return nil
        }
    }

    private func loadImage(for track: Song) async -> NSImage? {
        let urls = [track.thumbnailURL?.highQualityThumbnailURL, track.fallbackThumbnailURL].compactMap(\.self)
        let (results, continuation) = AsyncStream.makeStream(of: NSImage?.self)

        let loadTask = Task { [imageCache] in
            for url in urls {
                guard !Task.isCancelled else { break }
                if let image = await imageCache.image(for: url, targetSize: Self.targetSize) {
                    continuation.yield(image)
                    break
                }
            }
            continuation.finish()
        }
        let timeoutTask = Task { [timeout] in
            try? await Task.sleep(for: timeout)
            continuation.finish()
        }
        defer {
            loadTask.cancel()
            timeoutTask.cancel()
        }

        for await image in results {
            return image
        }
        return nil
    }

    private static func squarePNGData(from image: NSImage) -> Data? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = min(cgImage.width, cgImage.height)
        let cropRect = CGRect(
            x: (cgImage.width - side) / 2,
            y: (cgImage.height - side) / 2,
            width: side,
            height: side
        )
        guard let cropped = cgImage.cropping(to: cropRect) else { return nil }
        return NSBitmapImageRep(cgImage: cropped).representation(using: .png, properties: [:])
    }
}
