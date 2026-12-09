import Foundation

@MainActor
struct ExtensionStore {
    enum StoredList: Equatable {
        case missing
        case unreadable
        case loaded([ManagedExtension])
    }

    static let standard = ExtensionStore(
        listURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Kaset/extensions.json")
    )

    let listURL: URL?

    private var directory: URL? {
        self.listURL?.deletingLastPathComponent().appendingPathComponent("ManagedExtensions", isDirectory: true)
    }

    func load() -> StoredList {
        guard let url = self.listURL, FileManager.default.fileExists(atPath: url.path) else { return .missing }
        guard let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([ManagedExtension].self, from: data) else {
            return .unreadable
        }
        return .loaded(list)
    }

    func save(_ extensions: [ManagedExtension]) throws {
        guard let url = self.listURL else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(extensions).write(to: url, options: .atomic)
    }

    func folderURL(_ relativePath: String) -> URL? {
        self.directory?.appendingPathComponent(relativePath, isDirectory: true)
    }

    func existingFolderURL(_ relativePath: String) -> URL? {
        self.folderURL(relativePath).flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    func makeFolder(_ fill: (URL) async throws -> Void) async throws -> ExtensionFolder {
        guard let directory = self.directory else { throw ExtensionError.storageUnavailable }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let relativePath = UUID().uuidString
        let url = directory.appendingPathComponent(relativePath, isDirectory: true)
        do {
            try await fill(url)
            return try ExtensionFolder(relativePath: relativePath, url: url, manifest: ExtensionManifest(directory: url))
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    func importFolder(at source: URL) async throws -> ExtensionFolder {
        guard FileManager.default.fileExists(atPath: source.appendingPathComponent("manifest.json").path) else {
            throw ExtensionError.manifestMissing
        }
        let accessing = source.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                source.stopAccessingSecurityScopedResource()
            }
        }
        _ = try ExtensionManifest(directory: source)
        return try await self.makeFolder { try FileManager.default.copyItem(at: source, to: $0) }
    }

    func removeFolder(_ relativePath: String) {
        guard !relativePath.isEmpty, let url = self.folderURL(relativePath) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func removeFolders(notIn referenced: Set<String>) {
        guard let directory = self.directory,
              let children = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        for child in children where !referenced.contains(child.lastPathComponent) {
            try? FileManager.default.removeItem(at: child)
        }
    }
}
