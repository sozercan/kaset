import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import Kaset

private final class RequestCounter: Sendable {
    private let count = Mutex(0)

    var value: Int {
        self.count.withLock { $0 }
    }

    func increment() {
        self.count.withLock { $0 += 1 }
    }
}

@Suite(.serialized, .tags(.service))
struct GitHubExtensionDownloadTests {
    private static let assetURL = URL(string: "https://github.com/test/extension/releases/download/1.0/SafariExtension.zip")

    private func makeArchive() throws -> Data {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("GitHubExtensionDownloadTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Extension", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: source.appendingPathComponent("manifest.json"))
        let archive = root.appendingPathComponent("extension.zip")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", source.path, archive.path]
        try zip.run()
        zip.waitUntilExit()
        #expect(zip.terminationStatus == 0)
        return try Data(contentsOf: archive)
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func downloadDirectories() -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []
        return Set(names.filter { $0.hasPrefix("KasetExtensionDownload-") })
    }

    private func makeClient(status: Int, body: Data, requests: RequestCounter? = nil) -> GitHubExtensionReleaseClient {
        let session = MockURLProtocol.makeMockSession { request in
            requests?.increment()
            guard let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
            else { throw URLError(.badURL) }
            return (response, body)
        }
        return GitHubExtensionReleaseClient(session: session)
    }

    private func release(for archive: Data, sha256: String? = nil, size: Int? = nil) throws -> ExtensionRelease {
        try ExtensionRelease(
            version: "1.0",
            assetURL: #require(Self.assetURL),
            assetSize: size ?? archive.count,
            sha256: sha256 ?? self.sha256(archive)
        )
    }

    @Test("A download that matches its checksum is extracted")
    func verifiedDownloadIsExtracted() async throws {
        let archive = try self.makeArchive()
        let client = self.makeClient(status: 200, body: archive)

        let downloaded = try await client.download(self.release(for: archive))
        defer { try? FileManager.default.removeItem(at: downloaded.workDirectory) }

        #expect(FileManager.default.fileExists(atPath: downloaded.extensionDirectory.appendingPathComponent("manifest.json").path))
    }

    @Test("A download with the wrong checksum is rejected and leaves nothing behind")
    func checksumMismatchIsRejected() async throws {
        let archive = try self.makeArchive()
        let client = self.makeClient(status: 200, body: archive)
        let before = self.downloadDirectories()

        await #expect(throws: ExtensionReleaseError.checksumMismatch) {
            try await client.download(self.release(for: archive, sha256: String(repeating: "0", count: 64)))
        }
        #expect(self.downloadDirectories() == before)
    }

    @Test("A failed download response is reported as a download failure")
    func failedResponseIsRejected() async throws {
        let archive = try self.makeArchive()
        let client = self.makeClient(status: 404, body: Data())
        let before = self.downloadDirectories()

        await #expect(throws: ExtensionReleaseError.downloadFailed) {
            try await client.download(self.release(for: archive))
        }
        #expect(self.downloadDirectories() == before)
    }

    @Test("An asset larger than the limit is refused before downloading")
    func oversizedAssetIsRefused() async throws {
        let archive = try self.makeArchive()
        let requests = RequestCounter()
        let client = self.makeClient(status: 200, body: archive, requests: requests)

        await #expect(throws: ExtensionReleaseError.downloadFailed) {
            try await client.download(self.release(for: archive, size: GitHubExtensionReleaseClient.maximumAssetSize + 1))
        }
        #expect(requests.value == 0)
    }

    @Test("A failed release lookup, such as a rate limit, is reported as retryable")
    func failedLookupIsRetryable() async throws {
        let client = self.makeClient(status: 403, body: Data("{}".utf8))
        let entry = try #require(ExtensionCatalog.entry(id: ExtensionCatalog.sponsorBlockID))

        await #expect(throws: ExtensionReleaseError.downloadFailed) {
            try await client.latestRelease(for: entry)
        }
    }
}
