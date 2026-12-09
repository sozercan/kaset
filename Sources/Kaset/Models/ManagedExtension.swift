import Foundation

struct PendingExtensionUpdate: Codable, Equatable {
    var version: String
    var relativePath: String
    var optionsPath: String?
    var popupPath: String?

    init(version: String, folder: ExtensionFolder) {
        self.version = version
        self.relativePath = folder.relativePath
        self.optionsPath = folder.manifest.optionsPath
        self.popupPath = folder.manifest.popupPath
    }
}

struct ManagedExtension: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var isEnabled = false
    var relativePath: String
    var optionsPath: String?
    var popupPath: String?
    var approvedPermissions: ExtensionPermissions?
    var catalogID: String?
    var version: String?
    var pendingUpdate: PendingExtensionUpdate?
    var appStoreSource: AppStoreExtensionSource?

    init(name: String, folder: ExtensionFolder, catalogID: String? = nil, version: String? = nil) {
        self.id = folder.relativePath
        self.name = name
        self.relativePath = folder.relativePath
        self.optionsPath = folder.manifest.optionsPath
        self.popupPath = folder.manifest.popupPath
        self.catalogID = catalogID
        self.version = version
    }

    init(entry: ExtensionCatalogEntry, manifest: ExtensionManifest) {
        self.id = UUID().uuidString
        self.name = entry.name
        self.relativePath = ""
        self.optionsPath = manifest.optionsPath
        self.popupPath = manifest.popupPath
        self.catalogID = entry.id
        self.version = manifest.version
        self.appStoreSource = entry.appStore
    }

    var folders: [String] {
        [self.relativePath, self.pendingUpdate?.relativePath].compactMap(\.self)
    }

    var needsReview: Bool {
        self.approvedPermissions == nil && self.appStoreSource == nil
    }

    mutating func apply(_ update: PendingExtensionUpdate) {
        self.relativePath = update.relativePath
        self.optionsPath = update.optionsPath
        self.popupPath = update.popupPath
        self.version = update.version
        self.pendingUpdate = nil
    }

    mutating func adopt(_ manifest: ExtensionManifest) {
        self.version = manifest.version
        self.optionsPath = manifest.optionsPath
        self.popupPath = manifest.popupPath
    }
}

struct ExtensionManifest: Equatable {
    let name: String
    let version: String?
    let optionsPath: String?
    let popupPath: String?

    init(directory: URL) throws {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("manifest.json")),
              let json = try? JSON(data: data), case .object = json
        else { throw ExtensionError.manifestUnreadable }
        self.name = json["name"].string ?? directory.lastPathComponent
        self.version = json["version"].string
        self.optionsPath = json["options_ui", "page"].string ?? json["options_page"].string
        self.popupPath = json["action", "default_popup"].string ?? json["browser_action", "default_popup"].string
    }
}

struct ExtensionFolder {
    let relativePath: String
    let url: URL
    let manifest: ExtensionManifest
}
