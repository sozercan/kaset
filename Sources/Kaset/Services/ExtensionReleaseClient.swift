import CryptoKit
import Foundation

struct ExtensionRelease: Equatable, Sendable {
    let version: String
    let assetURL: URL
    let assetSize: Int
    let sha256: String

    func isNewer(than current: String?) -> Bool {
        current.map { self.version.compare($0, options: .numeric) == .orderedDescending } ?? true
    }
}

protocol ExtensionReleaseProviding: Sendable {
    func latestRelease(for entry: ExtensionCatalogEntry) async throws -> ExtensionRelease
    func download(_ release: ExtensionRelease, to destination: URL) async throws
}

struct GitHubExtensionReleaseClient: ExtensionReleaseProviding {
    static let maximumAssetSize = 64 * 1024 * 1024
    static let maximumExtractedSize = 256 * 1024 * 1024
    static let maximumArchiveEntries = 10000

    var session: URLSession = .shared

    func latestRelease(for entry: ExtensionCatalogEntry) async throws -> ExtensionRelease {
        guard let url = URL(string: "https://api.github.com/repos/\(entry.repository)/releases?per_page=10") else {
            throw ExtensionError.releaseUnavailable
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await self.session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ExtensionError.downloadFailed }
        guard let release = try Self.latestRelease(in: JSON(data: data), matching: entry.asset) else {
            throw ExtensionError.releaseUnavailable
        }
        return release
    }

    func download(_ release: ExtensionRelease, to destination: URL) async throws {
        guard release.assetSize <= Self.maximumAssetSize else { throw ExtensionError.downloadFailed }
        let (downloadedURL, response) = try await self.session.download(for: URLRequest(url: release.assetURL, timeoutInterval: 60))
        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("KasetExtensionDownload-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: downloadedURL)
            try? FileManager.default.removeItem(at: workDirectory)
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ExtensionError.downloadFailed }
        let archive = try Data(contentsOf: downloadedURL, options: .mappedIfSafe)
        guard archive.count <= Self.maximumAssetSize else { throw ExtensionError.downloadFailed }
        guard Self.matchesSHA256(archive, expected: release.sha256) else { throw ExtensionError.checksumMismatch }
        try await Self.extractZip(at: downloadedURL, to: workDirectory)
        try FileManager.default.moveItem(at: Self.extensionRoot(in: workDirectory), to: destination)
    }

    static func latestRelease(in releases: JSON, matching asset: ExtensionCatalogEntry.AssetMatch) -> ExtensionRelease? {
        for release in releases.array where release["draft"].bool == false && release["prerelease"].bool == false {
            guard let tag = release["tag_name"].string,
                  let match = release["assets"].array.first(where: { $0["name"].string.map(asset.matches) == true }),
                  let url = match["browser_download_url"].string.flatMap(URL.init(string:)),
                  url.scheme == "https", url.host == "github.com",
                  let size = match["size"].int,
                  let digest = match["digest"].string, digest.hasPrefix("sha256:")
            else { continue }
            return ExtensionRelease(version: tag, assetURL: url, assetSize: size, sha256: String(digest.dropFirst(7)))
        }
        return nil
    }

    static func matchesSHA256(_ data: Data, expected: String) -> Bool {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == expected.lowercased()
    }

    static func extractZip(at archiveURL: URL, to destinationURL: URL) async throws {
        let listing = try await Self.run("/usr/bin/zipinfo", ["-t", archiveURL.path])
        guard listing.status == 0,
              let totals = Self.archiveTotals(fromZipInfo: listing.output),
              totals.entries <= Self.maximumArchiveEntries,
              totals.bytes <= Self.maximumExtractedSize
        else { throw ExtensionError.invalidArchive }
        let status = try await Self.run("/usr/bin/ditto", ["-x", "-k", archiveURL.path, destinationURL.path]).status
        guard status == 0, !Self.containsSymbolicLink(in: destinationURL) else { throw ExtensionError.invalidArchive }
    }

    static func archiveTotals(fromZipInfo output: String) -> (entries: Int, bytes: Int)? {
        guard let match = output.firstMatch(of: /(\d+) files?, (\d+) bytes uncompressed/),
              let entries = Int(match.1),
              let bytes = Int(match.2)
        else { return nil }
        return (entries, bytes)
    }

    private static func run(_ executable: String, _ arguments: [String]) async throws -> (status: Int32, output: String) {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
        return (status, String(bytes: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
    }

    static func containsSymbolicLink(in directory: URL) -> Bool {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey]) else {
            return true
        }
        return enumerator.contains { item in
            (try? (item as? URL)?.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != false
        }
    }

    static func extensionRoot(in directory: URL) throws -> URL {
        let hasManifest = { (url: URL) in FileManager.default.fileExists(atPath: url.appendingPathComponent("manifest.json").path) }
        if hasManifest(directory) {
            return directory
        }
        let children = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        let candidates = children.filter(hasManifest)
        guard candidates.count == 1, let root = candidates.first else { throw ExtensionError.invalidArchive }
        return root
    }
}
