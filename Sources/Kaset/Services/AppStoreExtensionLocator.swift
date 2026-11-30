import AppKit
import Foundation
import Security

protocol AppStoreExtensionLocating: Sendable {
    func resourcesURL(for source: AppStoreExtensionSource) -> URL?
}

extension AppStoreExtensionLocating {
    func resourcesURLs(for sources: [AppStoreExtensionSource]) -> [AppStoreExtensionSource: URL] {
        var found: [AppStoreExtensionSource: URL] = [:]
        for source in sources {
            found[source] = self.resourcesURL(for: source)
        }
        return found
    }
}

struct InstalledAppStoreExtensionLocator: AppStoreExtensionLocating {
    func resourcesURL(for source: AppStoreExtensionSource) -> URL? {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.appBundleID) else { return nil }
        let plugInsURL = appURL.appendingPathComponent("Contents/PlugIns", isDirectory: true)
        guard let appexURLs = try? FileManager.default.contentsOfDirectory(at: plugInsURL, includingPropertiesForKeys: nil) else {
            return nil
        }
        for appexURL in appexURLs where appexURL.pathExtension == "appex" {
            guard Bundle(url: appexURL)?.bundleIdentifier == source.extensionBundleID,
                  Self.isAppStoreSigned(appexURL, identifier: source.extensionBundleID)
            else { continue }
            let resourcesURL = appexURL.appendingPathComponent("Contents/Resources", isDirectory: true)
            if FileManager.default.fileExists(atPath: resourcesURL.appendingPathComponent("manifest.json").path) {
                return resourcesURL
            }
        }
        return nil
    }

    static func isAppStoreSigned(_ url: URL, identifier: String) -> Bool {
        let requirementText = "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9]"
        var staticCode: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode,
              SecRequirementCreateWithString(requirementText as CFString, [], &requirement) == errSecSuccess,
              let requirement
        else { return false }
        return SecStaticCodeCheckValidity(staticCode, SecCSFlags(rawValue: kSecCSCheckNestedCode), requirement) == errSecSuccess
    }
}
