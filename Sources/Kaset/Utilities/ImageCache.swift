import AppKit
import CryptoKit
import ImageIO
import Synchronization

actor ImageCache {
    static let shared = ImageCache(directory: URL.cachesDirectory.appending(path: "com.kaset.imagecache", directoryHint: .isDirectory))

    private static let hexBytes = (0 ... 255).map { String(format: "%02x", $0) }

    private let memory: Mutex<NSCache<NSString, NSImage>>
    private let directory: URL
    private let maxDiskSize: Int64
    private let session: URLSession
    private var bytesSinceTrim: Int64 = 0
    private var images: [String: Task<NSImage?, Never>] = [:]
    private var downloads: [URL: Task<Data?, Never>] = [:]

    init(directory: URL, maxDiskSize: Int64 = 200 * 1024 * 1024, session: URLSession = .shared) {
        let memory = NSCache<NSString, NSImage>()
        memory.countLimit = 200
        memory.totalCostLimit = 50 * 1024 * 1024
        self.memory = Mutex(memory)
        self.directory = directory
        self.maxDiskSize = maxDiskSize
        self.session = session
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        Task.detached(priority: .utility) { Self.trim(directory, to: maxDiskSize) }
    }

    nonisolated func cachedImage(for url: URL, targetSize: CGSize? = nil) -> NSImage? {
        self.memory.withLock { $0.object(forKey: Self.key(url, targetSize) as NSString) }
    }

    func image(for url: URL, targetSize: CGSize? = nil) async -> NSImage? {
        if let cached = self.cachedImage(for: url, targetSize: targetSize) {
            return cached
        }
        let key = Self.key(url, targetSize)
        if let existing = self.images[key] {
            return await existing.value
        }
        let task = Task { await self.load(url, targetSize: targetSize) }
        self.images[key] = task
        let image = await task.value
        self.images[key] = nil
        if let image {
            self.memory.withLock { $0.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height * 4)) }
        }
        return image
    }

    func prefetch(urls: [URL], targetSize: CGSize? = nil, maxConcurrent: Int = 4) async {
        var seen = Set<URL>()
        let pending = urls.filter { seen.insert($0).inserted && self.cachedImage(for: $0, targetSize: targetSize) == nil }
        await withTaskGroup(of: Void.self) { group in
            for (index, url) in pending.enumerated() {
                if index >= max(1, maxConcurrent) {
                    await group.next()
                }
                guard !Task.isCancelled else { break }
                group.addTask(priority: .utility) { _ = await self.image(for: url, targetSize: targetSize) }
            }
        }
    }

    func clearAllCaches() {
        self.memory.withLock { $0.removeAllObjects() }
        try? FileManager.default.removeItem(at: self.directory)
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    func diskCacheSize() -> Int64 {
        Self.files(in: self.directory).reduce(0) { $0 + $1.size }
    }

    nonisolated func fileURL(for url: URL) -> URL {
        let hash = SHA256.hash(data: Data(url.absoluteString.utf8)).map { Self.hexBytes[Int($0)] }.joined()
        return self.directory.appending(path: hash)
    }

    static func trim(_ directory: URL, to limit: Int64) {
        var files = self.files(in: directory)
        var excess = files.reduce(0) { $0 + $1.size } - limit
        guard excess > 0 else { return }
        files.sort { $0.date < $1.date }
        for file in files {
            guard (try? FileManager.default.removeItem(at: file.url)) != nil else { continue }
            excess -= file.size
            if excess <= 0 { break }
        }
    }

    private func load(_ url: URL, targetSize: CGSize?) async -> NSImage? {
        let file = self.fileURL(for: url)
        if let data = try? await Self.read(file), let image = await Self.decode(data, targetSize: targetSize) {
            return image
        }
        guard let data = await self.download(url, to: file) else { return nil }
        return await Self.decode(data, targetSize: targetSize)
    }

    private func download(_ url: URL, to file: URL) async -> Data? {
        if let existing = self.downloads[url] {
            return await existing.value
        }
        let task = Task.detached(priority: .userInitiated) { [session] () -> Data? in
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse).map({ (200 ..< 300).contains($0.statusCode) }) ?? true
            else { return nil }
            try? data.write(to: file, options: .atomic)
            return data
        }
        self.downloads[url] = task
        let data = await task.value
        self.downloads[url] = nil
        if let data {
            self.recordWrite(Int64(data.count))
        }
        return data
    }

    private func recordWrite(_ size: Int64) {
        self.bytesSinceTrim += size
        guard self.bytesSinceTrim >= self.maxDiskSize / 20 else { return }
        self.bytesSinceTrim = 0
        let directory = self.directory
        let limit = self.maxDiskSize
        Task.detached(priority: .utility) { Self.trim(directory, to: limit) }
    }

    private static func key(_ url: URL, _ targetSize: CGSize?) -> String {
        guard let targetSize else { return url.absoluteString }
        return "\(url.absoluteString)@\(Int(targetSize.width))x\(Int(targetSize.height))"
    }

    private static func read(_ file: URL) async throws -> Data {
        try Data(contentsOf: file)
    }

    private static func decode(_ data: Data, targetSize: CGSize?) async -> NSImage? {
        guard let targetSize,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: NSNumber(value: false)] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: NSNumber(value: true),
                  kCGImageSourceShouldCacheImmediately: NSNumber(value: true),
                  kCGImageSourceCreateThumbnailWithTransform: NSNumber(value: true),
                  kCGImageSourceThumbnailMaxPixelSize: NSNumber(value: Double(max(targetSize.width, targetSize.height) * 2)),
              ] as CFDictionary)
        else { return NSImage(data: data) }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    private struct CachedFile {
        let url: URL
        let date: Date
        let size: Int64
    }

    private static func files(in directory: URL) -> [CachedFile] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), let date = values.contentModificationDate, let size = values.fileSize else { return nil }
            return CachedFile(url: url, date: date, size: Int64(size))
        }
    }
}
