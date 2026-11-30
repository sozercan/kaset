import Foundation
import Synchronization
import Testing
import WebKit
@testable import Kaset

private actor FakeExtensionReleaseProvider: ExtensionReleaseProviding {
    private var latest: [String: (version: String, source: URL)] = [:]
    private(set) var downloadCount = 0

    func publish(version: String, source: URL, for catalogID: String) {
        self.latest[catalogID] = (version, source)
    }

    func latestRelease(for entry: ExtensionCatalogEntry) async throws -> ExtensionRelease {
        guard let release = self.latest[entry.id],
              let url = URL(string: "https://github.com/test/\(entry.id)/\(release.version).zip")
        else { throw ExtensionReleaseError.releaseUnavailable }
        return ExtensionRelease(version: release.version, assetURL: url, assetSize: 1, sha256: "test-digest")
    }

    func download(_ release: ExtensionRelease) async throws -> DownloadedExtension {
        guard let source = self.latest.values.first(where: { $0.version == release.version })?.source else {
            throw ExtensionReleaseError.downloadFailed
        }
        self.downloadCount += 1
        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FakeExtensionDownload-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        let extensionDirectory = workDirectory.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.copyItem(at: source, to: extensionDirectory)
        return DownloadedExtension(workDirectory: workDirectory, extensionDirectory: extensionDirectory)
    }
}

private final class FakeAppStoreExtensionLocator: AppStoreExtensionLocating {
    private let urls = Mutex<[String: URL]>([:])
    private let lookups = Mutex(0)

    var lookupCount: Int {
        self.lookups.withLock { $0 }
    }

    func install(_ url: URL, for source: AppStoreExtensionSource) {
        self.urls.withLock { $0[source.extensionBundleID] = url }
    }

    func uninstall(_ source: AppStoreExtensionSource) {
        self.urls.withLock { $0[source.extensionBundleID] = nil }
    }

    func resourcesURL(for source: AppStoreExtensionSource) -> URL? {
        self.lookups.withLock { $0 += 1 }
        return self.urls.withLock { $0[source.extensionBundleID] }
    }
}

@MainActor
private struct AppStoreInstall {
    let manager: ExtensionsManager
    let id: String
    let resources: URL
}

@Suite(.serialized, .tags(.service))
@MainActor
struct ExtensionCatalogUpdateTests {
    private let catalogID = ExtensionCatalog.sponsorBlockID

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExtensionCatalogUpdateTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func persistenceURL(in root: URL) -> URL {
        root.appendingPathComponent("Kaset", isDirectory: true).appendingPathComponent("extensions.json")
    }

    private func managedURL(_ relativePath: String, in root: URL) -> URL {
        root.appendingPathComponent("Kaset/ManagedExtensions", isDirectory: true)
            .appendingPathComponent(relativePath, isDirectory: true)
    }

    private func makeManager(
        in root: URL,
        provider: FakeExtensionReleaseProvider,
        appStore: FakeAppStoreExtensionLocator = FakeAppStoreExtensionLocator()
    ) -> ExtensionsManager {
        ExtensionsManager(persistenceURL: self.persistenceURL(in: root), releaseProvider: provider, appStoreLocator: appStore)
    }

    private func writeManifestVersion(_ version: String, in source: URL) throws {
        let url = source.appendingPathComponent("manifest.json")
        var manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        manifest["version"] = version
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: url)
    }

    private func installApprovedAppStoreCopy(
        in root: URL,
        provider: FakeExtensionReleaseProvider,
        appStore: FakeAppStoreExtensionLocator
    ) async throws -> AppStoreInstall {
        let entry = try #require(ExtensionCatalog.entry(id: self.catalogID))
        let appStoreSource = try #require(entry.appStore)
        let resources = try self.makeSource(in: root, version: "6.1.6")
        appStore.install(resources, for: appStoreSource)
        let manager = self.makeManager(in: root, provider: provider, appStore: appStore)
        let id = try await manager.installCatalogExtension(entry)
        try await manager.approveExtension(manager.permissionReview(id: id))
        return AppStoreInstall(manager: manager, id: id, resources: resources)
    }

    private func makeSource(in root: URL, version: String, permissions: [String] = ["storage"]) throws -> URL {
        let source = root.appendingPathComponent("source-\(version)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "name": "__MSG_fullName__",
            "version": version,
            "description": "Test extension",
            "manifest_version": 3,
            "permissions": permissions,
            "options_ui": ["page": "options.html"],
        ]
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys])
            .write(to: source.appendingPathComponent("manifest.json"))
        return source
    }

    private func installApproved(
        in root: URL,
        provider: FakeExtensionReleaseProvider,
        version: String = "1.0"
    ) async throws -> (ExtensionsManager, String) {
        try await provider.publish(version: version, source: self.makeSource(in: root, version: version), for: self.catalogID)
        let manager = self.makeManager(in: root, provider: provider)
        let entry = try #require(ExtensionCatalog.entry(id: self.catalogID))
        let id = try await manager.installCatalogExtension(entry)
        try await manager.approveExtension(manager.permissionReview(id: id))
        return (manager, id)
    }

    @Test("Installing a catalog extension records its catalog name and release version and waits for review")
    func installRecordsCatalogMetadata() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        try await provider.publish(version: "6.1.7", source: self.makeSource(in: root, version: "6.1.7"), for: self.catalogID)
        let manager = self.makeManager(in: root, provider: provider)
        let entry = try #require(ExtensionCatalog.entry(id: self.catalogID))

        let id = try await manager.installCatalogExtension(entry)
        let again = try await manager.installCatalogExtension(entry)

        let ext = try #require(manager.extensions.first)
        #expect(again == id)
        #expect(manager.extensions.count == 1)
        #expect(ext.name == "SponsorBlock")
        #expect(ext.catalogID == self.catalogID)
        #expect(ext.version == "6.1.7")
        #expect(ext.optionsPath == "options.html")
        #expect(!ext.isEnabled)
        #expect(ext.approvedPermissions == nil)
        #expect(FileManager.default.fileExists(atPath: self.managedURL(ext.relativePath, in: root).appendingPathComponent("manifest.json").path))
        #expect(await provider.downloadCount == 1)
    }

    @Test("An installed App Store copy is used in place of a GitHub download")
    func installPrefersAppStoreCopy() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        try await provider.publish(version: "6.1.7", source: self.makeSource(in: root, version: "6.1.7"), for: self.catalogID)
        let appStore = FakeAppStoreExtensionLocator()

        let install = try await self.installApprovedAppStoreCopy(in: root, provider: provider, appStore: appStore)
        let manager = install.manager, id = install.id, resources = install.resources

        let ext = try #require(manager.extensions.first)
        #expect(manager.extensions.count == 1)
        #expect(ext.appStoreSource == ExtensionCatalog.entry(id: self.catalogID)?.appStore)
        #expect(ext.version == "6.1.6")
        #expect(ext.optionsPath == "options.html")
        #expect(ext.isEnabled)
        #expect(manager.resolvedURLs().map(\.url) == [resources])
        #expect(manager.resolvedURLs().map(\.id) == [id])
        #expect(await provider.downloadCount == 0)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Kaset/ManagedExtensions").path))
    }

    @Test("Installed App Store copies are added automatically, turned off, and only once")
    func syncAddsAppStoreCopiesTurnedOff() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let appStore = FakeAppStoreExtensionLocator()
        let source = try #require(ExtensionCatalog.entry(id: self.catalogID)?.appStore)
        let resources = try self.makeSource(in: root, version: "6.1.6")
        appStore.install(resources, for: source)
        let manager = self.makeManager(in: root, provider: provider, appStore: appStore)

        await manager.syncAppStoreCopies()
        await manager.syncAppStoreCopies()

        let ext = try #require(manager.extensions.first)
        #expect(manager.extensions.count == 1)
        #expect(ext.catalogID == self.catalogID)
        #expect(ext.appStoreSource == source)
        #expect(ext.version == "6.1.6")
        #expect(!ext.isEnabled)
        #expect(ext.approvedPermissions == nil)
        #expect(manager.resolvedURLs().isEmpty)
        #expect(await provider.downloadCount == 0)

        try await manager.approveExtension(manager.permissionReview(id: ext.id))
        #expect(manager.resolvedURLs().map(\.url) == [resources])
    }

    @Test("Adding App Store copies leaves an existing GitHub install alone")
    func syncKeepsGitHubInstall() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, id) = try await self.installApproved(in: root, provider: provider)
        let appStore = FakeAppStoreExtensionLocator()
        let source = try #require(ExtensionCatalog.entry(id: self.catalogID)?.appStore)
        try appStore.install(self.makeSource(in: root, version: "6.1.6"), for: source)
        let relaunched = self.makeManager(in: root, provider: provider, appStore: appStore)
        #expect(manager.extensions.map(\.id) == [id])

        await relaunched.syncAppStoreCopies()

        #expect(relaunched.extensions.map(\.id) == [id])
        #expect(relaunched.extensions.first?.appStoreSource == nil)
    }

    @Test("An unreadable extension list is not overwritten by automatic App Store discovery")
    func syncLeavesUnreadableListAlone() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistenceURL = self.persistenceURL(in: root)
        try FileManager.default.createDirectory(at: persistenceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "{ not valid json".write(to: persistenceURL, atomically: true, encoding: .utf8)
        let appStore = FakeAppStoreExtensionLocator()
        let source = try #require(ExtensionCatalog.entry(id: self.catalogID)?.appStore)
        try appStore.install(self.makeSource(in: root, version: "6.1.6"), for: source)
        let manager = self.makeManager(in: root, provider: FakeExtensionReleaseProvider(), appStore: appStore)

        await manager.syncAppStoreCopies()

        #expect(manager.extensions.isEmpty)
        #expect(try String(contentsOf: persistenceURL, encoding: .utf8) == "{ not valid json")
    }

    @Test("Launch skips the App Store lookup for copies that are turned off")
    func launchSkipsDisabledAppStoreCopies() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let appStore = FakeAppStoreExtensionLocator()
        let source = try #require(ExtensionCatalog.entry(id: self.catalogID)?.appStore)
        try appStore.install(self.makeSource(in: root, version: "6.1.6"), for: source)
        await self.makeManager(in: root, provider: provider, appStore: appStore).syncAppStoreCopies()
        let lookupsBeforeLaunch = appStore.lookupCount

        let relaunched = self.makeManager(in: root, provider: provider, appStore: appStore)

        #expect(relaunched.extensions.count == 1)
        #expect(relaunched.resolvedURLs().isEmpty)
        #expect(appStore.lookupCount == lookupsBeforeLaunch)
    }

    @Test("Update checks leave App Store copies to the App Store and pick up their new version")
    func updateCheckSkipsAppStoreCopy() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let appStore = FakeAppStoreExtensionLocator()
        let install = try await self.installApprovedAppStoreCopy(in: root, provider: provider, appStore: appStore)
        let manager = install.manager, id = install.id, resources = install.resources
        try await provider.publish(version: "9.0", source: self.makeSource(in: root, version: "9.0"), for: self.catalogID)
        try self.writeManifestVersion("6.1.7", in: resources)

        try await manager.checkForUpdates()

        let ext = try #require(manager.extensions.first)
        #expect(ext.version == "6.1.7")
        #expect(ext.pendingUpdate == nil)
        #expect(ext.approvedPermissions != nil)
        #expect(manager.updatedThisSession.contains(id))
        #expect(await provider.downloadCount == 0)
    }

    @Test("A relaunch picks up an App Store update without asking to restart again")
    func relaunchRefreshesAppStoreVersion() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let appStore = FakeAppStoreExtensionLocator()
        let install = try await self.installApprovedAppStoreCopy(in: root, provider: provider, appStore: appStore)
        let id = install.id, resources = install.resources
        try self.writeManifestVersion("6.1.7", in: resources)

        let relaunched = self.makeManager(in: root, provider: provider, appStore: appStore)

        #expect(relaunched.extensions.first?.version == "6.1.7")
        #expect(!relaunched.updatedThisSession.contains(id))
        #expect(relaunched.resolvedURLs().map(\.id) == [id])
    }

    @Test("A deleted App Store app is reported and not loaded, and the entry is kept")
    func missingAppStoreAppIsReported() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let appStore = FakeAppStoreExtensionLocator()
        let install = try await self.installApprovedAppStoreCopy(in: root, provider: provider, appStore: appStore)
        let id = install.id
        let source = try #require(ExtensionCatalog.entry(id: self.catalogID)?.appStore)
        appStore.uninstall(source)

        let relaunched = self.makeManager(in: root, provider: provider, appStore: appStore)

        #expect(relaunched.unavailableAppStoreIDs == [id])
        #expect(relaunched.resolvedURLs().isEmpty)
        #expect(relaunched.extensions.map(\.id) == [id])
        await #expect(throws: ExtensionConsentError.self) {
            try await relaunched.permissionReview(id: id)
        }
    }

    @Test("Removing an App Store copy deletes no files")
    func removeAppStoreCopyKeepsFiles() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let appStore = FakeAppStoreExtensionLocator()
        let install = try await self.installApprovedAppStoreCopy(in: root, provider: provider, appStore: appStore)
        let manager = install.manager, id = install.id, resources = install.resources
        try await provider.publish(version: "1.0", source: self.makeSource(in: root, version: "1.0"), for: ExtensionCatalog.uBlockOriginLiteID)
        let gitHubID = try await manager.installCatalogExtension(#require(ExtensionCatalog.entry(id: ExtensionCatalog.uBlockOriginLiteID)))
        let gitHubPath = try #require(manager.extensions.first { $0.id == gitHubID }?.relativePath)

        try manager.removeExtension(id: id)

        #expect(manager.extensions.map(\.id) == [gitHubID])
        #expect(FileManager.default.fileExists(atPath: resources.appendingPathComponent("manifest.json").path))
        #expect(FileManager.default.fileExists(atPath: self.managedURL(gitHubPath, in: root).appendingPathComponent("manifest.json").path))
    }

    @Test("An update with unchanged access applies, keeps approval, and removes the old copy on the next launch")
    func compatibleUpdateApplies() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, id) = try await self.installApproved(in: root, provider: provider)
        let oldPath = try #require(manager.extensions.first?.relativePath)

        try await provider.publish(version: "1.1", source: self.makeSource(in: root, version: "1.1"), for: self.catalogID)
        try await manager.checkForUpdates()

        let ext = try #require(manager.extensions.first)
        #expect(ext.id == id)
        #expect(ext.version == "1.1")
        #expect(ext.relativePath != oldPath)
        #expect(ext.isEnabled)
        #expect(ext.approvedPermissions != nil)
        #expect(ext.pendingUpdate == nil)
        #expect(manager.updatedThisSession.contains(id))
        #expect(FileManager.default.fileExists(atPath: self.managedURL(oldPath, in: root).path))

        let relaunched = self.makeManager(in: root, provider: provider)
        #expect(relaunched.resolvedURLs().map(\.url.lastPathComponent) == [ext.relativePath])
        #expect(!FileManager.default.fileExists(atPath: self.managedURL(oldPath, in: root).path))
    }

    @Test("Checking again for the installed version downloads nothing")
    func sameVersionSkipsDownload() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, _) = try await self.installApproved(in: root, provider: provider)

        try await manager.checkForUpdates()

        #expect(await provider.downloadCount == 1)
        #expect(manager.updatedThisSession.isEmpty)
    }

    @Test("An install that cannot be saved fails, leaves nothing behind, and can be retried")
    func unsavedInstallRollsBack() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        try await provider.publish(version: "1.0", source: self.makeSource(in: root, version: "1.0"), for: self.catalogID)
        let manager = self.makeManager(in: root, provider: provider)
        let entry = try #require(ExtensionCatalog.entry(id: self.catalogID))
        let persistenceURL = self.persistenceURL(in: root)
        try FileManager.default.createDirectory(at: persistenceURL, withIntermediateDirectories: true)

        await #expect(throws: (any Error).self) {
            try await manager.installCatalogExtension(entry)
        }
        #expect(manager.extensions.isEmpty)
        let managed = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Kaset/ManagedExtensions").path)
        #expect(managed.isEmpty)

        try FileManager.default.removeItem(at: persistenceURL)
        let id = try await manager.installCatalogExtension(entry)
        #expect(manager.extensions.map(\.id) == [id])
    }

    @Test("An App Store copy that cannot be saved is added on the next scan")
    func unsavedAppStoreCopyIsRetried() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let appStore = FakeAppStoreExtensionLocator()
        let source = try #require(ExtensionCatalog.entry(id: self.catalogID)?.appStore)
        try appStore.install(self.makeSource(in: root, version: "6.1.6"), for: source)
        let manager = self.makeManager(in: root, provider: FakeExtensionReleaseProvider(), appStore: appStore)
        let persistenceURL = self.persistenceURL(in: root)
        try FileManager.default.createDirectory(at: persistenceURL, withIntermediateDirectories: true)

        await manager.syncAppStoreCopies()
        #expect(manager.extensions.isEmpty)

        try FileManager.default.removeItem(at: persistenceURL)
        await manager.syncAppStoreCopies()
        #expect(manager.extensions.first?.appStoreSource == source)
    }

    @Test("Each update check reports whether it found an update, even for an extension updated earlier")
    func checkReportsItsOwnResult() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, _) = try await self.installApproved(in: root, provider: provider)
        try await provider.publish(version: "2.0", source: self.makeSource(in: root, version: "2.0"), for: self.catalogID)

        #expect(try await manager.checkForUpdates())
        #expect(try await !manager.checkForUpdates())

        try await provider.publish(version: "3.0", source: self.makeSource(in: root, version: "3.0"), for: self.catalogID)
        #expect(try await manager.checkForUpdates())
        #expect(manager.extensions.first?.version == "3.0")
    }

    @Test("An older release is never installed as an update")
    func olderReleaseIsIgnored() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, _) = try await self.installApproved(in: root, provider: provider, version: "6.1.7")
        try await provider.publish(version: "6.1.6", source: self.makeSource(in: root, version: "6.1.6"), for: self.catalogID)

        try await manager.checkForUpdates()

        #expect(manager.extensions.first?.version == "6.1.7")
        #expect(await provider.downloadCount == 1)
        #expect(ExtensionsManager.isVersion("2026.1127.1828", newerThan: "2026.1126.2000"))
        #expect(ExtensionsManager.isVersion("6.1.10", newerThan: "6.1.9"))
        #expect(!ExtensionsManager.isVersion("6.1.7", newerThan: "6.1.7"))
    }

    @Test("A replacement update that cannot be saved keeps the previous pending update")
    func unsavedReplacementKeepsPendingUpdate() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, _) = try await self.installApproved(in: root, provider: provider)
        try await provider.publish(
            version: "2.0",
            source: self.makeSource(in: root, version: "2.0", permissions: ["storage", "cookies"]),
            for: self.catalogID
        )
        try await manager.checkForUpdates()
        let pending = try #require(manager.extensions.first?.pendingUpdate)
        try await provider.publish(
            version: "3.0",
            source: self.makeSource(in: root, version: "3.0", permissions: ["storage", "cookies"]),
            for: self.catalogID
        )
        let persistenceURL = self.persistenceURL(in: root)
        try FileManager.default.removeItem(at: persistenceURL)
        try FileManager.default.createDirectory(at: persistenceURL, withIntermediateDirectories: false)

        await #expect(throws: (any Error).self) {
            try await manager.checkForUpdates()
        }

        let ext = try #require(manager.extensions.first)
        #expect(ext.pendingUpdate == pending)
        #expect(FileManager.default.fileExists(atPath: self.managedURL(pending.relativePath, in: root).path))
        let managed = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Kaset/ManagedExtensions").path)
        #expect(Set(managed) == [ext.relativePath, pending.relativePath])
    }

    @Test("An update requesting new access waits for review while the current version keeps running")
    func changedAccessUpdateNeedsReview() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, id) = try await self.installApproved(in: root, provider: provider)
        let before = try #require(manager.extensions.first)

        try await provider.publish(
            version: "2.0",
            source: self.makeSource(in: root, version: "2.0", permissions: ["storage", "cookies"]),
            for: self.catalogID
        )
        try await manager.checkForUpdates()

        let pending = try #require(manager.extensions.first)
        #expect(pending.relativePath == before.relativePath)
        #expect(pending.version == "1.0")
        #expect(pending.isEnabled)
        #expect(pending.approvedPermissions == before.approvedPermissions)
        #expect(pending.pendingUpdate?.version == "2.0")
        #expect(manager.resolvedURLs().map(\.url.lastPathComponent) == [before.relativePath])

        let relaunched = self.makeManager(in: root, provider: provider)
        let pendingPath = try #require(relaunched.extensions.first?.pendingUpdate?.relativePath)
        #expect(FileManager.default.fileExists(atPath: self.managedURL(pendingPath, in: root).path))

        let review = try await manager.updatePermissionReview(id: id)
        #expect(review.updateVersion == "2.0")
        #expect(review.permissions.permissions.contains("cookies"))
        try await manager.approveExtension(review)

        let updated = try #require(manager.extensions.first)
        #expect(updated.version == "2.0")
        #expect(updated.relativePath == pendingPath)
        #expect(updated.pendingUpdate == nil)
        #expect(updated.approvedPermissions == review.permissions)
        #expect(manager.allowsLoading(review.permissions, id: id))
    }

    @Test("Approving a review for an update that has since been replaced is refused and changes nothing")
    func supersededUpdateReviewIsRefused() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, id) = try await self.installApproved(in: root, provider: provider)
        let before = try #require(manager.extensions.first)
        try await provider.publish(
            version: "2.0",
            source: self.makeSource(in: root, version: "2.0", permissions: ["storage", "cookies"]),
            for: self.catalogID
        )
        try await manager.checkForUpdates()
        let staleReview = try await manager.updatePermissionReview(id: id)
        try await provider.publish(
            version: "3.0",
            source: self.makeSource(in: root, version: "3.0", permissions: ["storage", "cookies"]),
            for: self.catalogID
        )
        try await manager.checkForUpdates()

        await #expect(throws: ExtensionConsentError.unavailable) {
            try await manager.approveExtension(staleReview)
        }

        let ext = try #require(manager.extensions.first)
        #expect(ext.version == "1.0")
        #expect(ext.relativePath == before.relativePath)
        #expect(ext.approvedPermissions == before.approvedPermissions)
        #expect(ext.pendingUpdate?.version == "3.0")
    }

    @Test("Approving an update whose files changed after review is refused and discards the update")
    func changedUpdateAfterReviewIsRefused() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, id) = try await self.installApproved(in: root, provider: provider)
        let before = try #require(manager.extensions.first)
        try await provider.publish(
            version: "2.0",
            source: self.makeSource(in: root, version: "2.0", permissions: ["storage", "cookies"]),
            for: self.catalogID
        )
        try await manager.checkForUpdates()
        let pending = try #require(manager.extensions.first?.pendingUpdate)
        let review = try await manager.updatePermissionReview(id: id)
        let manifestURL = self.managedURL(pending.relativePath, in: root).appendingPathComponent("manifest.json")
        var manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        manifest["permissions"] = ["storage", "cookies", "tabs"]
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: manifestURL)

        await #expect(throws: ExtensionConsentError.accessChanged) {
            try await manager.approveExtension(review)
        }

        let ext = try #require(manager.extensions.first)
        #expect(ext.version == "1.0")
        #expect(ext.relativePath == before.relativePath)
        #expect(ext.approvedPermissions == before.approvedPermissions)
        #expect(ext.pendingUpdate == nil)
        #expect(!FileManager.default.fileExists(atPath: self.managedURL(pending.relativePath, in: root).path))
        #expect(manager.resolvedURLs().map(\.id) == [id])
    }

    @Test("A pending update whose files are missing is dropped at launch and downloaded again")
    func missingPendingUpdateIsRecovered() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, _) = try await self.installApproved(in: root, provider: provider)
        try await provider.publish(
            version: "2.0",
            source: self.makeSource(in: root, version: "2.0", permissions: ["storage", "cookies"]),
            for: self.catalogID
        )
        try await manager.checkForUpdates()
        let pending = try #require(manager.extensions.first?.pendingUpdate)
        try FileManager.default.removeItem(at: self.managedURL(pending.relativePath, in: root))

        let relaunched = self.makeManager(in: root, provider: provider)
        #expect(relaunched.extensions.first?.pendingUpdate == nil)

        try await relaunched.checkForUpdates()
        #expect(relaunched.extensions.first?.pendingUpdate?.version == "2.0")
    }

    @Test("Removing an extension that cannot be saved fails and keeps its files")
    func unsavedRemovalKeepsExtension() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, id) = try await self.installApproved(in: root, provider: provider)
        let path = try #require(manager.extensions.first?.relativePath)
        let persistenceURL = self.persistenceURL(in: root)
        try FileManager.default.removeItem(at: persistenceURL)
        try FileManager.default.createDirectory(at: persistenceURL, withIntermediateDirectories: false)

        #expect(throws: (any Error).self) {
            try manager.removeExtension(id: id)
        }
        #expect(manager.extensions.map(\.id) == [id])
        #expect(FileManager.default.fileExists(atPath: self.managedURL(path, in: root).path))
    }

    @Test("A disabled extension takes an update with new access and asks for review when turned on")
    func disabledExtensionUpdateClearsApproval() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, id) = try await self.installApproved(in: root, provider: provider)
        manager.disableExtension(id: id)

        try await provider.publish(
            version: "2.0",
            source: self.makeSource(in: root, version: "2.0", permissions: ["storage", "cookies"]),
            for: self.catalogID
        )
        try await manager.checkForUpdates()

        let ext = try #require(manager.extensions.first)
        #expect(ext.version == "2.0")
        #expect(ext.pendingUpdate == nil)
        #expect(ext.approvedPermissions == nil)
        #expect(!manager.updatedThisSession.contains(id))
    }

    @Test("Approving a pending update keeps an extension the user turned off disabled")
    func approvingPendingUpdateKeepsDisabledState() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, id) = try await self.installApproved(in: root, provider: provider)
        try await provider.publish(
            version: "2.0",
            source: self.makeSource(in: root, version: "2.0", permissions: ["storage", "cookies"]),
            for: self.catalogID
        )
        try await manager.checkForUpdates()
        manager.disableExtension(id: id)

        let review = try await manager.updatePermissionReview(id: id)
        try await manager.approveExtension(review)

        let ext = try #require(manager.extensions.first)
        #expect(ext.version == "2.0")
        #expect(ext.approvedPermissions == review.permissions)
        #expect(!ext.isEnabled)
        #expect(!manager.updatedThisSession.contains(id))
    }

    @Test("Removing an extension deletes a pending update copy")
    func removeDeletesPendingUpdate() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, id) = try await self.installApproved(in: root, provider: provider)
        try await provider.publish(
            version: "2.0",
            source: self.makeSource(in: root, version: "2.0", permissions: ["cookies"]),
            for: self.catalogID
        )
        try await manager.checkForUpdates()
        let pendingPath = try #require(manager.extensions.first?.pendingUpdate?.relativePath)

        try manager.removeExtension(id: id)

        #expect(!FileManager.default.fileExists(atPath: self.managedURL(pendingPath, in: root).path))
    }

    @Test("An unreadable extensions list leaves installed copies on disk")
    func corruptListSkipsCleanup() async throws {
        let root = try self.makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = FakeExtensionReleaseProvider()
        let (manager, _) = try await self.installApproved(in: root, provider: provider)
        let path = try #require(manager.extensions.first?.relativePath)
        try Data("not json".utf8).write(to: self.persistenceURL(in: root))

        let relaunched = self.makeManager(in: root, provider: provider)

        #expect(relaunched.extensions.isEmpty)
        #expect(FileManager.default.fileExists(atPath: self.managedURL(path, in: root).path))
    }
}

@Suite(.tags(.service))
struct GitHubExtensionReleaseClientTests {
    @Test("Release selection skips drafts, prereleases, releases without a Safari build or SHA-256 digest, and non-GitHub URLs")
    func selectsLatestCompatibleRelease() throws {
        let json = """
        [
          {"tag_name": "5.0", "draft": true, "prerelease": false, "assets": [
            {"name": "SafariExtension.zip", "browser_download_url": "https://github.com/a/b/5.0.zip", "size": 10}]},
          {"tag_name": "4.0", "draft": false, "prerelease": true, "assets": [
            {"name": "SafariExtension.zip", "browser_download_url": "https://github.com/a/b/4.0.zip", "size": 10}]},
          {"tag_name": "3.0", "draft": false, "prerelease": false, "assets": [
            {"name": "ChromeExtension.zip", "browser_download_url": "https://github.com/a/b/3.0.zip", "size": 10}]},
          {"tag_name": "2.7", "draft": false, "prerelease": false, "assets": [
            {"name": "SafariExtension.zip", "browser_download_url": "https://github.com/a/b/2.7.zip", "size": 10}]},
          {"tag_name": "2.6", "draft": false, "prerelease": false, "assets": [
            {"name": "SafariExtension.zip", "browser_download_url": "https://github.com/a/b/2.6.zip", "size": 10,
             "digest": "md5:ABC123"}]},
          {"tag_name": "2.5", "draft": false, "prerelease": false, "assets": [
            {"name": "SafariExtension.zip", "browser_download_url": "https://example.com/2.5.zip", "size": 10,
             "digest": "sha256:ABC123"}]},
          {"tag_name": "2.0", "draft": false, "prerelease": false, "assets": [
            {"name": "SafariExtension.zip", "browser_download_url": "https://github.com/a/b/2.0.zip", "size": 42,
             "digest": "sha256:ABC123"}]}
        ]
        """
        let release = try GitHubExtensionReleaseClient.latestRelease(in: Data(json.utf8), matching: .exact("SafariExtension.zip"))

        #expect(try release == ExtensionRelease(
            version: "2.0",
            assetURL: #require(URL(string: "https://github.com/a/b/2.0.zip")),
            assetSize: 42,
            sha256: "ABC123"
        ))
    }

    @Test("Archive totals are read from zipinfo's summary line")
    func archiveTotals() {
        let totals = GitHubExtensionReleaseClient.archiveTotals(
            fromZipInfo: "1012 files, 42067104 bytes uncompressed, 8888415 bytes compressed:  78.9%\n"
        )
        #expect(totals?.entries == 1012)
        #expect(totals?.bytes == 42_067_104)
        #expect(GitHubExtensionReleaseClient.archiveTotals(fromZipInfo: "1 file, 12 bytes uncompressed, 12 bytes compressed:  0.0%")?.entries == 1)
        #expect(GitHubExtensionReleaseClient.archiveTotals(fromZipInfo: "Empty zipfile.") == nil)
    }

    @Test("Suffix matching finds the uBlock Origin Lite Safari asset")
    func suffixMatch() {
        let match = ExtensionCatalogEntry.AssetMatch.suffix(".safari.zip")
        #expect(match.matches("uBOLite_2026.1127.1828.safari.zip"))
        #expect(!match.matches("uBOLite_2026.1127.1828.chromium.zip"))
    }

    @Test("SHA-256 verification is case-insensitive and rejects other content")
    func checksum() {
        let data = Data("kaset".utf8)
        let digest = "59447e97991588ad7aef9713fb4e0f32ca7ed0465dd8a9de5887afbd6b04c2d8"
        #expect(GitHubExtensionReleaseClient.matchesSHA256(data, expected: digest))
        #expect(GitHubExtensionReleaseClient.matchesSHA256(data, expected: digest.uppercased()))
        #expect(!GitHubExtensionReleaseClient.matchesSHA256(Data("other".utf8), expected: digest))
    }

    @Test("Extraction finds manifest.json at the archive root or inside a single top-level folder", arguments: [false, true])
    func extractsArchive(keepParent: Bool) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExtensionArchiveTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Extension", isDirectory: true)
        try FileManager.default.createDirectory(at: source.appendingPathComponent("js"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: source.appendingPathComponent("manifest.json"))
        try Data("1".utf8).write(to: source.appendingPathComponent("js/background.js"))

        let archive = root.appendingPathComponent("extension.zip")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k"] + (keepParent ? ["--keepParent"] : []) + [source.path, archive.path]
        try zip.run()
        zip.waitUntilExit()
        #expect(zip.terminationStatus == 0)

        let destination = root.appendingPathComponent("out", isDirectory: true)
        try await GitHubExtensionReleaseClient.extractZip(at: archive, to: destination)
        let extensionRoot = try GitHubExtensionReleaseClient.extensionRoot(in: destination)

        #expect(FileManager.default.fileExists(atPath: extensionRoot.appendingPathComponent("js/background.js").path))
    }

    @Test("An archive containing a symbolic link is rejected")
    func rejectsSymbolicLinks() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExtensionArchiveTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Extension", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: source.appendingPathComponent("manifest.json"))
        try FileManager.default.createSymbolicLink(
            at: source.appendingPathComponent("outside.json"),
            withDestinationURL: root.appendingPathComponent("secret.json")
        )
        let archive = root.appendingPathComponent("extension.zip")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", source.path, archive.path]
        try zip.run()
        zip.waitUntilExit()
        #expect(zip.terminationStatus == 0)

        await #expect(throws: ExtensionReleaseError.invalidArchive) {
            try await GitHubExtensionReleaseClient.extractZip(at: archive, to: root.appendingPathComponent("out"))
        }
    }

    @Test("Every catalog extension with an App Store app links to its App Store page")
    func catalogAppStoreLinks() {
        for entry in ExtensionCatalog.entries where entry.appStore != nil {
            #expect(entry.appStoreURL?.scheme == "macappstore")
            #expect(entry.appStoreURL?.lastPathComponent == entry.appStoreID.map { "id\($0)" })
        }
    }

    @Test("The App Store check rejects unsigned and non-App Store bundles")
    func appStoreSignatureCheck() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppStoreSignatureCheck-\(UUID().uuidString).appex", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Contents/Resources"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(!InstalledAppStoreExtensionLocator.isAppStoreSigned(root, identifier: "app.ajay.sponsor.macos.extension"))
        #expect(!InstalledAppStoreExtensionLocator.isAppStoreSigned(
            URL(fileURLWithPath: "/System/Applications/Calculator.app"),
            identifier: "com.apple.calculator"
        ))
    }

    @Test("A file that is not a zip archive is rejected")
    func rejectsInvalidArchive() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExtensionArchiveTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let archive = root.appendingPathComponent("extension.zip")
        try Data("not a zip".utf8).write(to: archive)

        await #expect(throws: ExtensionReleaseError.invalidArchive) {
            try await GitHubExtensionReleaseClient.extractZip(at: archive, to: root.appendingPathComponent("out"))
        }
    }
}
