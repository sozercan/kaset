import Foundation

@MainActor
@Observable
final class ExtensionsManager {
    static let shared = ExtensionsManager()

    private(set) var extensions: [ManagedExtension]
    private(set) var updatedThisSession: Set<String> = []
    private var appStoreResources: [AppStoreExtensionSource: URL?] = [:]

    @ObservationIgnored let store: ExtensionStore
    @ObservationIgnored let appStore: any AppStoreExtensionLocating
    @ObservationIgnored private(set) var listIsUnreadable: Bool
    @ObservationIgnored private let logger = DiagnosticsLogger.extensions

    init(
        store: ExtensionStore = .standard,
        appStore: any AppStoreExtensionLocating = InstalledAppStoreExtensionLocator()
    ) {
        self.store = store
        self.appStore = appStore
        let stored = store.load()
        self.listIsUnreadable = stored == .unreadable
        guard case let .loaded(loaded) = stored else {
            self.extensions = []
            return
        }
        self.extensions = loaded.map { ext in
            var ext = ext
            ext.isEnabled = ext.isEnabled && ext.approvedPermissions != nil
            if let pending = ext.pendingUpdate, store.folderURL(pending.relativePath) != nil,
               store.existingFolderURL(pending.relativePath) == nil
            {
                ext.pendingUpdate = nil
            }
            return ext
        }
        if loaded != self.extensions {
            self.save(self.extensions)
        }
        store.removeFolders(notIn: Set(self.extensions.flatMap(\.folders)))
        let enabledSources = self.extensions.filter(\.isEnabled).compactMap(\.appStoreSource)
        self.refreshAppStoreCopies(appStore.resourcesURLs(for: enabledSources), markingUpdates: false)
    }

    func installedExtension(catalogID: String) -> ManagedExtension? {
        self.extensions.first { $0.catalogID == catalogID }
    }

    func isAppStoreAppMissing(_ ext: ManagedExtension) -> Bool {
        ext.appStoreSource.map { self.appStoreResources[$0] == .some(nil) } ?? false
    }

    func resolvedURLs() -> [(id: String, url: URL)] {
        self.extensions.filter { $0.isEnabled && $0.approvedPermissions != nil }.compactMap { ext in
            self.resourceURL(for: ext).map { (ext.id, $0) }
        }
    }

    private func resourceURL(for ext: ManagedExtension) -> URL? {
        guard let source = ext.appStoreSource else { return self.store.existingFolderURL(ext.relativePath) }
        if let cached = self.appStoreResources[source] {
            return cached
        }
        let url = self.appStore.resourcesURL(for: source)
        self.appStoreResources[source] = .some(url)
        return url
    }

    func permissionReview(id: String) async throws -> ExtensionPermissionReview {
        guard let ext = self.installed(id: id), let url = self.resourceURL(for: ext) else { throw ExtensionError.unavailable }
        return try await ExtensionPermissionReview(id: id, name: ext.name, permissions: .read(at: url))
    }

    func updatePermissionReview(id: String) async throws -> ExtensionPermissionReview {
        guard let ext = self.installed(id: id), let pending = ext.pendingUpdate, let url = self.store.folderURL(pending.relativePath) else {
            throw ExtensionError.unavailable
        }
        return try await ExtensionPermissionReview(id: id, name: ext.name, permissions: .read(at: url), updateVersion: pending.version)
    }

    func approveExtension(_ review: ExtensionPermissionReview) async throws {
        if review.updateVersion != nil {
            try await self.approveUpdate(review)
            return
        }
        let current = try await self.permissionReview(id: review.id)
        guard current.permissions == review.permissions else {
            self.revokeApproval(id: review.id)
            throw ExtensionError.accessChanged
        }
        try self.commit(review.id) {
            $0.approvedPermissions = review.permissions
            $0.isEnabled = true
        }
    }

    private func approveUpdate(_ review: ExtensionPermissionReview) async throws {
        let current = try await self.updatePermissionReview(id: review.id)
        guard let ext = self.installed(id: review.id), let pending = ext.pendingUpdate, pending.version == review.updateVersion else {
            throw ExtensionError.unavailable
        }
        guard current.permissions == review.permissions else {
            if (try? self.commit(review.id) { $0.pendingUpdate = nil }) != nil {
                self.store.removeFolder(pending.relativePath)
            }
            throw ExtensionError.accessChanged
        }
        try self.commit(review.id) {
            $0.apply(pending)
            $0.approvedPermissions = review.permissions
        }
        if ext.isEnabled {
            self.updatedThisSession.insert(review.id)
        }
    }

    func allowsLoading(_ permissions: ExtensionPermissions, id: String) -> Bool {
        guard let ext = self.installed(id: id), ext.isEnabled else { return false }
        guard ext.approvedPermissions == permissions else {
            self.revokeApproval(id: id)
            return false
        }
        return true
    }

    private func revokeApproval(id: String) {
        self.change(id) {
            $0.approvedPermissions = nil
            $0.isEnabled = false
        }
    }

    func disableExtension(id: String) {
        self.change(id) { $0.isEnabled = false }
    }

    @discardableResult
    func addExtension(at url: URL) async throws -> String {
        let folder = try await self.store.importFolder(at: url)
        let name = folder.manifest.name.hasPrefix("__MSG_") ? url.lastPathComponent : folder.manifest.name
        return try self.append(ManagedExtension(name: name, folder: folder))
    }

    @discardableResult
    func addAppStoreCopy(of entry: ExtensionCatalogEntry, at url: URL) throws -> String {
        let id = try self.append(ManagedExtension(entry: entry, manifest: ExtensionManifest(directory: url)))
        self.appStoreResources[entry.appStore] = .some(url)
        return id
    }

    func refreshAppStoreCopies(_ found: [AppStoreExtensionSource: URL?], markingUpdates: Bool) {
        self.appStoreResources.merge(found) { _, new in new }
        let refreshed = self.extensions.map { ext in
            guard let source = ext.appStoreSource, let url = found[source].flatMap(\.self),
                  let manifest = try? ExtensionManifest(directory: url)
            else { return ext }
            if markingUpdates, ext.isEnabled, ext.version != manifest.version {
                self.updatedThisSession.insert(ext.id)
            }
            var ext = ext
            ext.adopt(manifest)
            return ext
        }
        if refreshed != self.extensions {
            self.save(refreshed)
        }
    }

    func noteUpdated(_ id: String) {
        self.updatedThisSession.insert(id)
    }

    func removeExtension(id: String) throws {
        guard let ext = self.installed(id: id) else { return }
        try self.persist(self.extensions.filter { $0.id != id })
        ext.folders.forEach(self.store.removeFolder)
        self.updatedThisSession.remove(id)
    }

    func installed(id: String) -> ManagedExtension? {
        self.extensions.first { $0.id == id }
    }

    func append(_ ext: ManagedExtension) throws -> String {
        do {
            try self.persist(self.extensions + [ext])
        } catch {
            self.store.removeFolder(ext.relativePath)
            throw error
        }
        return ext.id
    }

    func commit(_ id: String, _ change: (inout ManagedExtension) -> Void) throws {
        guard let index = self.extensions.firstIndex(where: { $0.id == id }) else { throw ExtensionError.unavailable }
        var list = self.extensions
        change(&list[index])
        try self.persist(list)
    }

    private func change(_ id: String, _ change: (inout ManagedExtension) -> Void) {
        guard let index = self.extensions.firstIndex(where: { $0.id == id }) else { return }
        var list = self.extensions
        change(&list[index])
        self.save(list)
    }

    private func persist(_ list: [ManagedExtension]) throws {
        try self.store.save(list)
        self.extensions = list
        self.listIsUnreadable = false
    }

    private func save(_ list: [ManagedExtension]) {
        do {
            try self.persist(list)
        } catch {
            self.extensions = list
            self.logger.error("Failed to save the extensions list: \(error.localizedDescription)")
        }
    }
}
