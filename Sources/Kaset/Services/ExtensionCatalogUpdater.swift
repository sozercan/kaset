import Foundation
import UserNotifications

@MainActor
@Observable
final class ExtensionCatalogUpdater {
    static let shared = ExtensionCatalogUpdater()
    static let automaticUpdateInterval: Duration = .seconds(24 * 60 * 60)

    private(set) var installingCatalogIDs: Set<String> = []
    private(set) var isCheckingForUpdates = false

    @ObservationIgnored private let manager: ExtensionsManager
    @ObservationIgnored private let releases: any ExtensionReleaseProviding
    @ObservationIgnored private var automaticUpdates: Task<Void, Never>?
    @ObservationIgnored private let logger = DiagnosticsLogger.extensions

    init(manager: ExtensionsManager = .shared, releases: any ExtensionReleaseProviding = GitHubExtensionReleaseClient()) {
        self.manager = manager
        self.releases = releases
    }

    @discardableResult
    func installCatalogExtension(_ entry: ExtensionCatalogEntry) async throws -> String {
        if let existing = self.manager.installedExtension(catalogID: entry.id) {
            return existing.id
        }
        guard !self.installingCatalogIDs.contains(entry.id) else { throw CancellationError() }
        if let url = self.manager.appStore.resourcesURL(for: entry.appStore) {
            return try self.manager.addAppStoreCopy(of: entry, at: url)
        }
        self.installingCatalogIDs.insert(entry.id)
        defer { self.installingCatalogIDs.remove(entry.id) }
        let release = try await self.releases.latestRelease(for: entry)
        let folder = try await self.download(release)
        if let existing = self.manager.installedExtension(catalogID: entry.id) {
            self.manager.store.removeFolder(folder.relativePath)
            return existing.id
        }
        return try self.manager.append(ManagedExtension(name: entry.name, folder: folder, catalogID: entry.id, version: release.version))
    }

    private func download(_ release: ExtensionRelease) async throws -> ExtensionFolder {
        let releases = self.releases
        return try await self.manager.store.makeFolder { try await releases.download(release, to: $0) }
    }

    func syncAppStoreCopies() async {
        let sources = ExtensionCatalog.entries.map(\.appStore)
        let locator = self.manager.appStore
        let found = await Task.detached { locator.resourcesURLs(for: sources) }.value
        self.manager.refreshAppStoreCopies(found, markingUpdates: true)
        guard !self.manager.listIsUnreadable else { return }
        for entry in ExtensionCatalog.entries where self.manager.installedExtension(catalogID: entry.id) == nil {
            guard !self.installingCatalogIDs.contains(entry.id), let url = found[entry.appStore].flatMap(\.self) else { continue }
            do {
                try self.manager.addAppStoreCopy(of: entry, at: url)
            } catch {
                self.logger.error("Failed to add the App Store copy of \(entry.name): \(error.localizedDescription)")
            }
        }
    }

    func startAutomaticUpdates(initialDelay: Duration = .seconds(30)) {
        guard self.automaticUpdates == nil else { return }
        self.automaticUpdates = Task { [weak self] in
            try? await Task.sleep(for: initialDelay)
            while !Task.isCancelled, let self {
                do {
                    try await self.checkForUpdates()
                } catch {
                    self.logger.error("Automatic extension update check failed: \(error.localizedDescription)")
                }
                try? await Task.sleep(for: Self.automaticUpdateInterval)
            }
        }
    }

    @discardableResult
    func checkForUpdates() async throws -> Bool {
        guard !self.isCheckingForUpdates else { return false }
        self.isCheckingForUpdates = true
        defer { self.isCheckingForUpdates = false }
        let before = self.manager.extensions.map { [$0.id, $0.version, $0.pendingUpdate?.version] }
        await self.syncAppStoreCopies()
        var firstError: (any Error)?
        for ext in self.manager.extensions where ext.appStoreSource == nil {
            guard let entry = ext.catalogID.flatMap(ExtensionCatalog.entry(id:)) else { continue }
            do {
                try await self.update(ext.id, from: entry)
            } catch {
                self.logger.error("Failed to update \(entry.name): \(error.localizedDescription)")
                firstError = firstError ?? error
            }
        }
        if let firstError {
            throw firstError
        }
        return self.manager.extensions.map { [$0.id, $0.version, $0.pendingUpdate?.version] } != before
    }

    private func update(_ id: String, from entry: ExtensionCatalogEntry) async throws {
        let release = try await self.releases.latestRelease(for: entry)
        guard let ext = self.manager.installed(id: id),
              release.isNewer(than: ext.version),
              release.isNewer(than: ext.pendingUpdate?.version)
        else { return }
        let folder = try await self.download(release)
        let update = PendingExtensionUpdate(version: release.version, folder: folder)
        let permissions = try? await ExtensionPermissions.read(at: folder.url)
        guard let current = self.manager.installed(id: id), let permissions else {
            self.manager.store.removeFolder(folder.relativePath)
            if permissions == nil {
                throw ExtensionError.invalidArchive
            }
            return
        }
        let appliesNow = !current.isEnabled || current.approvedPermissions.map { $0 == permissions } ?? true
        do {
            try self.manager.commit(id) { ext in
                guard appliesNow else {
                    ext.pendingUpdate = update
                    return
                }
                ext.apply(update)
                ext.approvedPermissions = ext.approvedPermissions == permissions ? permissions : nil
            }
        } catch {
            self.manager.store.removeFolder(folder.relativePath)
            throw error
        }
        current.pendingUpdate.map { self.manager.store.removeFolder($0.relativePath) }
        if !appliesNow {
            self.notifyUpdateNeedsReview(name: current.name)
        } else if current.isEnabled {
            self.manager.noteUpdated(id)
        }
    }

    private func notifyUpdateNeedsReview(name: String) {
        guard Bundle.main.bundleIdentifier != nil, !UITestConfig.isRunningUnitTests else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Extension Update Needs Review")
        content.body = String(localized: "\(name) wants different access. Open Settings › Extensions to review the update.")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "extension-update-\(name)", content: content, trigger: nil))
    }
}
