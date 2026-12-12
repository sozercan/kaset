import SwiftUI

struct ScrobblingSettingsView: View {
    @Environment(ScrobblingCoordinator.self) private var coordinator

    var body: some View {
        Form {
            if self.coordinator.services.isEmpty {
                Section {
                    ContentUnavailableView("No Scrobbling Services", systemImage: "music.note.list", description: Text(String(localized: "No scrobbling services are available to configure.")))
                }
            }
            ForEach(self.coordinator.services, id: \.serviceName) { ScrobbleServiceRow(service: $0) }
        }
        .formStyle(.grouped)
        .frame(minWidth: 400, minHeight: 300)
        .localizedNavigationTitle("Scrobbling")
    }
}

struct ScrobbleServiceRow: View {
    let service: any ScrobbleServiceProtocol
    @State private var settings = SettingsManager.shared
    @State private var isAuthenticating = false

    var body: some View {
        Section(self.service.serviceName) {
            Toggle(isOn: Binding(get: { self.settings.isServiceEnabled(self.service.serviceName) }, set: { self.settings.setServiceEnabled(self.service.serviceName, $0) })) {
                let format = String(localized: String.LocalizationValue("Enable %@ Scrobbling"), bundle: AppLocalization.bundle)
                Text(String(format: format, locale: self.settings.contentLanguage.locale, self.service.serviceName as CVarArg))
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Account")).font(.headline)
                    Text(self.statusText).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                self.connectionButton
            }
            .padding(.vertical, 4)
        }
    }

    private var statusText: String {
        switch self.service.authState {
        case .disconnected: String(localized: "Not connected")
        case .authenticating: String(localized: "Waiting for authorization…")
        case let .connected(username): String(localized: "Connected as \(username)")
        case let .error(message): String(localized: "Error: \(message)")
        }
    }

    @ViewBuilder
    private var connectionButton: some View {
        switch self.service.authState {
        case .disconnected, .error:
            Button(String(localized: "Connect")) { Task { await self.authenticate() } }.disabled(self.isAuthenticating)
        case .authenticating:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Button(String(localized: "Cancel")) { Task { await self.service.disconnect() } }
            }
        case .connected:
            Button(String(localized: "Disconnect")) { Task { await self.service.disconnect() } }
        }
    }

    private func authenticate() async {
        self.isAuthenticating = true
        defer { self.isAuthenticating = false }
        do {
            try await self.service.authenticate()
        } catch {
            DiagnosticsLogger.scrobbling.error("Auth failed for \(self.service.serviceName): \(error.localizedDescription)")
        }
    }
}
