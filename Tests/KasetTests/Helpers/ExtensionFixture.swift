import Foundation
import Synchronization
@testable import Kaset

actor FakeExtensionReleases: ExtensionReleaseProviding {
    private var latest: [String: (version: String, source: URL)] = [:]
    private(set) var downloadCount = 0

    func publish(_ version: String, source: URL, for catalogID: String = ExtensionCatalog.sponsorBlockID) {
        self.latest[catalogID] = (version, source)
    }

    func latestRelease(for entry: ExtensionCatalogEntry) throws -> ExtensionRelease {
        guard let release = self.latest[entry.id], let url = URL(string: "https://github.com/test/\(entry.id)/\(release.version).zip") else {
            throw ExtensionError.releaseUnavailable
        }
        return ExtensionRelease(version: release.version, assetURL: url, assetSize: 1, sha256: "test-digest")
    }

    func download(_ release: ExtensionRelease, to destination: URL) throws {
        guard let source = self.latest.values.first(where: { $0.version == release.version })?.source else {
            throw ExtensionError.downloadFailed
        }
        self.downloadCount += 1
        try FileManager.default.copyItem(at: source, to: destination)
    }
}

final class FakeAppStore: AppStoreExtensionLocating {
    private let urls = Mutex<[AppStoreExtensionSource: URL]>([:])
    private let lookups = Mutex(0)

    var lookupCount: Int {
        self.lookups.withLock { $0 }
    }

    func install(_ url: URL?, for source: AppStoreExtensionSource) {
        self.urls.withLock { $0[source] = url }
    }

    func resourcesURL(for source: AppStoreExtensionSource) -> URL? {
        self.lookups.withLock { $0 += 1 }
        return self.urls.withLock { $0[source] }
    }
}

@MainActor
struct InstalledExtension {
    let manager: ExtensionsManager
    let updater: ExtensionCatalogUpdater
    let id: String
    var resources: URL?
}

@MainActor
struct ExtensionFixture {
    let root = FileManager.default.temporaryDirectory.appending(path: "ExtensionFixture-\(UUID().uuidString)")
    let releases = FakeExtensionReleases()
    let appStore = FakeAppStore()
    let entry = ExtensionCatalog.entry(id: ExtensionCatalog.sponsorBlockID) ?? ExtensionCatalog.entries[0]

    var listURL: URL {
        self.root.appending(path: "Kaset/extensions.json")
    }

    func folder(_ relativePath: String) -> URL {
        self.root.appending(path: "Kaset/ManagedExtensions/\(relativePath)")
    }

    func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    func managedFolders() -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: self.root.appending(path: "Kaset/ManagedExtensions").path)) ?? [])
    }

    func manager() -> ExtensionsManager {
        ExtensionsManager(store: ExtensionStore(listURL: self.listURL), appStore: self.appStore)
    }

    func updater(_ manager: ExtensionsManager) -> ExtensionCatalogUpdater {
        ExtensionCatalogUpdater(manager: manager, releases: self.releases)
    }

    func source(_ name: String = "Source", version: String = "1.0", manifest: JSON = [:], files: [String] = []) throws -> URL {
        let url = self.root.appending(path: "\(name)-\(version)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let defaults: [String: JSON] = ["name": "__MSG_fullName__", "version": .string(version), "manifest_version": 3, "options_ui": ["page": "options.html"]]
        try JSON.object(defaults.merging(manifest.object) { $1 }).data().write(to: url.appending(path: "manifest.json"))
        for file in files {
            try FileManager.default.createDirectory(at: url.appending(path: file).deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("\n".utf8).write(to: url.appending(path: file))
        }
        return url
    }

    func editManifest(in directory: URL, _ change: (inout [String: JSON]) -> Void) throws {
        let url = directory.appending(path: "manifest.json")
        var manifest = try JSON(data: Data(contentsOf: url)).object
        change(&manifest)
        try JSON.object(manifest).data().write(to: url)
    }

    func publish(_ version: String, permissions: [JSON] = ["storage"]) async throws {
        try await self.releases.publish(version, source: self.source(version: version, manifest: ["permissions": .array(permissions)]))
    }

    func breakSaving() throws {
        try? FileManager.default.removeItem(at: self.listURL)
        try FileManager.default.createDirectory(at: self.listURL, withIntermediateDirectories: true)
    }

    func restoreSaving() throws {
        try FileManager.default.removeItem(at: self.listURL)
    }

    func installApproved(_ version: String = "1.0") async throws -> InstalledExtension {
        try await self.publish(version)
        let manager = self.manager()
        let updater = self.updater(manager)
        let id = try await updater.installCatalogExtension(self.entry)
        try await manager.approveExtension(manager.permissionReview(id: id))
        return InstalledExtension(manager: manager, updater: updater, id: id)
    }

    func installAppStoreCopy() async throws -> InstalledExtension {
        let resources = try self.source(version: "6.1.6")
        self.appStore.install(resources, for: self.entry.appStore)
        let manager = self.manager()
        let updater = self.updater(manager)
        let id = try await updater.installCatalogExtension(self.entry)
        try await manager.approveExtension(manager.permissionReview(id: id))
        return InstalledExtension(manager: manager, updater: updater, id: id, resources: resources)
    }

    nonisolated func cleanUp() {
        try? FileManager.default.removeItem(at: self.root)
    }
}
