import Foundation
import Testing
import WebKit
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
final class ExtensionsManagerTests {
    private let fixture = ExtensionFixture()

    deinit {
        self.fixture.cleanUp()
    }

    @Test("Adding an extension copies files, reads manifest metadata, persists, and waits for review")
    func addCopiesAndPersists() async throws {
        let source = try self.fixture.source(manifest: ["name": "Test Extension"], files: ["popup/index.html"])
        let manager = self.fixture.manager()
        let id = try await manager.addExtension(at: source)

        let ext = try #require(manager.installed(id: id))
        #expect(ext.name == "Test Extension")
        #expect(!ext.isEnabled)
        #expect(ext.approval == .needsReview)
        #expect(manager.resolvedURLs().isEmpty)
        #expect(self.fixture.exists(self.fixture.folder(ext.folders[0]).appending(path: "popup/index.html")))
        #expect(self.fixture.manager().extensions == manager.extensions)
    }

    @Test("Localized names fall back to the folder name and the options page falls back to legacy keys and the popup", arguments: zip(["options.html", "options.html", "popup/index.html", "popup.html"], [
        [:],
        ["options_ui": .null, "options_page": "options.html", "browser_action": ["default_popup": "popup.html"]],
        ["options_ui": .null, "action": ["default_popup": "popup/index.html"]],
        ["options_ui": .null, "browser_action": ["default_popup": "popup.html"]],
    ] as [JSON]))
    func optionsPage(expected: String, manifest: JSON) async throws {
        let source = try self.fixture.source(manifest: manifest, files: ["options.html", "popup.html", "popup/index.html"])
        let manager = self.fixture.manager()
        let id = try await manager.addExtension(at: source)
        #expect(manager.installed(id: id)?.name == source.lastPathComponent)
        try await manager.approveExtension(manager.permissionReview(id: id))
        let webKit = WebKitManager.makeTestInstance()
        await webKit.loadExtensions(using: manager)
        let page = try #require(webKit.extensionPage(forExtensionId: id))
        #expect(page.url.path().hasSuffix("/\(expected)"))
    }

    @Test("A missing or unparseable manifest is refused", arguments: [false, true])
    func invalidManifestIsRefused(exists: Bool) async throws {
        let source = self.fixture.root.appending(path: "Broken")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        if exists {
            try Data("{ not json".utf8).write(to: source.appending(path: "manifest.json"))
        }
        let manager = self.fixture.manager()
        await #expect(throws: (any Error).self) { try await manager.addExtension(at: source) }
        #expect(manager.extensions.isEmpty)
        #expect(self.fixture.managedFolders().isEmpty)
    }

    @Test("A corrupt list loads empty, and legacy enabled entries migrate to disabled")
    func storedListMigration() throws {
        try FileManager.default.createDirectory(at: self.fixture.listURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ not valid json".utf8).write(to: self.fixture.listURL)
        #expect(self.fixture.manager().extensions.isEmpty)

        try Data(#"[{"id":"legacy","name":"Legacy","isEnabled":true,"relativePath":"legacy"}]"#.utf8).write(to: self.fixture.listURL)
        let manager = self.fixture.manager()
        #expect(manager.extensions.map(\.isEnabled) == [false])
        #expect(manager.resolvedURLs().isEmpty)
        #expect(try JSONDecoder().decode([ManagedExtension].self, from: Data(contentsOf: self.fixture.listURL)).map(\.isEnabled) == [false])
    }

    @Test("A list saved by an earlier version keeps every source, version, pending update, and approval")
    func earlierListFormat() throws {
        let permissions = #"{"permissions":["storage"],"websitePatterns":["https://www.youtube.com/*"]}"#
        let source = #"{"appBundleID":"app.ajay.sponsor.macos","extensionBundleID":"app.ajay.sponsor.macos.extension"}"#
        let saved = """
        [{"id":"folder","name":"Folder","isEnabled":true,"relativePath":"folder","approvedPermissions":\(permissions)},
        {"id":"off","name":"Off","isEnabled":false,"relativePath":"off","approvedPermissions":\(permissions)},
        {"id":"github","name":"uBlock Origin Lite","isEnabled":true,"relativePath":"github","approvedPermissions":\(permissions),
        "catalogID":"ublock-origin-lite","version":"1.0","pendingUpdate":{"version":"2.0","relativePath":"pending"}},
        {"id":"store","name":"SponsorBlock","isEnabled":false,"relativePath":"","catalogID":"sponsorblock","version":"6.1.6","appStoreSource":\(source)}]
        """
        for folder in ["folder", "off", "github", "pending"] {
            try FileManager.default.createDirectory(at: self.fixture.folder(folder), withIntermediateDirectories: true)
        }
        try Data(saved.utf8).write(to: self.fixture.listURL)
        let granted = try JSONDecoder().decode(ExtensionPermissions.self, from: Data(permissions.utf8))
        let expected = [
            ManagedExtension(id: "folder", name: "Folder", source: .folder(relativePath: "folder"), approval: .approved(granted, enabled: true)),
            ManagedExtension(id: "off", name: "Off", source: .folder(relativePath: "off"), approval: .approved(granted, enabled: false)),
            ManagedExtension(
                id: "github", name: "uBlock Origin Lite",
                source: .gitHub(catalogID: "ublock-origin-lite", installed: .init(version: "1.0", relativePath: "github"), pending: .init(version: "2.0", relativePath: "pending")),
                approval: .approved(granted, enabled: true)
            ),
            ManagedExtension(id: "store", name: "SponsorBlock", source: .appStore(self.fixture.entry.appStore, catalogID: "sponsorblock", version: "6.1.6")),
        ]

        let manager = self.fixture.manager()
        #expect(manager.extensions == expected)
        #expect(manager.resolvedURLs().map(\.id) == ["folder", "github"])
        #expect(self.fixture.managedFolders() == ["folder", "off", "github", "pending"])

        manager.disableExtension(id: "folder")
        let written = try JSON(data: Data(contentsOf: self.fixture.listURL)).array
        let original = try JSON(data: Data(saved.utf8)).array
        #expect(written.count == 4 && written.dropFirst().elementsEqual(original.dropFirst()))
        #expect(written[0]["isEnabled"].bool == false && written[0]["approvedPermissions"] == original[0]["approvedPermissions"])
    }

    @Test("Approval persists and loads, disabling and missing files stop loading, and unsaved approval leaves it off")
    func approvalLifecycle() async throws {
        let manager = self.fixture.manager()
        let id = try await manager.addExtension(at: self.fixture.source())
        let review = try await manager.permissionReview(id: id)

        try self.fixture.breakSaving()
        await #expect(throws: (any Error).self) { try await manager.approveExtension(review) }
        #expect(manager.installed(id: id)?.approval == .needsReview)
        try self.fixture.restoreSaving()

        try await manager.approveExtension(review)
        let relaunched = self.fixture.manager()
        #expect(relaunched.installed(id: id)?.isEnabled == true)
        #expect(relaunched.allowsLoading(review.permissions, id: id))
        #expect(manager.resolvedURLs().map(\.url.lastPathComponent) == [id])

        manager.disableExtension(id: id)
        #expect(manager.resolvedURLs().isEmpty)
        #expect(self.fixture.manager().installed(id: id)?.isEnabled == false)

        try await manager.approveExtension(review)
        try FileManager.default.removeItem(at: self.fixture.folder(id))
        #expect(manager.resolvedURLs().isEmpty)
    }

    @Test("Review lists required permissions and website access, excluding optional access, and WebKit grants only those")
    func reviewDescribesRequiredAccess() async throws {
        let source = try self.fixture.source(manifest: [
            "permissions": ["cookies", "storage"],
            "host_permissions": ["https://*.youtube.com/*"],
            "optional_permissions": ["tabs"],
            "optional_host_permissions": ["https://example.com/*"],
            "content_scripts": [["matches": ["https://music.youtube.com/*"], "js": ["content.js"]]],
        ], files: ["content.js"])
        let manager = self.fixture.manager()
        let id = try await manager.addExtension(at: source)
        let review = try await manager.permissionReview(id: id)
        #expect(review.permissions.permissions == ["cookies", "storage"])
        #expect(review.permissions.websitePatterns == ["https://*.youtube.com/*", "https://music.youtube.com/*"])

        let webKit = WebKitManager.makeTestInstance()
        await webKit.loadExtensions(using: manager)
        #expect(webKit.loadedExtensionCount == 0)
        try await manager.approveExtension(review)
        await webKit.loadExtensions(using: manager)
        let context = try #require(webKit.webExtensionController.extensionContexts.first)
        #expect(context.grantedPermissions.keys.contains(.cookies))
        #expect(!context.grantedPermissions.keys.contains(.tabs))
        #expect(Set(context.grantedPermissionMatchPatterns.keys.map(\.string)) == Set(review.permissions.websitePatterns))
    }

    @Test("Page access needs a sign-in notice even without cookie permission", arguments: ["content_scripts", "activeTab", "scripting", "none"])
    func pageAccessNotice(request: String) async throws {
        let manifest: JSON = switch request {
        case "content_scripts": ["content_scripts": [["matches": ["https://music.youtube.com/*"], "js": ["content.js"]]]]
        case "none": [:]
        default: ["permissions": [.string(request)]]
        }
        let manager = self.fixture.manager()
        let id = try await manager.addExtension(at: self.fixture.source(manifest: manifest, files: ["content.js"]))
        let review = try await manager.permissionReview(id: id)
        #expect(review.permissions.requestsPageAccess == (request != "none"))
    }

    @Test("A changed extension cannot load or reuse a stale approval", arguments: ["permissions", "host_permissions", "content_scripts", "legacy_hosts"])
    func changedAccessNeedsReview(change: String) async throws {
        let manager = self.fixture.manager()
        let id = try await manager.addExtension(at: self.fixture.source(manifest: ["manifest_version": change == "legacy_hosts" ? 2 : 3], files: ["content.js"]))
        let review = try await manager.permissionReview(id: id)
        try await manager.approveExtension(review)
        try self.fixture.editManifest(in: self.fixture.folder(id)) { manifest in
            switch change {
            case "permissions": manifest[change] = ["cookies"]
            case "host_permissions": manifest[change] = ["<all_urls>"]
            case "content_scripts": manifest[change] = [["matches": ["https://*.google.com/*"], "js": ["content.js"]]]
            default: manifest["permissions"] = ["https://*.google.com/*"]
            }
        }
        let changed = try await manager.permissionReview(id: id)
        #expect(changed.permissions != review.permissions)

        let relaunched = self.fixture.manager()
        let webKit = WebKitManager.makeTestInstance()
        await webKit.loadExtensions(using: relaunched)
        #expect(webKit.loadedExtensionCount == 0)
        #expect(relaunched.installed(id: id)?.isEnabled == false)
        #expect(relaunched.installed(id: id)?.approval == .needsReview)

        await #expect(throws: ExtensionError.accessChanged) { try await manager.approveExtension(review) }
        #expect(manager.installed(id: id)?.approval == .needsReview)
        try await manager.approveExtension(changed)
        #expect(manager.allowsLoading(changed.permissions, id: id))
    }

    @Test("Runtime permission requests cannot grant optional API, host, or URL access")
    func optionalRuntimeRequestsAreDenied() async throws {
        let webExtension = try await WKWebExtension(resourceBaseURL: self.fixture.source(manifest: ["optional_permissions": ["cookies"]]))
        let context = WKWebExtensionContext(for: webExtension)
        let controller = WKWebExtensionController()
        let webKit = WebKitManager.makeTestInstance()
        let api = await webKit.webExtensionController(controller, promptForPermissions: [.cookies], in: nil, for: context)
        let pattern = try WKWebExtension.MatchPattern(string: "<all_urls>")
        let hosts = await webKit.webExtensionController(controller, promptForPermissionMatchPatterns: [pattern], in: nil, for: context)
        let url = try #require(URL(string: "https://example.com/"))
        let urls = await webKit.webExtensionController(controller, promptForPermissionToAccess: [url], in: nil, for: context)
        #expect(api.0.isEmpty && hosts.0.isEmpty && urls.0.isEmpty)
    }

    @Test("Removing deletes files and the entry, unknown IDs are no-ops, and an unsaved removal keeps everything")
    func removal() async throws {
        let manager = self.fixture.manager()
        let id = try await manager.addExtension(at: self.fixture.source())
        let before = manager.extensions
        manager.disableExtension(id: "missing-id")
        try manager.removeExtension(id: "missing-id")
        #expect(manager.extensions == before)

        try self.fixture.breakSaving()
        #expect(throws: (any Error).self) { try manager.removeExtension(id: id) }
        #expect(manager.extensions == before)
        #expect(self.fixture.exists(self.fixture.folder(id)))
        try self.fixture.restoreSaving()

        try manager.removeExtension(id: id)
        #expect(manager.extensions.isEmpty)
        #expect(!self.fixture.exists(self.fixture.folder(id)))
        #expect(self.fixture.manager().extensions.isEmpty)
    }
}
