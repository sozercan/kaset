import AppKit
import SwiftUI

struct NowPlayingTextExportSettingsView: View {
    @State private var settings = SettingsManager.shared
    @State private var exportService = NowPlayingTextExportService.shared
    @State private var saveError: String?

    var body: some View {
        @Bindable var settings = self.settings

        Section {
            Toggle(String(localized: "Write Now Playing to a Text File"), isOn: $settings.nowPlayingTextExportEnabled)
                .help(String(localized: "Keep a text file updated with the track that is playing, for OBS text sources"))

            if self.settings.nowPlayingTextExportEnabled {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "File"))
                            .font(.headline)
                        Text(self.fileDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(String(localized: "Choose File…")) {
                        self.chooseFile()
                    }
                }
                .padding(.vertical, 4)

                TextField(String(localized: "Template"), text: $settings.nowPlayingTextExportTemplate)
                    .help(String(localized: "Placeholders: {title}, {artist}, {album}, {duration}, {state}, {source}, {url}"))

                Toggle(String(localized: "Clear the file when playback stops"), isOn: $settings.nowPlayingTextExportClearOnStop)
                    .help(String(localized: "Write an empty file instead of leaving the last track in it when playback stops"))

                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Preview"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(self.exportService.preview())
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                }
                .padding(.vertical, 4)

                if let error = self.saveError ?? self.exportService.lastWriteError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        } header: {
            Text(String(localized: "Now Playing Text File"))
        } footer: {
            Text(String(localized: "Add the file to OBS as a Text source with \"Read from file\" enabled."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var fileDescription: String {
        if let url = self.exportService.selectedFileURL {
            return url.path
        }
        return String(localized: "No file selected")
    }

    private func chooseFile() {
        let panel = NSSavePanel()
        panel.title = String(localized: "Choose Where to Write Now Playing Text")
        panel.message = String(localized: "Kaset updates this file whenever the track changes.")
        panel.nameFieldStringValue = "now-playing.txt"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.plainText]

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try NowPlayingTextExportService.createFileIfNeeded(at: url)
            let bookmark = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            self.settings.nowPlayingTextExportBookmark = bookmark
            self.saveError = nil
            self.exportService.refresh()
        } catch {
            self.saveError = error.localizedDescription
            DiagnosticsLogger.player.error("Now playing text export bookmark failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
