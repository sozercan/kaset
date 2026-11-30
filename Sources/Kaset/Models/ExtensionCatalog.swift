import Foundation

struct AppStoreExtensionSource: Codable, Equatable, Sendable {
    let appBundleID: String
    let extensionBundleID: String
}

struct ExtensionCatalogEntry: Identifiable, Equatable, Sendable {
    enum AssetMatch: Equatable, Sendable {
        case exact(String)
        case suffix(String)

        func matches(_ assetName: String) -> Bool {
            switch self {
            case let .exact(name):
                assetName == name
            case let .suffix(suffix):
                assetName.hasSuffix(suffix)
            }
        }
    }

    let id: String
    let name: String
    let repository: String
    let asset: AssetMatch
    let appStore: AppStoreExtensionSource?

    var summary: String {
        switch self.id {
        case ExtensionCatalog.uBlockOriginLiteID:
            String(localized: "Blocks ads and trackers.")
        case ExtensionCatalog.sponsorBlockID:
            String(localized: "Skips sponsored segments in YouTube videos.")
        default:
            ""
        }
    }

    var repositoryURL: URL? {
        URL(string: "https://github.com/\(self.repository)")
    }
}

enum ExtensionCatalog {
    static let uBlockOriginLiteID = "ublock-origin-lite"
    static let sponsorBlockID = "sponsorblock"

    static let entries: [ExtensionCatalogEntry] = [
        ExtensionCatalogEntry(
            id: Self.uBlockOriginLiteID,
            name: "uBlock Origin Lite",
            repository: "uBlockOrigin/uBOL-home",
            asset: .suffix(".safari.zip"),
            appStore: AppStoreExtensionSource(
                appBundleID: "net.raymondhill.uBlock-Origin-Lite",
                extensionBundleID: "net.raymondhill.uBlock-Origin-Lite.Extension"
            )
        ),
        ExtensionCatalogEntry(
            id: Self.sponsorBlockID,
            name: "SponsorBlock",
            repository: "ajayyy/SponsorBlock",
            asset: .exact("SafariExtension.zip"),
            appStore: AppStoreExtensionSource(
                appBundleID: "app.ajay.sponsor.macos",
                extensionBundleID: "app.ajay.sponsor.macos.extension"
            )
        ),
    ]

    static func entry(id: String) -> ExtensionCatalogEntry? {
        self.entries.first { $0.id == id }
    }
}
