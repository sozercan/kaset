import FoundationModels
import SwiftUI

@available(macOS 26.0, *)
struct IntelligenceSettingsView: View {
    private struct Status {
        let icon: String
        let color: Color
        let title: String
        let detail: String
    }

    @State private var aiService = FoundationModelsService.shared

    var body: some View {
        Form {
            self.statusSection

            Section {
                Toggle("Enable AI Features", isOn: Binding(
                    get: { !self.aiService.isDisabledByUser },
                    set: { self.aiService.isDisabledByUser = !$0 }
                ))
                .disabled(self.aiService.availability != .available)

                Text(String(localized: "When enabled, Kaset can add richer queue analysis, AI-powered playlist refinement, and lyrics explanations."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            self.commandBarSection

            Section {
                Button(String(localized: "Refresh AI Status")) {
                    self.aiService.refreshAvailability()
                }

                Text(String(localized: "Kaset creates fresh AI sessions per request. Refresh the status if Apple Intelligence finishes downloading or becomes available while the app is open."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 400, minHeight: 300)
        .localizedNavigationTitle("Intelligence")
    }

    private var statusSection: some View {
        Section {
            let status = self.status
            HStack {
                Image(systemName: status.icon)
                    .foregroundStyle(status.color)
                    .font(.system(size: 24))
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title)
                        .font(.headline)
                    Text(status.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 4)

            if let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.AppleIntelligence") {
                Link(destination: settingsURL) {
                    HStack {
                        Text(String(localized: "Apple Intelligence & Siri Settings"))
                        Spacer()
                        Image(systemName: "arrow.up.forward.square")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text(String(localized: "Apple Intelligence"))
        } footer: {
            Text(String(localized: "AI responses follow your system language settings."))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private var commandBarSection: some View {
        Section {
            HStack {
                Image(systemName: "command")
                    .foregroundStyle(.secondary)
                Text(String(localized: "Command Bar"))
                Spacer()
                Text(String(localized: "⌘K"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }

            Text(String(localized: "Open the command bar to control music with natural language. Try saying \"play something chill\" or \"add jazz to queue\"."))
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(String(localized: "The command bar stays available even if Apple Intelligence is off, with AI enhancing only the richer interpretations and summaries."))
                .font(.caption)
                .foregroundStyle(.tertiary)
        } header: {
            Text(String(localized: "Command Bar"))
        }
    }

    private var status: Status {
        switch self.aiService.availability {
        case .available:
            Status(
                icon: "sparkles",
                color: .purple,
                title: String(localized: "Available"),
                detail: String(localized: "Apple Intelligence is ready to use")
            )
        case .unavailable(.deviceNotEligible):
            Status(
                icon: "desktopcomputer.trianglebadge.exclamationmark",
                color: .orange,
                title: String(localized: "Not Supported"),
                detail: String(localized: "This Mac doesn't support Apple Intelligence. An Apple Silicon Mac is required.")
            )
        case .unavailable(.modelNotReady):
            Status(
                icon: "arrow.down.circle",
                color: .orange,
                title: String(localized: "Downloading"),
                detail: String(localized: "Apple Intelligence is downloading. This may take a few minutes.")
            )
        case .unavailable(.appleIntelligenceNotEnabled):
            Status(
                icon: "gearshape.circle",
                color: .orange,
                title: String(localized: "Not Enabled"),
                detail: String(localized: "Enable Apple Intelligence in System Settings to use AI features.")
            )
        default:
            Status(
                icon: "exclamationmark.triangle.fill",
                color: .orange,
                title: String(localized: "Unavailable"),
                detail: String(localized: "Apple Intelligence is currently unavailable.")
            )
        }
    }
}
