import AppKit
import Foundation

@MainActor
@Observable
final class ExtensionsSettingsModel {
    let manager: ExtensionsManager
    let updater: ExtensionCatalogUpdater
    var restartPrompt: String?
    var optionsPage: WebKitManager.ExtensionPage?
    var permissionReview: ExtensionPermissionReview?
    var extensionError: String?
    private(set) var isBusy = false
    private(set) var updateCheckMessage: String?

    init(manager: ExtensionsManager = .shared, updater: ExtensionCatalogUpdater = .shared) {
        self.manager = manager
        self.updater = updater
    }

    func toggle(_ ext: ManagedExtension) async {
        if ext.isEnabled {
            self.manager.disableExtension(id: ext.id)
            self.restartPrompt = "\"\(ext.name)\""
        } else {
            await self.review { try await self.manager.permissionReview(id: ext.id) }
        }
    }

    func remove(_ ext: ManagedExtension) {
        self.run {
            try self.manager.removeExtension(id: ext.id)
            self.restartPrompt = "Removing \"\(ext.name)\""
        }
    }

    func addFolder() async {
        let panel = NSOpenPanel()
        panel.title = "Select Extension Folder"
        panel.message = "Select the folder containing the extension's 'manifest.json' file."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.level = .modalPanel
        guard panel.runModal() == .OK, let url = panel.url else { return }
        await self.install { try await self.manager.addExtension(at: url) }
    }

    func install(_ entry: ExtensionCatalogEntry) async {
        await self.install { try await self.updater.installCatalogExtension(entry) }
    }

    private func install(_ add: () async throws -> String) async {
        do {
            let id = try await add()
            await self.review { try await self.manager.permissionReview(id: id) }
        } catch is CancellationError {
            return
        } catch {
            self.extensionError = error.localizedDescription
        }
    }

    func reviewUpdate(of ext: ManagedExtension) async {
        await self.review { try await self.manager.updatePermissionReview(id: ext.id) }
    }

    private func review(_ load: () async throws -> ExtensionPermissionReview) async {
        self.isBusy = true
        defer { self.isBusy = false }
        do {
            self.permissionReview = try await load()
        } catch {
            self.extensionError = error.localizedDescription
        }
    }

    func approve(_ review: ExtensionPermissionReview) async {
        self.isBusy = true
        defer { self.isBusy = false }
        do {
            try await self.manager.approveExtension(review)
            self.permissionReview = nil
            if self.manager.extensions.first(where: { $0.id == review.id })?.isEnabled == true {
                self.restartPrompt = "\"\(review.name)\""
            }
        } catch {
            self.permissionReview = nil
            self.extensionError = error.localizedDescription
        }
    }

    func checkForUpdates() async {
        self.updateCheckMessage = nil
        do {
            let foundUpdates = try await self.updater.checkForUpdates()
            if !foundUpdates, !self.manager.extensions.contains(where: { $0.pendingUpdate != nil }) {
                self.updateCheckMessage = String(localized: "Extensions are up to date.")
            }
        } catch {
            self.extensionError = error.localizedDescription
        }
    }

    static func restartHelperArguments(pid: Int32, bundleURL: URL) -> [String] {
        [
            "-c",
            "pid=\"$1\"; app=\"$2\"; while kill -0 \"$pid\" 2>/dev/null; do sleep 0.05; done; exec /usr/bin/open -n \"$app\"",
            "kaset-restart",
            String(pid),
            bundleURL.path,
        ]
    }

    func restartApp() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = Self.restartHelperArguments(pid: ProcessInfo.processInfo.processIdentifier, bundleURL: Bundle.main.bundleURL)
        self.run {
            try task.run()
            NSApplication.shared.terminate(nil)
        }
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            self.extensionError = error.localizedDescription
        }
    }
}
