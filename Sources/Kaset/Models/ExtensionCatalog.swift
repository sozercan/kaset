import Foundation

struct AppStoreExtensionSource: Codable, Hashable, Sendable {
    let appBundleID: String
    let extensionBundleID: String
}

struct ExtensionCatalogEntry: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let summary: String
    let repository: String
    let assetSuffix: String
    let appStore: AppStoreExtensionSource
    let appStoreID: String
}

enum ExtensionCatalog {
    static let uBlockOriginLiteID = "ublock-origin-lite"
    static let sponsorBlockID = "sponsorblock"

    static var entries: [ExtensionCatalogEntry] { [
        ExtensionCatalogEntry(
            id: uBlockOriginLiteID,
            name: "uBlock Origin Lite",
            summary: String(localized: "Blocks ads and trackers."),
            repository: "uBlockOrigin/uBOL-home",
            assetSuffix: ".safari.zip",
            appStore: AppStoreExtensionSource(appBundleID: "net.raymondhill.uBlock-Origin-Lite", extensionBundleID: "net.raymondhill.uBlock-Origin-Lite.Extension"),
            appStoreID: "6745342698"
        ),
        ExtensionCatalogEntry(
            id: sponsorBlockID,
            name: "SponsorBlock",
            summary: String(localized: "Skips sponsored segments in YouTube videos."),
            repository: "ajayyy/SponsorBlock",
            assetSuffix: "/SafariExtension.zip",
            appStore: AppStoreExtensionSource(appBundleID: "app.ajay.sponsor.macos", extensionBundleID: "app.ajay.sponsor.macos.extension"),
            appStoreID: "1573461917"
        ),
    ] }

    static func entry(id: String) -> ExtensionCatalogEntry? {
        self.entries.first { $0.id == id }
    }
}
