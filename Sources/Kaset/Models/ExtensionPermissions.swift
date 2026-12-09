import Foundation
import WebKit

struct ExtensionPermissions: Codable, Equatable {
    let permissions: [String]
    let websitePatterns: [String]

    @MainActor
    init(webExtension: WKWebExtension) {
        self.permissions = webExtension.requestedPermissions.map(\.rawValue).sorted()
        let contentMatches = WebKitManager.contentScriptMatchPatterns(from: webExtension.manifest)
        self.websitePatterns = Set(
            webExtension.requestedPermissionMatchPatterns.map(\.string) + contentMatches.map(\.string)
        ).sorted()
    }

    @MainActor
    static func read(at url: URL) async throws -> ExtensionPermissions {
        try await ExtensionPermissions(webExtension: WKWebExtension(resourceBaseURL: url))
    }

    var requestsPageAccess: Bool {
        !self.websitePatterns.isEmpty || self.permissions.contains("activeTab") || self.permissions.contains("scripting")
    }

    @MainActor
    static func websiteName(for pattern: String) -> String {
        guard let match = try? WKWebExtension.MatchPattern(string: pattern) else { return pattern }
        guard match.scheme != "file" else { return String(localized: "Webpages opened from files") }
        guard !match.matchesAllURLs, match.host != "*" else { return String(localized: "All websites") }
        switch match.host {
        case nil: return pattern
        case "music.youtube.com": return String(localized: "YouTube Music")
        case "youtube.com", "www.youtube.com": return String(localized: "YouTube")
        case "*.youtube.com": return String(localized: "All YouTube websites")
        case "accounts.google.com": return String(localized: "Google sign-in")
        case let host?: return host.hasPrefix("*.") ? String(localized: "All \(String(host.dropFirst(2))) websites") : host
        }
    }

    static func describedPermissions(in permissions: [String]) -> [String] {
        permissions.filter { $0 != "cookies" && self.accessDescription(for: $0) != nil }
    }

    static func containsUndescribedPermission(_ permissions: [String]) -> Bool {
        permissions.contains { self.accessDescription(for: $0) == nil }
    }

    static func accessDescription(for permission: String) -> ExtensionAccessDescription? {
        self.descriptions[permission]
    }

    private static var descriptions: [String: ExtensionAccessDescription] {
        [
            "cookies": ExtensionAccessDescription(symbol: "person.crop.circle.badge.exclamationmark", title: String(localized: "Access your sign-in data"), detail: String(localized: "This could let it act as you on websites where you’re signed in.")),
            "storage": ExtensionAccessDescription(symbol: "archivebox", title: String(localized: "Save information"), detail: String(localized: "Remember its settings and other data.")),
            "unlimitedStorage": ExtensionAccessDescription(symbol: "externaldrive", title: String(localized: "Use more storage"), detail: String(localized: "Save data without the usual storage limit.")),
            "activeTab": ExtensionAccessDescription(symbol: "doc.text", title: String(localized: "Access the page you’re using"), detail: String(localized: "Access a page after you interact with the extension.")),
            "alarms": ExtensionAccessDescription(symbol: "clock", title: String(localized: "Run tasks later"), detail: String(localized: "Schedule its own background tasks.")),
            "clipboardWrite": ExtensionAccessDescription(symbol: "doc.on.clipboard", title: String(localized: "Copy information"), detail: String(localized: "Replace what you last copied.")),
            "contextMenus": ExtensionAccessDescription(symbol: "cursorarrow.click", title: String(localized: "Add menu options"), detail: String(localized: "Add its own actions to right-click menus.")),
            "menus": ExtensionAccessDescription(symbol: "cursorarrow.click", title: String(localized: "Add menu options"), detail: String(localized: "Add its own actions to right-click menus.")),
            "tabs": ExtensionAccessDescription(symbol: "rectangle.on.rectangle", title: String(localized: "See what’s open in Kaset"), detail: String(localized: "Read the names and addresses of its webpages.")),
            "webNavigation": ExtensionAccessDescription(symbol: "arrow.triangle.branch", title: String(localized: "Follow page changes"), detail: String(localized: "See when pages open or change in Kaset.")),
            "webRequest": ExtensionAccessDescription(symbol: "network", title: String(localized: "See website connections"), detail: String(localized: "See how pages connect to websites it can access.")),
            "declarativeNetRequest": ExtensionAccessDescription(symbol: "line.3.horizontal.decrease.circle", title: String(localized: "Change website connections"), detail: String(localized: "Block connections or send them to another website.")),
            "declarativeNetRequestWithHostAccess": ExtensionAccessDescription(symbol: "line.3.horizontal.decrease.circle", title: String(localized: "Change website connections"), detail: String(localized: "Block connections or send them to another website.")),
            "declarativeNetRequestFeedback": ExtensionAccessDescription(symbol: "network", title: String(localized: "See details of website connections"), detail: String(localized: "Check which connections matched its rules.")),
            "scripting": ExtensionAccessDescription(symbol: "wand.and.stars", title: String(localized: "Change webpages"), detail: String(localized: "Run its own code on websites it can access.")),
            "nativeMessaging": ExtensionAccessDescription(symbol: "app.connected.to.app.below.fill", title: String(localized: "Talk to a companion app"), detail: String(localized: "Request a connection to its companion app.")),
        ]
    }
}

struct ExtensionAccessDescription: Equatable {
    let symbol: String
    let title: String
    let detail: String
}

struct ExtensionPermissionReview: Identifiable {
    let id: String
    let name: String
    let permissions: ExtensionPermissions
    var updateVersion: String?
}

enum ExtensionError: LocalizedError, Equatable {
    case manifestMissing
    case manifestUnreadable
    case storageUnavailable
    case unavailable
    case accessChanged
    case releaseUnavailable
    case downloadFailed
    case checksumMismatch
    case invalidArchive

    var errorDescription: String? {
        switch self {
        case .manifestMissing: "manifest.json not found in the selected folder."
        case .manifestUnreadable: "Could not read or parse manifest.json."
        case .storageUnavailable: "Could not determine the extensions storage location."
        case .unavailable: String(localized: "The extension could not be read. Remove it and add it again.")
        case .accessChanged: String(localized: "The extension's access changed. Review it again before enabling it.")
        case .releaseUnavailable: String(localized: "No compatible release was found for this extension.")
        case .downloadFailed: String(localized: "The extension could not be downloaded. Check your connection and try again.")
        case .checksumMismatch: String(localized: "The downloaded extension did not match its published checksum.")
        case .invalidArchive: String(localized: "The downloaded extension could not be opened.")
        }
    }
}
