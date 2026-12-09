import AppKit
import SwiftUI

struct ExtensionsSettingsView: View {
    @State private var model = ExtensionsSettingsModel()

    private var manager: ExtensionsManager {
        self.model.manager
    }

    private static let appStoreExtensionsURL = URL(string: "macappstore://apps.apple.com/story/id1377753262")

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                self.installedSection
                let available = ExtensionCatalog.entries.filter { self.manager.installedExtension(catalogID: $0.id) == nil }
                if !available.isEmpty {
                    self.card(
                        String(localized: "Available Extensions"),
                        caption: String(localized: "Downloaded from each project’s official GitHub releases and kept up to date automatically."),
                        rows: available
                    ) { self.catalogRow($0) }
                }
                self.card(
                    String(localized: "On the App Store"),
                    caption: String(localized: "Kaset adds these automatically after you install them."),
                    rows: ExtensionCatalog.entries
                ) { self.appStoreRow($0) }
                self.aboutSection
            }
            .padding(20)
        }
        .frame(minWidth: 460, minHeight: 400)
        .navigationTitle(String(localized: "Extensions"))
        .task { await self.model.updater.syncAppStoreCopies() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await self.model.updater.syncAppStoreCopies() }
        }
        .disabled(self.model.isBusy)
        .modifier(ExtensionsSettingsPresentations(model: self.model))
    }

    private var installedSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(String(localized: "Installed Extensions")).font(.headline)
                Spacer()
                if self.manager.extensions.contains(where: { $0.catalogID != nil }) {
                    self.checkForUpdatesButton
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 8)
            if let updateCheckMessage = self.model.updateCheckMessage {
                Text(updateCheckMessage).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.bottom, 8)
            }
            if self.manager.extensions.isEmpty {
                self.emptyState
            }
            self.rows(self.manager.extensions) { self.extensionRow($0) }
            HStack(spacing: 20) {
                Button { Task { await self.model.addFolder() } } label: {
                    Label(String(localized: "Add Extension…"), systemImage: "plus.circle").foregroundStyle(.blue)
                }
                Button { Self.appStoreExtensionsURL.map { NSWorkspace.shared.open($0) } } label: {
                    Label(String(localized: "Get Extensions"), systemImage: "arrow.up.forward.app").foregroundStyle(.blue)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .compatGlass(in: .rect(cornerRadius: 14))
    }

    private var emptyState: some View {
        HStack(spacing: 10) {
            Image(systemName: "puzzlepiece.extension").font(.title2).foregroundStyle(.quaternary)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "No Extensions Added")).font(.body).foregroundStyle(.secondary)
                Text(String(localized: "Add a WebKit-compatible extension to get started.")).font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "About Extensions")).font(.headline).padding(.bottom, 2)
            Text(String(localized: "Extensions are loaded at launch via the native WebKit extension API. Changes take effect after restarting Kaset."))
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Image(systemName: "info.circle")
                Text("Only WebKit-compatible extensions (with a valid **manifest.json**) are supported.", bundle: AppLocalization.bundle)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
    }

    private func card<Item: Identifiable>(
        _ title: String,
        caption: String,
        rows items: [Item],
        row: @escaping (Item) -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline).padding(.horizontal, 16).padding(.top, 16)
            Text(caption).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 8)
            self.rows(items, row: row)
        }
        .compatGlass(in: .rect(cornerRadius: 14))
    }

    private func rows<Item: Identifiable>(_ items: [Item], row: @escaping (Item) -> some View) -> some View {
        ForEach(items) { item in
            row(item).padding(.vertical, 12).padding(.horizontal, 16)
            if item.id != items.last?.id {
                Divider().padding(.leading, 16).opacity(0.3)
            }
        }
    }

    private func entryLabel(_ entry: ExtensionCatalogEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: entry.name).font(.body)
            Text(entry.summary).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func appStoreRow(_ entry: ExtensionCatalogEntry) -> some View {
        HStack(spacing: 12) {
            ExtensionIcon(filled: false, isEnabled: false)
            self.entryLabel(entry)
            Spacer()
            if self.manager.extensions.contains(where: { $0.appStoreSource == entry.appStore && !self.manager.isAppStoreAppMissing($0) }) {
                Text(String(localized: "Installed")).font(.caption).foregroundStyle(.secondary)
            } else if let appStoreURL = entry.appStoreURL {
                Button(String(localized: "View in App Store")) { NSWorkspace.shared.open(appStoreURL) }
                    .accessibilityLabel(Text(verbatim: "\(String(localized: "View in App Store")) \(entry.name)"))
            }
        }
    }

    private func catalogRow(_ entry: ExtensionCatalogEntry) -> some View {
        HStack(spacing: 12) {
            ExtensionIcon(filled: false, isEnabled: false)
            VStack(alignment: .leading, spacing: 2) {
                self.entryLabel(entry)
                if let repositoryURL = entry.repositoryURL {
                    Link(destination: repositoryURL) { Text(verbatim: "github.com/\(entry.repository)") }.font(.caption)
                }
            }
            Spacer()
            let isInstalling = self.model.updater.installingCatalogIDs.contains(entry.id)
            Button { Task { await self.model.install(entry) } } label: {
                ProgressLabel(isWorking: isInstalling, title: isInstalling ? String(localized: "Installing…") : String(localized: "Install"))
            }
            .disabled(isInstalling)
            .accessibilityLabel(Text(verbatim: "\(String(localized: "Install")) \(entry.name)"))
        }
    }

    private var checkForUpdatesButton: some View {
        Button { Task { await self.model.checkForUpdates() } } label: {
            ProgressLabel(isWorking: self.model.updater.isCheckingForUpdates, title: String(localized: "Check for Updates"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.blue)
        .disabled(self.model.updater.isCheckingForUpdates)
    }

    private func statusText(for ext: ManagedExtension) -> String {
        if self.manager.isAppStoreAppMissing(ext) {
            return String(localized: "App Store app not found")
        }
        let status = ext.needsReview ? String(localized: "Review Required") : String(localized: ext.isEnabled ? "Enabled" : "Disabled")
        return [status, ext.version, ext.appStoreSource == nil ? nil : "App Store"].compactMap(\.self).joined(separator: " · ")
    }

    private func extensionRow(_ ext: ManagedExtension) -> some View {
        HStack(spacing: 12) {
            ExtensionIcon(filled: true, isEnabled: ext.isEnabled)
            VStack(alignment: .leading, spacing: 2) {
                Text(ext.name).font(.body)
                Text(verbatim: self.statusText(for: ext)).font(.caption).foregroundStyle(ext.isEnabled ? .green : .secondary)
                self.updateNotice(for: ext)
            }
            Spacer()
            Toggle(ext.name, isOn: Binding(get: { ext.isEnabled }, set: { _ in Task { await self.model.toggle(ext) } })).labelsHidden()
            if ext.isEnabled, let page = WebKitManager.shared.extensionPage(forExtensionId: ext.id) {
                Button(String(localized: "Options…")) { self.model.optionsPage = page }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
                    .help(String(localized: "Configure extension"))
            }
            if ext.appStoreSource == nil || self.manager.isAppStoreAppMissing(ext) {
                Button(role: .destructive) { self.model.remove(ext) } label: { Image(systemName: "trash").foregroundStyle(.red) }
                    .buttonStyle(.plain)
                    .help(String(localized: "Remove extension"))
                    .accessibilityLabel("Remove \(ext.name)")
            }
        }
    }

    @ViewBuilder
    private func updateNotice(for ext: ManagedExtension) -> some View {
        if let pendingUpdate = ext.pendingUpdate {
            Button(String(localized: "Review Version \(pendingUpdate.version)…")) {
                Task { await self.model.reviewUpdate(of: ext) }
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.orange)
        } else if self.manager.updatedThisSession.contains(ext.id) {
            Button(String(localized: "Updated. Restart Kaset to apply."), action: self.model.restartApp)
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.blue)
        }
    }
}

private struct ExtensionsSettingsPresentations: ViewModifier {
    @Bindable var model: ExtensionsSettingsModel

    func body(content: Content) -> some View {
        content
            .alert(String(localized: "Extension Error"), isPresented: self.isPresented(\.extensionError)) {
                Button(String(localized: "OK")) { self.model.extensionError = nil }
            } message: {
                Text(self.model.extensionError ?? "")
            }
            .alert("Restart Required", isPresented: self.isPresented(\.restartPrompt)) {
                Button(String(localized: "Later"), role: .cancel) { self.model.restartPrompt = nil }
                Button(String(localized: "Restart Now"), action: self.model.restartApp).keyboardShortcut(.defaultAction)
            } message: {
                Text("\(self.model.restartPrompt ?? "") will take effect after restarting Kaset.")
            }
            .sheet(item: self.$model.optionsPage) { page in
                NavigationStack {
                    ExtensionOptionsView(page: page)
                        .id(page.id)
                        .frame(minWidth: 600, minHeight: 450)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(String(localized: "Done")) { self.model.optionsPage = nil }
                            }
                        }
                }
            }
            .sheet(item: self.$model.permissionReview) { review in
                ExtensionPermissionReviewView(review: review, isApproving: self.model.isBusy) {
                    self.model.permissionReview = nil
                } approve: {
                    Task { await self.model.approve(review) }
                }
            }
    }

    private func isPresented(_ keyPath: ReferenceWritableKeyPath<ExtensionsSettingsModel, String?>) -> Binding<Bool> {
        Binding(get: { self.model[keyPath: keyPath] != nil }, set: {
            if !$0 {
                self.model[keyPath: keyPath] = nil
            }
        })
    }
}

private struct ExtensionIcon: View {
    let filled: Bool
    let isEnabled: Bool

    var body: some View {
        Image(systemName: self.filled ? "puzzlepiece.extension.fill" : "puzzlepiece.extension")
            .foregroundStyle(self.isEnabled ? .blue : .secondary)
            .font(.title3)
            .frame(width: 28)
    }
}

private struct ProgressLabel: View {
    let isWorking: Bool
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            if self.isWorking {
                ProgressView().controlSize(.small)
            }
            Text(self.title)
        }
    }
}
