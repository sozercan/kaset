import CryptoKit
import Foundation

struct ExtensionRelease: Equatable, Sendable {
    let version: String
    let assetURL: URL
    let assetSize: Int
    let sha256: String
}

struct DownloadedExtension: Sendable {
    let workDirectory: URL
    let extensionDirectory: URL
}

enum ExtensionReleaseError: LocalizedError, Equatable {
    case releaseUnavailable
    case downloadFailed
    case checksumMismatch
    case invalidArchive

    var errorDescription: String? {
        switch self {
        case .releaseUnavailable:
            String(localized: "No compatible release was found for this extension.")
        case .downloadFailed:
            String(localized: "The extension could not be downloaded. Check your connection and try again.")
        case .checksumMismatch:
            String(localized: "The downloaded extension did not match its published checksum.")
        case .invalidArchive:
            String(localized: "The downloaded extension could not be opened.")
        }
    }
}

protocol ExtensionReleaseProviding: Sendable {
    func latestRelease(for entry: ExtensionCatalogEntry) async throws -> ExtensionRelease
    func download(_ release: ExtensionRelease) async throws -> DownloadedExtension
}

struct GitHubExtensionReleaseClient: ExtensionReleaseProviding {
    static let maximumAssetSize = 64 * 1024 * 1024
    static let maximumExtractedSize = 256 * 1024 * 1024
    static let maximumArchiveEntries = 10000

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func latestRelease(for entry: ExtensionCatalogEntry) async throws -> ExtensionRelease {
        guard let url = URL(string: "https://api.github.com/repos/\(entry.repository)/releases?per_page=10") else {
            throw ExtensionReleaseError.releaseUnavailable
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        let (data, response) = try await self.session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ExtensionReleaseError.downloadFailed
        }
        guard let release = try Self.latestRelease(in: data, matching: entry.asset) else {
            throw ExtensionReleaseError.releaseUnavailable
        }
        return release
    }

    func download(_ release: ExtensionRelease) async throws -> DownloadedExtension {
        guard release.assetSize <= Self.maximumAssetSize else { throw ExtensionReleaseError.downloadFailed }

        var request = URLRequest(url: release.assetURL)
        request.timeoutInterval = 60
        let (downloadedURL, response) = try await self.session.download(for: request)
        defer { try? FileManager.default.removeItem(at: downloadedURL) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ExtensionReleaseError.downloadFailed
        }

        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("KasetExtensionDownload-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        do {
            let archiveURL = workDirectory.appendingPathComponent("extension.zip")
            try FileManager.default.moveItem(at: downloadedURL, to: archiveURL)
            let archive = try Data(contentsOf: archiveURL, options: .mappedIfSafe)
            guard archive.count <= Self.maximumAssetSize else { throw ExtensionReleaseError.downloadFailed }
            if !Self.matchesSHA256(archive, expected: release.sha256) {
                throw ExtensionReleaseError.checksumMismatch
            }
            let extractedURL = workDirectory.appendingPathComponent("extracted", isDirectory: true)
            try await Self.extractZip(at: archiveURL, to: extractedURL)
            return try DownloadedExtension(
                workDirectory: workDirectory,
                extensionDirectory: Self.extensionRoot(in: extractedURL)
            )
        } catch {
            try? FileManager.default.removeItem(at: workDirectory)
            throw error
        }
    }

    static func latestRelease(in data: Data, matching asset: ExtensionCatalogEntry.AssetMatch) throws -> ExtensionRelease? {
        let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
        for release in releases where !release.draft && !release.prerelease {
            guard let match = release.assets.first(where: { asset.matches($0.name) }),
                  let url = URL(string: match.browserDownloadURL),
                  url.scheme == "https", url.host == "github.com",
                  let digest = match.digest, digest.hasPrefix("sha256:")
            else { continue }
            let sha256 = String(digest.dropFirst("sha256:".count))
            return ExtensionRelease(version: release.tagName, assetURL: url, assetSize: match.size, sha256: sha256)
        }
        return nil
    }

    static func matchesSHA256(_ data: Data, expected: String) -> Bool {
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return actual == expected.lowercased()
    }

    static func extractZip(at archiveURL: URL, to destinationURL: URL) async throws {
        let listing = try await Self.run("/usr/bin/zipinfo", arguments: ["-t", archiveURL.path], capturesOutput: true)
        guard listing.status == 0,
              let totals = Self.archiveTotals(fromZipInfo: listing.output),
              totals.entries <= Self.maximumArchiveEntries,
              totals.bytes <= Self.maximumExtractedSize
        else { throw ExtensionReleaseError.invalidArchive }
        let status = try await Self.run("/usr/bin/ditto", arguments: ["-x", "-k", archiveURL.path, destinationURL.path], capturesOutput: false).status
        guard status == 0, !Self.containsSymbolicLink(in: destinationURL) else {
            throw ExtensionReleaseError.invalidArchive
        }
    }

    static func archiveTotals(fromZipInfo output: String) -> (entries: Int, bytes: Int)? {
        guard let match = output.firstMatch(of: /(\d+) files?, (\d+) bytes uncompressed/),
              let entries = Int(match.1),
              let bytes = Int(match.2)
        else { return nil }
        return (entries, bytes)
    }

    private static func run(
        _ executable: String,
        arguments: [String],
        capturesOutput: Bool
    ) async throws -> (status: Int32, output: String) {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = capturesOutput ? output : FileHandle.nullDevice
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
        let data = capturesOutput ? output.fileHandleForReading.readDataToEndOfFile() : Data()
        return (status, String(bytes: data, encoding: .utf8) ?? "")
    }

    static func containsSymbolicLink(in directory: URL) -> Bool {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isSymbolicLinkKey]
        ) else { return true }
        for case let url as URL in enumerator
            where (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != false
        {
            return true
        }
        return false
    }

    static func extensionRoot(in directory: URL) throws -> URL {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: directory.appendingPathComponent("manifest.json").path) {
            return directory
        }
        let children = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        let candidates = children.filter {
            fileManager.fileExists(atPath: $0.appendingPathComponent("manifest.json").path)
        }
        guard candidates.count == 1, let root = candidates.first else {
            throw ExtensionReleaseError.invalidArchive
        }
        return root
    }
}

private struct GitHubRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String
        let size: Int
        let digest: String?

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
            case digest
        }
    }

    let tagName: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case draft
        case prerelease
        case assets
    }
}
