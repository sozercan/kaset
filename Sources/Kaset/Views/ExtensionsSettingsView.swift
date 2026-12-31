import AppKit
import SwiftUI

struct ExtensionsSettingsView: View {
    private enum Notice {
        case error(String)
        case restart(String)
    }

    private let manager = ExtensionsManager.shared
    private let updater = ExtensionCatalogUpdater.shared
    @State private var review: ExtensionPermissionReview?
    @State private var optionsPage: WebKitManager.ExtensionPage?
    @State private var notice: Notice?
    @State private var isBusy = false
    @State private var isUpToDate = false

    var body: some View {
        Form {
            self.installedSection
            let available = ExtensionCatalog.entries.filter { self.manager.installedExtension(catalogID: $0.id) == nil }
            if !available.isEmpty {
                Section {
                    ForEach(available) { entry in
                        ExtensionCatalogRow(entry: entry, action: .install(isInstalling: self.updater.installingCatalogIDs.contains(entry.id)) { Task { await self.install(entry) } })
                    }
                } header: {
                    Text(String(localized: "Available Extensions"))
                } footer: {
                    Text(String(localized: "Downloaded from each project’s official GitHub releases and kept up to date automatically."))
                }
            }
            Section {
                ForEach(ExtensionCatalog.entries) { entry in
                    let isInstalled = self.manager.extensions.contains { $0.appStoreSource == entry.appStore && !self.manager.isAppStoreAppMissing($0) }
                    ExtensionCatalogRow(entry: entry, action: .appStore(isInstalled: isInstalled))
                }
            } header: {
                Text(String(localized: "On the App Store"))
            } footer: {
                Text(String(localized: "Kaset adds these automatically after you install them."))
            }
            Section(String(localized: "About Extensions")) {
                Text(String(localized: "Extensions are loaded at launch via the native WebKit extension API. Changes take effect after restarting Kaset.")).foregroundStyle(.secondary)
                Label { Text("Only WebKit-compatible extensions (with a valid **manifest.json**) are supported.", bundle: AppLocalization.bundle) } icon: { Image(systemName: "info.circle") }
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 400)
        .navigationTitle(String(localized: "Extensions"))
        .task { await self.updater.syncAppStoreCopies() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await self.updater.syncAppStoreCopies() }
        }
        .disabled(self.isBusy)
        .alert(self.noticeTitle, isPresented: Binding(get: { self.notice != nil }, set: {
            if !$0 {
                self.notice = nil
            }
        }), presenting: self.notice) { notice in
            if case .restart = notice {
                Button(String(localized: "Later"), role: .cancel) { self.notice = nil }
                Button(String(localized: "Restart Now"), action: self.restartApp).keyboardShortcut(.defaultAction)
            } else {
                Button(String(localized: "OK")) { self.notice = nil }
            }
        } message: { notice in
            switch notice {
            case let .error(message): Text(message)
            case let .restart(subject): Text("\(subject) will take effect after restarting Kaset.")
            }
        }
        .sheet(item: self.$optionsPage) { page in
            NavigationStack {
                ExtensionOptionsView(page: page).id(page.id).frame(minWidth: 600, minHeight: 450).toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button(String(localized: "Done")) { self.optionsPage = nil } }
                }
            }
        }
        .sheet(item: self.$review) { review in
            ExtensionPermissionReviewView(review: review, isApproving: self.isBusy) { self.review = nil } approve: {
                Task { await self.approve(review) }
            }
        }
    }

    private var noticeTitle: String {
        if case .restart = self.notice {
            return String(localized: "Restart Required")
        }
        return String(localized: "Extension Error")
    }

    private var installedSection: some View {
        Section {
            if self.manager.extensions.isEmpty {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "No Extensions Added")).foregroundStyle(.secondary)
                        Text(String(localized: "Add a WebKit-compatible extension to get started.")).font(.caption).foregroundStyle(.tertiary)
                    }
                } icon: {
                    Image(systemName: "puzzlepiece.extension").font(.title2).foregroundStyle(.quaternary)
                }
            }
            ForEach(self.manager.extensions, content: self.extensionRow)
            HStack(spacing: 20) {
                Button(String(localized: "Add Extension…"), systemImage: "plus.circle") { Task { await self.addFolder() } }
                Button(String(localized: "Get Extensions"), systemImage: "arrow.up.forward.app") {
                    if let url = URL(string: "macappstore://apps.apple.com/story/id1377753262") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            .buttonStyle(.link)
        } header: {
            HStack {
                Text(String(localized: "Installed Extensions"))
                Spacer()
                if self.manager.extensions.contains(where: { $0.catalogID != nil }) {
                    Button { Task { await self.checkForUpdates() } } label: {
                        ProgressLabel(isWorking: self.updater.isCheckingForUpdates, title: String(localized: "Check for Updates"))
                    }
                    .buttonStyle(.link)
                    .disabled(self.updater.isCheckingForUpdates)
                }
            }
        } footer: {
            if self.isUpToDate {
                Text(String(localized: "Extensions are up to date."))
            }
        }
    }

    private func extensionRow(_ ext: ManagedExtension) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "puzzlepiece.extension.fill").foregroundStyle(ext.isEnabled ? .blue : .secondary).font(.title3).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(ext.name)
                Text(verbatim: self.status(of: ext)).font(.caption).foregroundStyle(ext.isEnabled ? .green : .secondary)
                if let pending = ext.pendingUpdate {
                    Button(String(localized: "Review Version \(pending.version)…")) { Task { await self.reviewUpdate(of: ext) } }
                        .buttonStyle(.link).font(.caption).foregroundStyle(.orange)
                } else if self.manager.updatedThisSession.contains(ext.id) {
                    Button(String(localized: "Updated. Restart Kaset to apply."), action: self.restartApp).buttonStyle(.link).font(.caption)
                }
            }
            Spacer()
            Toggle(ext.name, isOn: Binding(get: { ext.isEnabled }, set: { _ in Task { await self.toggle(ext) } })).labelsHidden()
            if ext.isEnabled, let page = WebKitManager.shared.extensionPage(forExtensionId: ext.id) {
                Button(String(localized: "Options…")) { self.optionsPage = page }.buttonStyle(.link).help(String(localized: "Configure extension"))
            }
            if ext.appStoreSource == nil || self.manager.isAppStoreAppMissing(ext) {
                Button(role: .destructive) { self.remove(ext) } label: { Image(systemName: "trash").foregroundStyle(.red) }
                    .buttonStyle(.plain)
                    .help(String(localized: "Remove extension"))
                    .accessibilityLabel("Remove \(ext.name)")
            }
        }
    }

    private func status(of ext: ManagedExtension) -> String {
        guard !self.manager.isAppStoreAppMissing(ext) else { return String(localized: "App Store app not found") }
        let status = ext.needsReview ? String(localized: "Review Required") : String(localized: ext.isEnabled ? "Enabled" : "Disabled")
        return [status, ext.version, ext.appStoreSource == nil ? nil : "App Store"].compactMap(\.self).joined(separator: " · ")
    }

    private func toggle(_ ext: ManagedExtension) async {
        guard ext.isEnabled else {
            await self.load { try await self.manager.permissionReview(id: ext.id) }
            return
        }
        self.manager.disableExtension(id: ext.id)
        self.notice = .restart("\"\(ext.name)\"")
    }

    private func reviewUpdate(of ext: ManagedExtension) async {
        await self.load { try await self.manager.updatePermissionReview(id: ext.id) }
    }

    private func install(_ entry: ExtensionCatalogEntry) async {
        await self.install { try await self.updater.installCatalogExtension(entry) }
    }

    private func remove(_ ext: ManagedExtension) {
        do {
            try self.manager.removeExtension(id: ext.id)
            self.notice = .restart("Removing \"\(ext.name)\"")
        } catch {
            self.notice = .error(error.localizedDescription)
        }
    }

    private func addFolder() async {
        let panel = NSOpenPanel()
        panel.title = "Select Extension Folder"
        panel.message = "Select the folder containing the extension's 'manifest.json' file."
        (panel.canChooseDirectories, panel.canChooseFiles, panel.canCreateDirectories, panel.level) = (true, false, false, .modalPanel)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        await self.install { try await self.manager.addExtension(at: url) }
    }

    private func install(_ add: () async throws -> String) async {
        do {
            let id = try await add()
            await self.load { try await self.manager.permissionReview(id: id) }
        } catch is CancellationError {
            return
        } catch {
            self.notice = .error(error.localizedDescription)
        }
    }

    private func load(_ review: () async throws -> ExtensionPermissionReview) async {
        self.isBusy = true
        defer { self.isBusy = false }
        do {
            self.review = try await review()
        } catch {
            self.notice = .error(error.localizedDescription)
        }
    }

    private func approve(_ review: ExtensionPermissionReview) async {
        self.isBusy = true
        defer { self.isBusy = false }
        do {
            try await self.manager.approveExtension(review)
            self.review = nil
            if self.manager.installed(id: review.id)?.isEnabled == true {
                self.notice = .restart("\"\(review.name)\"")
            }
        } catch {
            self.review = nil
            self.notice = .error(error.localizedDescription)
        }
    }

    private func checkForUpdates() async {
        self.isUpToDate = false
        do {
            let found = try await self.updater.checkForUpdates()
            self.isUpToDate = !found && !self.manager.extensions.contains { $0.pendingUpdate != nil }
        } catch {
            self.notice = .error(error.localizedDescription)
        }
    }

    static func restartHelperArguments(pid: Int32, bundleURL: URL) -> [String] {
        ["-c", "pid=\"$1\"; app=\"$2\"; while kill -0 \"$pid\" 2>/dev/null; do sleep 0.05; done; exec /usr/bin/open -n \"$app\"", "kaset-restart", String(pid), bundleURL.path]
    }

    private func restartApp() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = Self.restartHelperArguments(pid: ProcessInfo.processInfo.processIdentifier, bundleURL: Bundle.main.bundleURL)
        do {
            try task.run()
            NSApplication.shared.terminate(nil)
        } catch {
            self.notice = .error(error.localizedDescription)
        }
    }
}
