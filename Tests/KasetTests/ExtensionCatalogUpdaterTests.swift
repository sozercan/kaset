import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
final class ExtensionCatalogUpdaterTests {
    private let fixture = ExtensionFixture()

    deinit {
        self.fixture.cleanUp()
    }

    @Test("Installing a catalog extension records its catalog name and version, waits for review, and installs once")
    func installRecordsCatalogMetadata() async throws {
        try await self.fixture.publish("6.1.7")
        let manager = self.fixture.manager()
        let updater = self.fixture.updater(manager)
        let id = try await updater.installCatalogExtension(self.fixture.entry)
        #expect(try await updater.installCatalogExtension(self.fixture.entry) == id)

        let ext = try #require(manager.extensions.first)
        #expect(manager.extensions.count == 1)
        #expect([ext.name, ext.catalogID, ext.version] == ["SponsorBlock", ExtensionCatalog.sponsorBlockID, "6.1.7"])
        #expect(ext.approval == .needsReview)
        #expect(self.fixture.exists(self.fixture.folder(ext.folders[0]).appending(path: "manifest.json")))
        #expect(await self.fixture.releases.downloadCount == 1)
    }

    @Test("An install that cannot be saved leaves nothing behind and can be retried")
    func unsavedInstallRollsBack() async throws {
        try await self.fixture.publish("1.0")
        let manager = self.fixture.manager()
        let updater = self.fixture.updater(manager)
        try self.fixture.breakSaving()
        await #expect(throws: (any Error).self) { try await updater.installCatalogExtension(self.fixture.entry) }
        #expect(manager.extensions.isEmpty)
        #expect(self.fixture.managedFolders().isEmpty)

        try self.fixture.restoreSaving()
        let id = try await updater.installCatalogExtension(self.fixture.entry)
        #expect(manager.extensions.map(\.id) == [id])
    }

    @Test("An installed App Store copy is used in place of a GitHub download and removing it deletes no files")
    func installPrefersAppStoreCopy() async throws {
        try await self.fixture.publish("6.1.7")
        let app = try await self.fixture.installAppStoreCopy()
        let resources = try #require(app.resources)
        let ext = try #require(app.manager.extensions.first)
        #expect(ext.appStoreSource == self.fixture.entry.appStore)
        #expect(ext.version == "6.1.6" && ext.isEnabled)
        #expect(app.manager.resolvedURLs().map(\.url) == [resources])
        #expect(await self.fixture.releases.downloadCount == 0)
        #expect(!self.fixture.exists(self.fixture.root.appending(path: "Kaset/ManagedExtensions")))

        let uBlock = try #require(ExtensionCatalog.entry(id: ExtensionCatalog.uBlockOriginLiteID))
        try await self.fixture.releases.publish("1.0", source: self.fixture.source(), for: uBlock.id)
        let gitHubID = try await app.updater.installCatalogExtension(uBlock)
        try app.manager.removeExtension(id: app.id)
        #expect(app.manager.extensions.map(\.id) == [gitHubID])
        #expect(self.fixture.exists(resources.appending(path: "manifest.json")))
        #expect(self.fixture.managedFolders().count == 1)
    }

    @Test("App Store copies are added turned off, once, and retried after a failed save")
    func syncAddsAppStoreCopies() async throws {
        let resources = try self.fixture.source(version: "6.1.6")
        self.fixture.appStore.install(resources, for: self.fixture.entry.appStore)
        let manager = self.fixture.manager()
        let updater = self.fixture.updater(manager)
        try self.fixture.breakSaving()
        await updater.syncAppStoreCopies()
        #expect(manager.extensions.isEmpty)

        try self.fixture.restoreSaving()
        await updater.syncAppStoreCopies()
        await updater.syncAppStoreCopies()
        let ext = try #require(manager.extensions.first)
        #expect(manager.extensions.count == 1)
        #expect(ext.appStoreSource == self.fixture.entry.appStore && ext.version == "6.1.6")
        #expect(!ext.isEnabled && manager.resolvedURLs().isEmpty)
        #expect(await self.fixture.releases.downloadCount == 0)

        let lookups = self.fixture.appStore.lookupCount
        #expect(self.fixture.manager().extensions.count == 1)
        #expect(self.fixture.appStore.lookupCount == lookups)

        try await manager.approveExtension(manager.permissionReview(id: ext.id))
        #expect(manager.resolvedURLs().map(\.url) == [resources])
    }

    @Test("App Store discovery leaves an existing GitHub install and an unreadable list alone")
    func syncLeavesExistingStateAlone() async throws {
        let app = try await self.fixture.installApproved()
        try self.fixture.appStore.install(self.fixture.source(version: "6.1.6"), for: self.fixture.entry.appStore)
        let relaunched = self.fixture.manager()
        await self.fixture.updater(relaunched).syncAppStoreCopies()
        #expect(relaunched.extensions.map(\.id) == [app.id])
        #expect(relaunched.extensions.first?.appStoreSource == nil)

        try Data("{ not valid json".utf8).write(to: self.fixture.listURL)
        let unreadable = self.fixture.manager()
        await self.fixture.updater(unreadable).syncAppStoreCopies()
        #expect(unreadable.extensions.isEmpty)
        #expect(try String(contentsOf: self.fixture.listURL, encoding: .utf8) == "{ not valid json")
        #expect(self.fixture.managedFolders().count == 1)
    }

    @Test("App Store copies are not downloaded, and their new version is picked up by checks and relaunches")
    func appStoreUpdatesComeFromTheAppStore() async throws {
        let app = try await self.fixture.installAppStoreCopy()
        let resources = try #require(app.resources)
        try await self.fixture.publish("9.0")
        try self.fixture.editManifest(in: resources) { $0["version"] = "6.1.7" }

        let relaunched = self.fixture.manager()
        #expect(relaunched.extensions.first?.version == "6.1.7")
        #expect(relaunched.updatedThisSession.isEmpty)

        try await app.updater.checkForUpdates()
        let ext = try #require(app.manager.extensions.first)
        #expect(ext.version == "6.1.7" && ext.pendingUpdate == nil && ext.approval != .needsReview)
        #expect(app.manager.updatedThisSession == [app.id])
        #expect(await self.fixture.releases.downloadCount == 0)
    }

    @Test("An App Store update that changes access asks for a review instead of only turning off")
    func appStoreAccessChangeNeedsReview() async throws {
        let app = try await self.fixture.installAppStoreCopy()
        let resources = try #require(app.resources)
        #expect(app.manager.installed(id: app.id)?.approval.title == "Enabled")
        app.manager.disableExtension(id: app.id)
        #expect(app.manager.installed(id: app.id)?.approval.title == "Disabled")
        try await app.manager.approveExtension(app.manager.permissionReview(id: app.id))
        try self.fixture.editManifest(in: resources) { $0["permissions"] = ["storage", "cookies"] }

        let relaunched = self.fixture.manager()
        let changed = try await relaunched.permissionReview(id: app.id)
        #expect(!relaunched.allowsLoading(changed.permissions, id: app.id))
        #expect(relaunched.installed(id: app.id)?.approval.title == "Review Required")
        #expect(self.fixture.manager().installed(id: app.id)?.approval == .needsReview)

        try await relaunched.approveExtension(changed)
        #expect(relaunched.installed(id: app.id)?.approval == .approved(changed.permissions, enabled: true))
    }

    @Test("A deleted App Store app is reported and not loaded, and the entry is kept")
    func missingAppStoreAppIsReported() async throws {
        let app = try await self.fixture.installAppStoreCopy()
        self.fixture.appStore.install(nil, for: self.fixture.entry.appStore)
        let relaunched = self.fixture.manager()
        let ext = try #require(relaunched.installed(id: app.id))
        #expect(relaunched.isAppStoreAppMissing(ext))
        #expect(relaunched.resolvedURLs().isEmpty)
        await #expect(throws: ExtensionError.unavailable) { try await relaunched.permissionReview(id: app.id) }
    }

    @Test("An update with unchanged access applies, keeps approval, and removes the old copy on the next launch")
    func compatibleUpdateApplies() async throws {
        let app = try await self.fixture.installApproved()
        let oldPath = try #require(app.manager.extensions.first?.folders.first)
        try await self.fixture.publish("1.1")
        #expect(try await app.updater.checkForUpdates())

        let ext = try #require(app.manager.extensions.first)
        #expect(ext.version == "1.1" && ext.folders[0] != oldPath && ext.isEnabled && ext.approval != .needsReview && ext.pendingUpdate == nil)
        #expect(app.manager.updatedThisSession == [app.id])
        #expect(self.fixture.exists(self.fixture.folder(oldPath)))
        #expect(self.fixture.manager().resolvedURLs().map(\.url.lastPathComponent) == [ext.folders[0]])
        #expect(!self.fixture.exists(self.fixture.folder(oldPath)))
    }

    @Test("Checks report their own result and never install the same or an older version")
    func checkResults() async throws {
        let app = try await self.fixture.installApproved("6.1.7")
        #expect(try await !app.updater.checkForUpdates())
        try await self.fixture.publish("6.1.6")
        #expect(try await !app.updater.checkForUpdates())
        #expect(await self.fixture.releases.downloadCount == 1)

        try await self.fixture.publish("6.1.10")
        #expect(try await app.updater.checkForUpdates())
        #expect(try await !app.updater.checkForUpdates())
        #expect(app.manager.extensions.first?.version == "6.1.10")
        #expect(ExtensionRelease(version: "2026.1127.1828", assetURL: self.fixture.root, assetSize: 0, sha256: "").isNewer(than: "2026.1126.2000"))
    }

    @Test("An update requesting new access waits for review while the current version keeps running")
    func changedAccessUpdateNeedsReview() async throws {
        let app = try await self.fixture.installApproved()
        let before = try #require(app.manager.extensions.first)
        try await self.fixture.publish("2.0", permissions: ["storage", "cookies"])
        try await app.updater.checkForUpdates()

        let waiting = try #require(app.manager.extensions.first)
        #expect(waiting.folders[0] == before.folders[0] && waiting.version == "1.0" && waiting.isEnabled)
        #expect(waiting.approval == before.approval)
        let pendingPath = try #require(waiting.pendingUpdate?.relativePath)
        #expect(self.fixture.manager().extensions.first?.pendingUpdate?.relativePath == pendingPath)
        #expect(self.fixture.exists(self.fixture.folder(pendingPath)))

        let review = try await app.manager.updatePermissionReview(id: app.id)
        #expect(review.updateVersion == "2.0" && review.permissions.permissions.contains("cookies"))
        try await app.manager.approveExtension(review)
        let updated = try #require(app.manager.extensions.first)
        #expect(updated.version == "2.0" && updated.folders[0] == pendingPath && updated.pendingUpdate == nil)
        #expect(app.manager.allowsLoading(review.permissions, id: app.id))
    }

    @Test("A superseded update review is refused and a replacement that cannot be saved keeps the previous update")
    func supersededAndUnsavedUpdates() async throws {
        let app = try await self.fixture.installApproved()
        let before = try #require(app.manager.extensions.first)
        try await self.fixture.publish("2.0", permissions: ["storage", "cookies"])
        try await app.updater.checkForUpdates()
        let staleReview = try await app.manager.updatePermissionReview(id: app.id)
        try await self.fixture.publish("3.0", permissions: ["storage", "cookies"])
        try await app.updater.checkForUpdates()

        await #expect(throws: ExtensionError.unavailable) { try await app.manager.approveExtension(staleReview) }
        let pending = try #require(app.manager.extensions.first?.pendingUpdate)
        #expect(app.manager.extensions.first?.folders.first == before.folders[0] && pending.version == "3.0")

        try await self.fixture.publish("4.0", permissions: ["storage", "cookies"])
        try self.fixture.breakSaving()
        await #expect(throws: (any Error).self) { try await app.updater.checkForUpdates() }
        #expect(app.manager.extensions.first?.pendingUpdate == pending)
        #expect(self.fixture.managedFolders() == [before.folders[0], pending.relativePath])
    }

    @Test("Approving an update whose files changed after review is refused and discards the update")
    func changedUpdateAfterReviewIsRefused() async throws {
        let app = try await self.fixture.installApproved()
        let before = try #require(app.manager.extensions.first)
        try await self.fixture.publish("2.0", permissions: ["storage", "cookies"])
        try await app.updater.checkForUpdates()
        let pending = try #require(app.manager.extensions.first?.pendingUpdate)
        let review = try await app.manager.updatePermissionReview(id: app.id)
        try self.fixture.editManifest(in: self.fixture.folder(pending.relativePath)) { $0["permissions"] = ["storage", "cookies", "tabs"] }

        await #expect(throws: ExtensionError.accessChanged) { try await app.manager.approveExtension(review) }
        #expect(app.manager.extensions == [before])
        #expect(!self.fixture.exists(self.fixture.folder(pending.relativePath)))
        #expect(app.manager.resolvedURLs().map(\.id) == [app.id])
    }

    @Test("A pending update whose files are missing is dropped at launch and downloaded again")
    func missingPendingUpdateIsRecovered() async throws {
        let app = try await self.fixture.installApproved()
        try await self.fixture.publish("2.0", permissions: ["storage", "cookies"])
        try await app.updater.checkForUpdates()
        let pending = try #require(app.manager.extensions.first?.pendingUpdate)
        try FileManager.default.removeItem(at: self.fixture.folder(pending.relativePath))

        let relaunched = self.fixture.manager()
        #expect(relaunched.extensions.first?.pendingUpdate == nil)
        try await self.fixture.updater(relaunched).checkForUpdates()
        #expect(relaunched.extensions.first?.pendingUpdate?.version == "2.0")
    }

    @Test("A disabled extension takes an update with new access, and approving a pending update keeps it disabled")
    func disabledExtensionUpdates() async throws {
        let app = try await self.fixture.installApproved()
        try await self.fixture.publish("2.0", permissions: ["storage", "cookies"])
        try await app.updater.checkForUpdates()
        app.manager.disableExtension(id: app.id)
        let review = try await app.manager.updatePermissionReview(id: app.id)
        try await app.manager.approveExtension(review)
        #expect(app.manager.extensions.first?.version == "2.0")
        #expect(app.manager.extensions.first?.approval == .approved(review.permissions, enabled: false))

        try await self.fixture.publish("3.0", permissions: ["storage", "cookies", "tabs"])
        try await app.updater.checkForUpdates()
        let ext = try #require(app.manager.extensions.first)
        #expect(ext.version == "3.0" && ext.pendingUpdate == nil && ext.approval == .needsReview)
        #expect(app.manager.updatedThisSession.isEmpty)
    }

    @Test("Removing an extension deletes its pending update, and an unreadable list leaves copies on disk")
    func removalAndUnreadableList() async throws {
        let app = try await self.fixture.installApproved()
        try await self.fixture.publish("2.0", permissions: ["cookies"])
        try await app.updater.checkForUpdates()
        let path = try #require(app.manager.extensions.first?.folders.first)
        try Data("not json".utf8).write(to: self.fixture.listURL)
        #expect(self.fixture.manager().extensions.isEmpty)
        #expect(self.fixture.managedFolders().count == 2)

        try app.manager.removeExtension(id: app.id)
        #expect(self.fixture.managedFolders().isEmpty)
        #expect(!self.fixture.exists(self.fixture.folder(path)))
    }
}
