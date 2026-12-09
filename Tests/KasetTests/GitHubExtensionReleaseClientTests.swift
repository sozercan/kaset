import CryptoKit
import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
final class GitHubExtensionReleaseClientTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "GitHubExtensionReleaseClientTests-\(UUID().uuidString)")

    deinit {
        try? FileManager.default.removeItem(at: self.root)
    }

    @Test("Release selection skips drafts, prereleases, releases without a Safari build or SHA-256 digest, and non-GitHub URLs")
    func selectsLatestCompatibleRelease() throws {
        func release(_ tag: String, draft: Bool = false, prerelease: Bool = false, name: String = "SafariExtension.zip", host: String = "github.com", digest: JSON = .null) -> JSON {
            ["tag_name": .string(tag), "draft": .bool(draft), "prerelease": .bool(prerelease), "assets": [
                ["name": .string(name), "browser_download_url": .string("https://\(host)/a/b/\(tag).zip"), "size": 42, "digest": digest],
            ]]
        }
        let releases: JSON = [
            release("5.0", draft: true, digest: "sha256:ABC123"),
            release("4.0", prerelease: true, digest: "sha256:ABC123"),
            release("3.0", name: "ChromeExtension.zip", digest: "sha256:ABC123"),
            release("2.7"),
            release("2.6", digest: "md5:ABC123"),
            release("2.5", host: "example.com", digest: "sha256:ABC123"),
            release("2.0", digest: "sha256:ABC123"),
        ]
        let expected = try ExtensionRelease(version: "2.0", assetURL: #require(URL(string: "https://github.com/a/b/2.0.zip")), assetSize: 42, sha256: "ABC123")
        #expect(GitHubExtensionReleaseClient.latestRelease(in: releases, matching: .exact("SafariExtension.zip")) == expected)
    }

    @Test("Archive totals, suffix matching, checksums, and App Store links")
    func helpers() {
        let totals = GitHubExtensionReleaseClient.archiveTotals(fromZipInfo: "1012 files, 42067104 bytes uncompressed, 8888415 bytes compressed:  78.9%\n")
        #expect(totals?.entries == 1012 && totals?.bytes == 42_067_104)
        #expect(GitHubExtensionReleaseClient.archiveTotals(fromZipInfo: "1 file, 12 bytes uncompressed, 12 bytes compressed:  0.0%")?.entries == 1)
        #expect(GitHubExtensionReleaseClient.archiveTotals(fromZipInfo: "Empty zipfile.") == nil)

        let match = ExtensionCatalogEntry.AssetMatch.suffix(".safari.zip")
        #expect(match.matches("uBOLite_2026.1127.1828.safari.zip") && !match.matches("uBOLite_2026.1127.1828.chromium.zip"))

        let digest = "59447e97991588ad7aef9713fb4e0f32ca7ed0465dd8a9de5887afbd6b04c2d8"
        #expect(GitHubExtensionReleaseClient.matchesSHA256(Data("kaset".utf8), expected: digest.uppercased()))
        #expect(!GitHubExtensionReleaseClient.matchesSHA256(Data("other".utf8), expected: digest))

        for entry in ExtensionCatalog.entries {
            #expect(entry.appStoreURL?.scheme == "macappstore" && entry.appStoreURL?.lastPathComponent == "id\(entry.appStoreID)")
        }
    }

    @Test("Extraction finds manifest.json at the archive root or inside a single top-level folder", arguments: [false, true])
    func extractsArchive(keepParent: Bool) async throws {
        let archive = try self.archive(keepParent: keepParent, files: ["js/background.js"])
        let destination = self.root.appending(path: "out")
        try await GitHubExtensionReleaseClient.extractZip(at: archive, to: destination)
        let extensionRoot = try GitHubExtensionReleaseClient.extensionRoot(in: destination)
        #expect(FileManager.default.fileExists(atPath: extensionRoot.appending(path: "js/background.js").path))
    }

    @Test("Archives with a symbolic link or that are not zip files are rejected", arguments: [false, true])
    func rejectsInvalidArchives(symlink: Bool) async throws {
        let archive = symlink ? try self.archive(symlink: true) : self.root.appending(path: "plain.zip")
        if !symlink {
            try FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true)
            try Data("not a zip".utf8).write(to: archive)
        }
        await #expect(throws: ExtensionError.invalidArchive) {
            try await GitHubExtensionReleaseClient.extractZip(at: archive, to: self.root.appending(path: "out"))
        }
    }

    @Test("The App Store check rejects unsigned and non-App Store bundles")
    func appStoreSignatureCheck() throws {
        let bundle = self.root.appending(path: "Check.appex")
        try FileManager.default.createDirectory(at: bundle.appending(path: "Contents/Resources"), withIntermediateDirectories: true)
        #expect(!InstalledAppStoreExtensionLocator.isAppStoreSigned(bundle, identifier: "app.ajay.sponsor.macos.extension"))
        #expect(!InstalledAppStoreExtensionLocator.isAppStoreSigned(URL(filePath: "/System/Applications/Calculator.app"), identifier: "com.apple.calculator"))
    }

    @Test("A verified download is extracted to the destination")
    func verifiedDownloadIsExtracted() async throws {
        let archive = try Data(contentsOf: self.archive())
        let destination = self.root.appending(path: "installed")
        try await self.client(body: archive).download(self.release(archive), to: destination)
        #expect(FileManager.default.fileExists(atPath: destination.appending(path: "manifest.json").path))
    }

    @Test("Bad checksums, failed responses, oversized assets, and failed lookups are rejected without installing")
    func failedDownloads() async throws {
        let archive = try Data(contentsOf: self.archive())
        let destination = self.root.appending(path: "installed")
        let requests = LockedCounter()
        await #expect(throws: ExtensionError.checksumMismatch) {
            try await self.client(body: archive).download(self.release(archive, sha256: String(repeating: "0", count: 64)), to: destination)
        }
        await #expect(throws: ExtensionError.downloadFailed) { try await self.client(status: 404, body: Data()).download(self.release(archive), to: destination) }
        await #expect(throws: ExtensionError.downloadFailed) {
            try await self.client(body: archive, requests: requests).download(self.release(archive, size: GitHubExtensionReleaseClient.maximumAssetSize + 1), to: destination)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        #expect(requests.isEmpty)
        let entry = try #require(ExtensionCatalog.entry(id: ExtensionCatalog.sponsorBlockID))
        await #expect(throws: ExtensionError.downloadFailed) { try await self.client(status: 403, body: Data("{}".utf8)).latestRelease(for: entry) }
    }

    private func client(status: Int = 200, body: Data, requests: LockedCounter? = nil) -> GitHubExtensionReleaseClient {
        GitHubExtensionReleaseClient(session: MockURLProtocol.makeMockSession { request in
            requests?.increment()
            let response = request.url.flatMap { HTTPURLResponse(url: $0, statusCode: status, httpVersion: nil, headerFields: nil) }
            return try (#require(response), body)
        })
    }

    private func release(_ archive: Data, sha256: String? = nil, size: Int? = nil) throws -> ExtensionRelease {
        let digest = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
        let url = try #require(URL(string: "https://github.com/test/extension/releases/download/1.0/SafariExtension.zip"))
        return ExtensionRelease(version: "1.0", assetURL: url, assetSize: size ?? archive.count, sha256: sha256 ?? digest)
    }

    private func archive(keepParent: Bool = false, files: [String] = [], symlink: Bool = false) throws -> URL {
        let source = self.root.appending(path: "Extension-\(UUID().uuidString)")
        for file in ["manifest.json"] + files {
            try FileManager.default.createDirectory(at: source.appending(path: file).deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: source.appending(path: file))
        }
        if symlink {
            try FileManager.default.createSymbolicLink(at: source.appending(path: "outside.json"), withDestinationURL: self.root.appending(path: "secret.json"))
        }
        let archive = self.root.appending(path: "\(UUID().uuidString).zip")
        let zip = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-c", "-k"] + (keepParent ? ["--keepParent"] : []) + [source.path, archive.path])
        zip.waitUntilExit()
        #expect(zip.terminationStatus == 0)
        return archive
    }
}
