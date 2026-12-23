import Foundation

@MainActor
@Observable
final class ExtensionsManager {
    static let shared = ExtensionsManager()

    private(set) var extensions: [ManagedExtension] = []
    private(set) var updatedThisSession: Set<String> = []
    private var appStoreResources: [AppStoreExtensionSource: URL?] = [:]

    @ObservationIgnored let store: ExtensionStore
    @ObservationIgnored let appStore: any AppStoreExtensionLocating
    @ObservationIgnored private(set) var listIsUnreadable = false

    init(store: ExtensionStore = .standard, appStore: any AppStoreExtensionLocating = InstalledAppStoreExtensionLocator()) {
        self.store = store
        self.appStore = appStore
        switch store.load() {
        case .missing:
            return
        case .unreadable:
            self.listIsUnreadable = true
        case let .loaded(loaded):
            self.extensions = loaded
            self.save(loaded.map { ext in
                var ext = ext
                if let pending = ext.pendingUpdate, store.existingFolderURL(pending.relativePath) == nil {
                    ext.hold(nil)
                }
                return ext
            })
            store.removeFolders(notIn: Set(self.extensions.flatMap(\.folders)))
            self.refreshAppStoreCopies(appStore.resourcesURLs(for: self.extensions.filter(\.isEnabled).compactMap(\.appStoreSource)), markingUpdates: false)
        }
    }

    func installed(id: String) -> ManagedExtension? {
        self.extensions.first { $0.id == id }
    }

    func installedExtension(catalogID: String) -> ManagedExtension? {
        self.extensions.first { $0.catalogID == catalogID }
    }

    func isAppStoreAppMissing(_ ext: ManagedExtension) -> Bool {
        ext.appStoreSource.map { self.appStoreResources[$0] == .some(nil) } ?? false
    }

    func resolvedURLs() -> [(id: String, url: URL)] {
        self.extensions.filter(\.isEnabled).compactMap { ext in self.resourceURL(for: ext).map { (ext.id, $0) } }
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
        guard let version = review.updateVersion else {
            guard try await self.permissionReview(id: review.id).permissions == review.permissions else {
                self.revokeApproval(id: review.id)
                throw ExtensionError.accessChanged
            }
            try self.commit(review.id) { $0.approval = .approved(review.permissions, enabled: true) }
            return
        }
        let current = try await self.updatePermissionReview(id: review.id)
        guard let ext = self.installed(id: review.id), let pending = ext.pendingUpdate, pending.version == version else { throw ExtensionError.unavailable }
        guard current.permissions == review.permissions else {
            if (try? self.commit(review.id) { $0.hold(nil) }) != nil {
                self.store.removeFolder(pending.relativePath)
            }
            throw ExtensionError.accessChanged
        }
        try self.commit(review.id) {
            $0.approval = .approved(review.permissions, enabled: ext.isEnabled)
            $0.install(pending, requesting: review.permissions)
        }
        if ext.isEnabled {
            self.updatedThisSession.insert(review.id)
        }
    }

    func allowsLoading(_ permissions: ExtensionPermissions, id: String) -> Bool {
        switch self.installed(id: id)?.approval {
        case .approved(permissions, enabled: true):
            return true
        case .approved(_, enabled: true):
            self.revokeApproval(id: id)
            return false
        case .approved, .needsReview, nil:
            return false
        }
    }

    func disableExtension(id: String) {
        self.change(id) { $0.setEnabled(false) }
    }

    @discardableResult
    func addExtension(at url: URL) async throws -> String {
        let folder = try await self.store.importFolder(at: url)
        let name = folder.name.hasPrefix("__MSG_") ? url.lastPathComponent : folder.name
        return try self.append(ManagedExtension(id: folder.relativePath, name: name, source: .folder(relativePath: folder.relativePath)))
    }

    @discardableResult
    func addAppStoreCopy(of entry: ExtensionCatalogEntry, at url: URL) throws -> String {
        let folder = try ExtensionFolder(relativePath: "", url: url)
        let ext = ManagedExtension(id: UUID().uuidString, name: entry.name, source: .appStore(entry.appStore, catalogID: entry.id, version: folder.version))
        self.appStoreResources[entry.appStore] = .some(url)
        return try self.append(ext)
    }

    func refreshAppStoreCopies(_ found: [AppStoreExtensionSource: URL?], markingUpdates: Bool) {
        self.appStoreResources.merge(found) { $1 }
        self.save(self.extensions.map { ext in
            guard case let .appStore(source, catalogID, _) = ext.source, case let url?? = found[source],
                  let folder = try? ExtensionFolder(relativePath: "", url: url)
            else { return ext }
            if markingUpdates, ext.isEnabled, ext.version != folder.version {
                self.updatedThisSession.insert(ext.id)
            }
            var ext = ext
            ext.source = .appStore(source, catalogID: catalogID, version: folder.version)
            return ext
        })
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

    func append(_ ext: ManagedExtension) throws -> String {
        do {
            try self.persist(self.extensions + [ext])
        } catch {
            ext.folders.forEach(self.store.removeFolder)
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

    private func resourceURL(for ext: ManagedExtension) -> URL? {
        switch ext.source {
        case let .folder(relativePath):
            return self.store.existingFolderURL(relativePath)
        case let .gitHub(_, installed, _):
            return self.store.existingFolderURL(installed.relativePath)
        case let .appStore(source, _, _):
            if let cached = self.appStoreResources[source] {
                return cached
            }
            let url = self.appStore.resourcesURL(for: source)
            self.appStoreResources[source] = .some(url)
            return url
        }
    }

    private func revokeApproval(id: String) {
        self.change(id) { $0.approval = .needsReview }
    }

    private func persist(_ list: [ManagedExtension]) throws {
        try self.store.save(list)
        self.extensions = list
        self.listIsUnreadable = false
    }

    private func change(_ id: String, _ change: (inout ManagedExtension) -> Void) {
        self.save(self.extensions.map { ext in
            var ext = ext
            if ext.id == id {
                change(&ext)
            }
            return ext
        })
    }

    private func save(_ list: [ManagedExtension]) {
        guard list != self.extensions else { return }
        self.extensions = list
        do {
            try self.persist(list)
        } catch {
            DiagnosticsLogger.extensions.error("Failed to save the extensions list: \(error.localizedDescription)")
        }
    }
}
