import AppKit
import Foundation
import Security

protocol AppStoreExtensionLocating: Sendable {
    func resourcesURL(for source: AppStoreExtensionSource) -> URL?
}

extension AppStoreExtensionLocating {
    func resourcesURLs(for sources: [AppStoreExtensionSource]) -> [AppStoreExtensionSource: URL?] {
        Dictionary(sources.map { ($0, self.resourcesURL(for: $0)) }) { first, _ in first }
    }
}

struct InstalledAppStoreExtensionLocator: AppStoreExtensionLocating {
    func resourcesURL(for source: AppStoreExtensionSource) -> URL? {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.appBundleID),
              let appexURLs = try? FileManager.default.contentsOfDirectory(at: appURL.appendingPathComponent("Contents/PlugIns", isDirectory: true), includingPropertiesForKeys: nil)
        else { return nil }
        return appexURLs.lazy.filter { $0.pathExtension == "appex" && Bundle(url: $0)?.bundleIdentifier == source.extensionBundleID }
            .filter { Self.isAppStoreSigned($0, identifier: source.extensionBundleID) }
            .map { $0.appendingPathComponent("Contents/Resources", isDirectory: true) }
            .first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("manifest.json").path) }
    }

    static func isAppStoreSigned(_ url: URL, identifier: String) -> Bool {
        let text = "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9]"
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckNestedCode), requirement) == errSecSuccess
    }
}
