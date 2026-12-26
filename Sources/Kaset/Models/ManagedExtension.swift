import Foundation

struct ManagedExtension: Identifiable, Equatable {
    struct Release: Codable, Equatable {
        var version: String
        var relativePath: String
    }

    enum Source: Equatable {
        case folder(relativePath: String)
        case gitHub(catalogID: String, installed: Release, pending: Release?)
        case appStore(AppStoreExtensionSource, catalogID: String, version: String?)
    }

    enum Approval: Equatable {
        case needsReview
        case approved(ExtensionPermissions, enabled: Bool)

        var title: String {
            switch self {
            case .needsReview: String(localized: "Review Required")
            case .approved(_, enabled: true): String(localized: "Enabled")
            case .approved(_, enabled: false): String(localized: "Disabled")
            }
        }
    }

    let id: String
    var name: String
    var source: Source
    var approval = Approval.needsReview

    var isEnabled: Bool {
        if case .approved(_, enabled: true) = self.approval {
            true
        } else {
            false
        }
    }

    var catalogID: String? {
        switch self.source {
        case .folder: nil
        case let .gitHub(catalogID, _, _), let .appStore(_, catalogID, _): catalogID
        }
    }

    var version: String? {
        switch self.source {
        case .folder: nil
        case let .gitHub(_, installed, _): installed.version
        case let .appStore(_, _, version): version
        }
    }

    var pendingUpdate: Release? {
        if case let .gitHub(_, _, pending) = self.source {
            pending
        } else {
            nil
        }
    }

    var appStoreSource: AppStoreExtensionSource? {
        if case let .appStore(source, _, _) = self.source {
            source
        } else {
            nil
        }
    }

    var folders: [String] {
        switch self.source {
        case let .folder(relativePath): [relativePath]
        case let .gitHub(_, installed, pending): [installed.relativePath, pending?.relativePath].compactMap(\.self)
        case .appStore: []
        }
    }

    mutating func setEnabled(_ enabled: Bool) {
        if case let .approved(permissions, _) = self.approval {
            self.approval = .approved(permissions, enabled: enabled)
        }
    }

    mutating func hold(_ release: Release?) {
        if case let .gitHub(catalogID, installed, _) = self.source {
            self.source = .gitHub(catalogID: catalogID, installed: installed, pending: release)
        }
    }

    mutating func install(_ release: Release, requesting permissions: ExtensionPermissions) {
        guard case let .gitHub(catalogID, _, _) = self.source else { return }
        self.source = .gitHub(catalogID: catalogID, installed: release, pending: nil)
        guard case .approved(permissions, _) = self.approval else {
            self.approval = .needsReview
            return
        }
    }
}

extension ManagedExtension: Codable {
    private struct Stored: Codable {
        let id: String
        let name: String
        let isEnabled: Bool
        let relativePath: String
        var approvedPermissions: ExtensionPermissions?
        var catalogID: String?
        var version: String?
        var pendingUpdate: Release?
        var appStoreSource: AppStoreExtensionSource?
    }

    init(from decoder: any Decoder) throws {
        let stored = try Stored(from: decoder)
        self.id = stored.id
        self.name = stored.name
        self.approval = stored.approvedPermissions.map { .approved($0, enabled: stored.isEnabled) } ?? .needsReview
        self.source = if let source = stored.appStoreSource {
            .appStore(source, catalogID: stored.catalogID ?? "", version: stored.version)
        } else if let catalogID = stored.catalogID {
            .gitHub(catalogID: catalogID, installed: Release(version: stored.version ?? "", relativePath: stored.relativePath), pending: stored.pendingUpdate)
        } else {
            .folder(relativePath: stored.relativePath)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var stored = Stored(id: self.id, name: self.name, isEnabled: self.isEnabled, relativePath: self.folders.first ?? "")
        if case let .approved(permissions, _) = self.approval {
            stored.approvedPermissions = permissions
        }
        stored.catalogID = self.catalogID
        stored.version = self.version
        stored.pendingUpdate = self.pendingUpdate
        stored.appStoreSource = self.appStoreSource
        try stored.encode(to: encoder)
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
