import AppKit
import SwiftUI

struct ExtensionCatalogRow: View {
    enum Action {
        case appStore(isInstalled: Bool)
        case install(isInstalling: Bool, perform: () -> Void)
    }

    let entry: ExtensionCatalogEntry
    let action: Action

    var body: some View {
        HStack {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: self.entry.name)
                    Text(self.entry.summary).font(.caption).foregroundStyle(.secondary)
                    if case .install = self.action, let url = URL(string: "https://github.com/\(self.entry.repository)") {
                        Link(destination: url) { Text(verbatim: "github.com/\(self.entry.repository)") }.font(.caption)
                    }
                }
            } icon: {
                Image(systemName: "puzzlepiece.extension").foregroundStyle(.secondary)
            }
            Spacer()
            self.accessory
        }
    }

    @ViewBuilder
    private var accessory: some View {
        switch self.action {
        case .appStore(isInstalled: true):
            Text(String(localized: "Installed")).font(.caption).foregroundStyle(.secondary)
        case .appStore:
            if let url = URL(string: "macappstore://apps.apple.com/app/id\(self.entry.appStoreID)") {
                Button(String(localized: "View in App Store")) { NSWorkspace.shared.open(url) }
                    .accessibilityLabel(Text(verbatim: "\(String(localized: "View in App Store")) \(self.entry.name)"))
            }
        case let .install(isInstalling, perform):
            Button(action: perform) {
                ProgressLabel(isWorking: isInstalling, title: isInstalling ? String(localized: "Installing…") : String(localized: "Install"))
            }
            .disabled(isInstalling)
            .accessibilityLabel(Text(verbatim: "\(String(localized: "Install")) \(self.entry.name)"))
        }
    }
}
