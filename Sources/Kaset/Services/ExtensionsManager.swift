import Foundation
import os
import UserNotifications
import WebKit

struct PendingExtensionUpdate: Codable, Equatable {
    var version: String

    var relativePath: String

    var optionsPath: String?

    var popupPath: String?
}

struct ManagedExtension: Codable, Identifiable, Equatable {
    let id: String

    var name: String

    var isEnabled: Bool

    var relativePath: String

    var optionsPath: String?

    var popupPath: String?

    var localBookmark: Data?

    var approvedPermissions: ExtensionPermissions?

    var catalogID: String?

    var version: String?

    var pendingUpdate: PendingExtensionUpdate?

    var appStoreSource: AppStoreExtensionSource?

    init(id: String = UUID().uuidString,
         name: String,
         isEnabled: Bool,
         relativePath: String,
         optionsPath: String? = nil,
         popupPath: String? = nil,
         localBookmark: Data? = nil,
         approvedPermissions: ExtensionPermissions? = nil,
         catalogID: String? = nil,
         version: String? = nil,
         pendingUpdate: PendingExtensionUpdate? = nil,
         appStoreSource: AppStoreExtensionSource? = nil)
    {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.relativePath = relativePath
        self.optionsPath = optionsPath
        self.popupPath = popupPath
        self.localBookmark = localBookmark
        self.approvedPermissions = approvedPermissions
        self.catalogID = catalogID
        self.version = version
        self.pendingUpdate = pendingUpdate
        self.appStoreSource = appStoreSource
    }
}

private struct ExtensionManifestInfo {
    let name: String
    let version: String?
    let optionsPath: String?
    let popupPath: String?
}

private struct ImportedExtensionFiles {
    let relativePath: String
    let manifestName: String
    let optionsPath: String?
    let popupPath: String?
}

@MainActor
@Observable
final class ExtensionsManager {
    static let shared = ExtensionsManager()

    static let automaticUpdateInterval: Duration = .seconds(24 * 60 * 60)

    private let logger = DiagnosticsLogger.extensions
    private let persistenceURL: URL?
    private let releaseProvider: any ExtensionReleaseProviding
    private let appStoreLocator: any AppStoreExtensionLocating

    private(set) var extensions: [ManagedExtension] = []

    private(set) var updatedThisSession: Set<String> = []

    private(set) var installingCatalogIDs: Set<String> = []

    private(set) var isCheckingForUpdates = false

    private(set) var unavailableAppStoreIDs: Set<String> = []

    @ObservationIgnored private var appStoreResources: [AppStoreExtensionSource: URL] = [:]

    @ObservationIgnored private var hasUnreadableList = false

    @ObservationIgnored private var automaticUpdateTask: Task<Void, Never>?

    private static var defaultPersistenceURL: URL? {
        guard let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else { return nil }
        return appSupport
            .appendingPathComponent("Kaset", isDirectory: true)
            .appendingPathComponent("extensions.json")
    }

    private var managedExtensionsDirectoryURL: URL? {
        self.persistenceURL?
            .deletingLastPathComponent()
            .appendingPathComponent("ManagedExtensions", isDirectory: true)
    }

    init(
        persistenceURL: URL? = ExtensionsManager.defaultPersistenceURL,
        releaseProvider: any ExtensionReleaseProviding = GitHubExtensionReleaseClient(),
        appStoreLocator: any AppStoreExtensionLocating = InstalledAppStoreExtensionLocator()
    ) {
        self.persistenceURL = persistenceURL
        self.releaseProvider = releaseProvider
        self.appStoreLocator = appStoreLocator
        let loaded = Self.load(from: persistenceURL)
        self.extensions = loaded ?? []
        self.hasUnreadableList = loaded == nil && persistenceURL.map { FileManager.default.fileExists(atPath: $0.path) } == true
        for index in self.extensions.indices where self.extensions[index].approvedPermissions == nil {
            self.extensions[index].isEnabled = false
        }
        for index in self.extensions.indices {
            guard let pending = self.extensions[index].pendingUpdate,
                  let url = self.managedURL(for: pending.relativePath),
                  !FileManager.default.fileExists(atPath: url.path)
            else { continue }
            self.extensions[index].pendingUpdate = nil
        }
        if let loaded, self.extensions != loaded {
            self.save()
        }
        if loaded != nil {
            self.removeUnreferencedExtensionDirectories()
        }
        let enabledSources = self.extensions.filter(\.isEnabled).compactMap(\.appStoreSource)
        self.applyAppStoreCopies(
            appStoreLocator.resourcesURLs(for: enabledSources),
            checked: Set(enabledSources),
            markingUpdates: false
        )
    }

    private static func load(from persistenceURL: URL?) -> [ManagedExtension]? {
        guard let url = persistenceURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([ManagedExtension].self, from: data)
        else {
            return nil
        }
        return decoded
    }

    private func removeUnreferencedExtensionDirectories() {
        guard let directory = self.managedExtensionsDirectoryURL,
              let children = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        let referenced = Set(self.extensions.flatMap { [$0.relativePath, $0.pendingUpdate?.relativePath].compactMap(\.self) })
        for child in children where !referenced.contains(child.lastPathComponent) {
            try? FileManager.default.removeItem(at: child)
        }
    }

    private func save() {
        do {
            try self.persist()
        } catch {
            self.logger.error("Failed to save extensions list: \(error.localizedDescription)")
        }
    }

    private func persist() throws {
        guard let url = self.persistenceURL else { return }
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(self.extensions)
        try data.write(to: url, options: .atomic)
        self.hasUnreadableList = false
    }

    func resolvedURLs() -> [(id: String, url: URL)] {
        var result: [(id: String, url: URL)] = []

        for ext in self.extensions where ext.isEnabled && ext.approvedPermissions != nil {
            if let resource = self.resolvedResource(for: ext) {
                result.append((id: ext.id, url: resource.url))
            }
        }

        return result
    }

    private func resolvedResource(for ext: ManagedExtension) -> (url: URL, accessingScope: Bool)? {
        if let source = ext.appStoreSource {
            if let url = self.appStoreResources[source] {
                return (url, false)
            }
            let url = self.appStoreLocator.resourcesURL(for: source)
            self.appStoreResources[source] = url
            return url.map { ($0, false) }
        }
        guard let base = self.managedExtensionsDirectoryURL else { return nil }
        if let bookmarkData = ext.localBookmark {
            var isStale = false
            if let resolved = try? URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale),
               resolved.startAccessingSecurityScopedResource()
            {
                return (resolved, true)
            }
        }
        let url = base.appendingPathComponent(ext.relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? (url, false) : nil
    }

    func permissionReview(id: String) async throws -> ExtensionPermissionReview {
        guard let ext = self.extensions.first(where: { $0.id == id }),
              let resource = self.resolvedResource(for: ext)
        else { throw ExtensionConsentError.unavailable }
        defer {
            if resource.accessingScope {
                resource.url.stopAccessingSecurityScopedResource()
            }
        }
        let webExtension = try await WKWebExtension(resourceBaseURL: resource.url)
        return ExtensionPermissionReview(id: ext.id, name: ext.name, permissions: ExtensionPermissions(webExtension: webExtension))
    }

    func updatePermissionReview(id: String) async throws -> ExtensionPermissionReview {
        guard let ext = self.extensions.first(where: { $0.id == id }),
              let pending = ext.pendingUpdate,
              let url = self.managedURL(for: pending.relativePath)
        else { throw ExtensionConsentError.unavailable }
        return try await ExtensionPermissionReview(
            id: ext.id,
            name: ext.name,
            permissions: Self.permissions(at: url),
            updateVersion: pending.version
        )
    }

    func approveExtension(_ review: ExtensionPermissionReview) async throws {
        if review.updateVersion != nil {
            try await self.approveUpdate(review)
            return
        }
        let currentReview = try await self.permissionReview(id: review.id)
        guard currentReview.permissions == review.permissions else {
            self.invalidateApproval(id: review.id)
            throw ExtensionConsentError.accessChanged
        }
        guard let index = self.extensions.firstIndex(where: { $0.id == review.id }) else {
            throw ExtensionConsentError.unavailable
        }
        let previous = self.extensions[index]
        self.extensions[index].approvedPermissions = review.permissions
        self.extensions[index].isEnabled = true
        do {
            try self.persist()
        } catch {
            self.extensions[index] = previous
            self.logger.error("Failed to save extension approval: \(error.localizedDescription)")
            throw error
        }
    }

    private func approveUpdate(_ review: ExtensionPermissionReview) async throws {
        let currentReview = try await self.updatePermissionReview(id: review.id)
        guard let index = self.extensions.firstIndex(where: { $0.id == review.id }),
              let pending = self.extensions[index].pendingUpdate,
              pending.version == review.updateVersion
        else { throw ExtensionConsentError.unavailable }
        guard currentReview.permissions == review.permissions else {
            self.discardPendingUpdate(id: review.id)
            throw ExtensionConsentError.accessChanged
        }
        let previous = self.extensions[index]
        self.applyUpdate(pending, at: index)
        self.extensions[index].approvedPermissions = review.permissions
        do {
            try self.persist()
        } catch {
            self.extensions[index] = previous
            self.logger.error("Failed to save extension update approval: \(error.localizedDescription)")
            throw error
        }
        if self.extensions[index].isEnabled {
            self.updatedThisSession.insert(review.id)
        }
    }

    func allowsLoading(_ permissions: ExtensionPermissions, id: String) -> Bool {
        guard let ext = self.extensions.first(where: { $0.id == id }), ext.isEnabled else { return false }
        guard ext.approvedPermissions == permissions else {
            self.invalidateApproval(id: id)
            return false
        }
        return true
    }

    private func invalidateApproval(id: String) {
        guard let index = self.extensions.firstIndex(where: { $0.id == id }) else { return }
        self.extensions[index].approvedPermissions = nil
        self.extensions[index].isEnabled = false
        self.save()
    }

    func stopAllAccess() {}

    @discardableResult
    func addExtension(at url: URL) throws -> String {
        let files = try self.importFiles(from: url)
        let name = files.manifestName.hasPrefix("__MSG_") ? url.lastPathComponent : files.manifestName
        return try self.appendExtension(files: files, name: name, catalogID: nil, version: nil)
    }

    private func appendExtension(files: ImportedExtensionFiles, name: String, catalogID: String?, version: String?) throws -> String {
        let entry = ManagedExtension(
            id: files.relativePath,
            name: name,
            isEnabled: false,
            relativePath: files.relativePath,
            optionsPath: files.optionsPath,
            popupPath: files.popupPath,
            localBookmark: self.bookmark(for: files.relativePath),
            catalogID: catalogID,
            version: version
        )
        try self.appendPersisted(entry)
        self.logger.info("Successfully installed extension: \(name)")
        return entry.id
    }

    private func importFiles(from url: URL) throws -> ImportedExtensionFiles {
        let manifestURL = url.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw NSError(domain: "ExtensionsManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "manifest.json not found in the selected folder."])
        }

        let accessingSource = url.startAccessingSecurityScopedResource()
        defer {
            if accessingSource {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let info = try Self.manifestInfo(at: url)
        self.logger.info("Manifest Analysis: Name=\(info.name), Options=\(info.optionsPath ?? "none"), Popup=\(info.popupPath ?? "none")")

        guard let extensionsDir = self.managedExtensionsDirectoryURL else {
            throw NSError(domain: "ExtensionsManager", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not determine the extensions storage location."])
        }
        try FileManager.default.createDirectory(at: extensionsDir, withIntermediateDirectories: true)

        let relativePath = UUID().uuidString
        let destURL = extensionsDir.appendingPathComponent(relativePath, isDirectory: true)

        try FileManager.default.copyItem(at: url, to: destURL)

        return ImportedExtensionFiles(
            relativePath: relativePath,
            manifestName: info.name,
            optionsPath: info.optionsPath,
            popupPath: info.popupPath
        )
    }

    private static func manifestInfo(at url: URL) throws -> ExtensionManifestInfo {
        guard let data = try? Data(contentsOf: url.appendingPathComponent("manifest.json")),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw NSError(domain: "ExtensionsManager", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not read or parse manifest.json."])
        }
        let optionsPath: String? = if let optionsUI = manifest["options_ui"] as? [String: Any] {
            optionsUI["page"] as? String
        } else {
            manifest["options_page"] as? String
        }
        let action = (manifest["action"] as? [String: Any]) ?? (manifest["browser_action"] as? [String: Any])
        return ExtensionManifestInfo(
            name: (manifest["name"] as? String) ?? url.lastPathComponent,
            version: manifest["version"] as? String,
            optionsPath: optionsPath,
            popupPath: action?["default_popup"] as? String
        )
    }

    private func managedURL(for relativePath: String) -> URL? {
        self.managedExtensionsDirectoryURL?.appendingPathComponent(relativePath, isDirectory: true)
    }

    private func bookmark(for relativePath: String) -> Data? {
        try? self.managedURL(for: relativePath)?
            .bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private func removeManagedDirectory(_ relativePath: String) {
        guard !relativePath.isEmpty, let url = self.managedURL(for: relativePath) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private static func permissions(at url: URL) async throws -> ExtensionPermissions {
        let webExtension = try await WKWebExtension(resourceBaseURL: url)
        return ExtensionPermissions(webExtension: webExtension)
    }

    func installedExtension(catalogID: String) -> ManagedExtension? {
        self.extensions.first { $0.catalogID == catalogID }
    }

    @discardableResult
    func installCatalogExtension(_ entry: ExtensionCatalogEntry) async throws -> String {
        if let existing = self.installedExtension(catalogID: entry.id) {
            return existing.id
        }
        guard !self.installingCatalogIDs.contains(entry.id) else { throw CancellationError() }
        if let source = entry.appStore, let resourcesURL = self.appStoreLocator.resourcesURL(for: source) {
            return try self.appendAppStoreCopy(of: entry, source: source, at: resourcesURL)
        }
        self.installingCatalogIDs.insert(entry.id)
        defer { self.installingCatalogIDs.remove(entry.id) }

        let release = try await self.releaseProvider.latestRelease(for: entry)
        let downloaded = try await self.releaseProvider.download(release)
        defer { try? FileManager.default.removeItem(at: downloaded.workDirectory) }
        let files = try self.importFiles(from: downloaded.extensionDirectory)
        if let existing = self.installedExtension(catalogID: entry.id) {
            self.removeManagedDirectory(files.relativePath)
            return existing.id
        }
        return try self.appendExtension(files: files, name: entry.name, catalogID: entry.id, version: release.version)
    }

    func syncAppStoreCopies() async {
        let sources = ExtensionCatalog.entries.compactMap(\.appStore)
        let locator = self.appStoreLocator
        let found = await Task.detached { locator.resourcesURLs(for: sources) }.value
        self.applyAppStoreCopies(found, checked: Set(sources), markingUpdates: true)
        guard !self.hasUnreadableList else { return }
        for entry in ExtensionCatalog.entries
            where self.installedExtension(catalogID: entry.id) == nil && !self.installingCatalogIDs.contains(entry.id)
        {
            guard let source = entry.appStore, let resourcesURL = found[source] else { continue }
            do {
                try self.appendAppStoreCopy(of: entry, source: source, at: resourcesURL)
            } catch {
                self.logger.error("Failed to add the App Store copy of \(entry.name): \(error.localizedDescription)")
            }
        }
    }

    @discardableResult
    private func appendAppStoreCopy(
        of entry: ExtensionCatalogEntry,
        source: AppStoreExtensionSource,
        at resourcesURL: URL
    ) throws -> String {
        let info = try Self.manifestInfo(at: resourcesURL)
        let ext = ManagedExtension(
            name: entry.name,
            isEnabled: false,
            relativePath: "",
            optionsPath: info.optionsPath,
            popupPath: info.popupPath,
            catalogID: entry.id,
            version: info.version,
            appStoreSource: source
        )
        try self.appendPersisted(ext)
        self.appStoreResources[source] = resourcesURL
        self.logger.info("Added the App Store copy of \(entry.name)")
        return ext.id
    }

    private func appendPersisted(_ ext: ManagedExtension) throws {
        self.extensions.append(ext)
        do {
            try self.persist()
        } catch {
            self.extensions.removeAll { $0.id == ext.id }
            self.removeManagedDirectory(ext.relativePath)
            self.logger.error("Failed to save the extensions list: \(error.localizedDescription)")
            throw error
        }
    }

    private func applyAppStoreCopies(
        _ found: [AppStoreExtensionSource: URL],
        checked: Set<AppStoreExtensionSource>,
        markingUpdates: Bool
    ) {
        var changed = false
        for source in checked {
            self.appStoreResources[source] = found[source]
        }
        for index in self.extensions.indices {
            guard let source = self.extensions[index].appStoreSource, checked.contains(source) else { continue }
            let id = self.extensions[index].id
            guard let resourcesURL = found[source],
                  let info = try? Self.manifestInfo(at: resourcesURL)
            else {
                self.unavailableAppStoreIDs.insert(id)
                continue
            }
            self.unavailableAppStoreIDs.remove(id)
            guard self.extensions[index].version != info.version
                || self.extensions[index].optionsPath != info.optionsPath
                || self.extensions[index].popupPath != info.popupPath
            else { continue }
            if markingUpdates, self.extensions[index].isEnabled, self.extensions[index].version != info.version {
                self.updatedThisSession.insert(id)
            }
            self.extensions[index].version = info.version
            self.extensions[index].optionsPath = info.optionsPath
            self.extensions[index].popupPath = info.popupPath
            changed = true
        }
        if changed {
            self.save()
        }
    }

    func startAutomaticUpdates(initialDelay: Duration = .seconds(30)) {
        guard self.automaticUpdateTask == nil else { return }
        self.automaticUpdateTask = Task { [weak self] in
            try? await Task.sleep(for: initialDelay)
            while !Task.isCancelled {
                guard let self else { return }
                await self.checkForUpdatesIgnoringErrors()
                try? await Task.sleep(for: Self.automaticUpdateInterval)
            }
        }
    }

    private func checkForUpdatesIgnoringErrors() async {
        do {
            try await self.checkForUpdates()
        } catch {
            self.logger.error("Automatic extension update check failed: \(error.localizedDescription)")
        }
    }

    @discardableResult
    func checkForUpdates() async throws -> Bool {
        guard !self.isCheckingForUpdates else { return false }
        self.isCheckingForUpdates = true
        defer { self.isCheckingForUpdates = false }

        let versionsBefore = self.installedVersions
        await self.syncAppStoreCopies()
        var firstError: (any Error)?
        let candidates = self.extensions.compactMap { ext -> (id: String, entry: ExtensionCatalogEntry)? in
            guard ext.appStoreSource == nil,
                  let catalogID = ext.catalogID, let entry = ExtensionCatalog.entry(id: catalogID) else { return nil }
            return (ext.id, entry)
        }
        for candidate in candidates {
            do {
                try await self.updateExtension(id: candidate.id, entry: candidate.entry)
            } catch {
                self.logger.error("Failed to update \(candidate.entry.name): \(error.localizedDescription)")
                firstError = firstError ?? error
            }
        }
        if let firstError {
            throw firstError
        }
        return self.installedVersions != versionsBefore
    }

    private var installedVersions: [String: String] {
        Dictionary(
            self.extensions.map { ($0.id, "\($0.version ?? "")|\($0.pendingUpdate?.version ?? "")") },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func updateExtension(id: String, entry: ExtensionCatalogEntry) async throws {
        let release = try await self.releaseProvider.latestRelease(for: entry)
        guard let ext = self.extensions.first(where: { $0.id == id }),
              Self.isVersion(release.version, newerThan: ext.version),
              Self.isVersion(release.version, newerThan: ext.pendingUpdate?.version)
        else { return }

        let downloaded = try await self.releaseProvider.download(release)
        defer { try? FileManager.default.removeItem(at: downloaded.workDirectory) }
        let files = try self.importFiles(from: downloaded.extensionDirectory)
        let permissions: ExtensionPermissions
        do {
            guard let url = self.managedURL(for: files.relativePath) else { throw ExtensionConsentError.unavailable }
            permissions = try await Self.permissions(at: url)
        } catch {
            self.removeManagedDirectory(files.relativePath)
            throw error
        }

        guard let index = self.extensions.firstIndex(where: { $0.id == id }) else {
            self.removeManagedDirectory(files.relativePath)
            return
        }
        let update = PendingExtensionUpdate(
            version: release.version,
            relativePath: files.relativePath,
            optionsPath: files.optionsPath,
            popupPath: files.popupPath
        )
        let previous = self.extensions[index]
        let approved = previous.approvedPermissions
        let appliesNow = approved == nil || approved == permissions || !previous.isEnabled
        if appliesNow {
            self.applyUpdate(update, at: index)
            if approved != permissions {
                self.extensions[index].approvedPermissions = nil
            }
        } else {
            self.extensions[index].pendingUpdate = update
        }
        do {
            try self.persist()
        } catch {
            self.extensions[index] = previous
            self.removeManagedDirectory(files.relativePath)
            self.logger.error("Failed to save the \(entry.name) update: \(error.localizedDescription)")
            throw error
        }
        if let stale = previous.pendingUpdate {
            self.removeManagedDirectory(stale.relativePath)
        }
        if appliesNow {
            if previous.isEnabled {
                self.updatedThisSession.insert(id)
            }
            self.logger.info("Updated \(entry.name) to \(release.version)")
        } else {
            self.logger.info("\(entry.name) \(release.version) requests different access and needs review")
            self.notifyUpdateNeedsReview(name: previous.name)
        }
    }

    static func isVersion(_ candidate: String, newerThan current: String?) -> Bool {
        guard let current else { return true }
        return candidate.compare(current, options: .numeric) == .orderedDescending
    }

    private func applyUpdate(_ update: PendingExtensionUpdate, at index: Int) {
        self.extensions[index].relativePath = update.relativePath
        self.extensions[index].optionsPath = update.optionsPath
        self.extensions[index].popupPath = update.popupPath
        self.extensions[index].localBookmark = self.bookmark(for: update.relativePath)
        self.extensions[index].version = update.version
        self.extensions[index].pendingUpdate = nil
    }

    private func discardPendingUpdate(id: String) {
        guard let index = self.extensions.firstIndex(where: { $0.id == id }),
              let pending = self.extensions[index].pendingUpdate
        else { return }
        self.extensions[index].pendingUpdate = nil
        do {
            try self.persist()
        } catch {
            self.extensions[index].pendingUpdate = pending
            self.logger.error("Failed to save discarding an extension update: \(error.localizedDescription)")
            return
        }
        self.removeManagedDirectory(pending.relativePath)
    }

    private func notifyUpdateNeedsReview(name: String) {
        guard Bundle.main.bundleIdentifier != nil, !UITestConfig.isRunningUnitTests else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Extension Update Needs Review")
        content.body = String(localized: "\(name) wants different access. Open Settings › Extensions to review the update.")
        let request = UNNotificationRequest(identifier: "extension-update-\(name)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func removeExtension(id: String) throws {
        guard let index = self.extensions.firstIndex(where: { $0.id == id }) else { return }
        let ext = self.extensions.remove(at: index)
        do {
            try self.persist()
        } catch {
            self.extensions.insert(ext, at: index)
            self.logger.error("Failed to save removing \(ext.name): \(error.localizedDescription)")
            throw error
        }
        self.removeManagedDirectory(ext.relativePath)
        if let pending = ext.pendingUpdate {
            self.removeManagedDirectory(pending.relativePath)
        }
        self.updatedThisSession.remove(id)
        self.unavailableAppStoreIDs.remove(id)
    }

    func disableExtension(id: String) {
        guard let idx = self.extensions.firstIndex(where: { $0.id == id }) else { return }
        self.extensions[idx].isEnabled = false
        self.save()
    }
}
