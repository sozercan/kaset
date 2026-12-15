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

    var session: URLSession = .shared

    func latestRelease(for entry: ExtensionCatalogEntry) async throws -> ExtensionRelease {
        guard let url = URL(string: "https://api.github.com/repos/\(entry.repository)/releases?per_page=10") else { throw ExtensionError.releaseUnavailable }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await self.session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ExtensionError.downloadFailed }
        guard let release = try Self.latestRelease(in: JSON(data: data), assetSuffix: entry.assetSuffix) else { throw ExtensionError.releaseUnavailable }
        return release
    }

    func download(_ release: ExtensionRelease, to destination: URL) async throws {
        guard release.assetSize <= Self.maximumAssetSize else { throw ExtensionError.downloadFailed }
        let (downloadedURL, response) = try await self.session.download(for: URLRequest(url: release.assetURL, timeoutInterval: 60))
        let workDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("KasetExtensionDownload-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: downloadedURL)
            try? FileManager.default.removeItem(at: workDirectory)
        }
        let archive = try Data(contentsOf: downloadedURL, options: .mappedIfSafe)
        guard (response as? HTTPURLResponse)?.statusCode == 200, archive.count <= Self.maximumAssetSize else { throw ExtensionError.downloadFailed }
        guard Self.matchesSHA256(archive, expected: release.sha256) else { throw ExtensionError.checksumMismatch }
        try await Self.extractZip(at: downloadedURL, to: workDirectory)
        try FileManager.default.moveItem(at: Self.extensionRoot(in: workDirectory), to: destination)
    }

    static func latestRelease(in releases: JSON, assetSuffix: String) -> ExtensionRelease? {
        releases.array.lazy.filter { $0["draft"].bool == false && $0["prerelease"].bool == false }.compactMap { release -> ExtensionRelease? in
            guard let tag = release["tag_name"].string,
                  let asset = release["assets"].array.first(where: { $0["name"].string.map { "/\($0)".hasSuffix(assetSuffix) } == true }),
                  let url = asset["browser_download_url"].string.flatMap(URL.init(string:)), url.scheme == "https", url.host == "github.com",
                  let size = asset["size"].int, let digest = asset["digest"].string, digest.hasPrefix("sha256:")
            else { return nil }
            return ExtensionRelease(version: tag, assetURL: url, assetSize: size, sha256: String(digest.dropFirst(7)))
        }.first
    }

    static func matchesSHA256(_ data: Data, expected: String) -> Bool {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == expected.lowercased()
    }

    static func extractZip(at archiveURL: URL, to destinationURL: URL) async throws {
        let listing = try await Self.run("/usr/bin/zipinfo", ["-t", archiveURL.path])
        guard listing.status == 0, let totals = Self.archiveTotals(fromZipInfo: listing.output), totals.entries <= 10000, totals.bytes <= 256 * 1024 * 1024 else {
            throw ExtensionError.invalidArchive
        }
        let status = try await Self.run("/usr/bin/ditto", ["-x", "-k", archiveURL.path, destinationURL.path]).status
        let items = FileManager.default.enumerator(at: destinationURL, includingPropertiesForKeys: [.isSymbolicLinkKey])
        let hasSymbolicLink = items?.contains { (try? ($0 as? URL)?.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != false } ?? true
        guard status == 0, !hasSymbolicLink else { throw ExtensionError.invalidArchive }
    }

    static func archiveTotals(fromZipInfo output: String) -> (entries: Int, bytes: Int)? {
        guard let match = output.firstMatch(of: /(\d+) files?, (\d+) bytes uncompressed/), let entries = Int(match.1), let bytes = Int(match.2) else { return nil }
        return (entries, bytes)
    }

    static func extensionRoot(in directory: URL) throws -> URL {
        let hasManifest = { (url: URL) in FileManager.default.fileExists(atPath: url.appendingPathComponent("manifest.json").path) }
        if hasManifest(directory) {
            return directory
        }
        let candidates = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]).filter(hasManifest)
        guard candidates.count == 1, let root = candidates.first else { throw ExtensionError.invalidArchive }
        return root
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
}
