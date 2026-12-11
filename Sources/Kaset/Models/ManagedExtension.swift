import Foundation

struct ManagedExtension: Codable, Identifiable, Equatable {
    struct Update: Codable, Equatable {
        var version: String
        var relativePath: String
    }

    let id: String
    var name: String
    var isEnabled = false
    var relativePath: String
    var approvedPermissions: ExtensionPermissions?
    var catalogID: String?
    var version: String?
    var pendingUpdate: Update?
    var appStoreSource: AppStoreExtensionSource?

    var folders: [String] {
        [self.relativePath, self.pendingUpdate?.relativePath].compactMap(\.self).filter { !$0.isEmpty }
    }

    var needsReview: Bool {
        self.approvedPermissions == nil && self.appStoreSource == nil
    }
}

struct ExtensionFolder {
    let relativePath: String
    let url: URL
    let name: String
    let version: String?

    init(relativePath: String, url: URL) throws {
        guard let data = try? Data(contentsOf: url.appendingPathComponent("manifest.json")), let manifest = try? JSON(data: data), case .object = manifest else {
            throw ExtensionError.manifestUnreadable
        }
        self.relativePath = relativePath
        self.url = url
        self.name = manifest["name"].string ?? url.lastPathComponent
        self.version = manifest["version"].string
    }
}
