import AppKit
import SwiftUI

struct QueueFooterIconButton: View {
    let systemImage: String
    let helpText: String
    let accessibilityLabel: String
    var isEnabled = true
    var tint: Color = .secondary
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            Image(systemName: self.systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(self.tint)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.plain)
        .disabled(!self.isEnabled)
        .opacity(self.isEnabled ? 1 : 0.45)
        .help(self.helpText)
        .accessibilityLabel(self.accessibilityLabel)
    }
}

struct QueueFooterActions: View {
    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService
    @State private var isSavingPlaylist = false

    var body: some View {
        let player = self.playerService
        let hasQueue = !player.queueEntries.isEmpty
        HStack(spacing: 0) {
            self.history
            Spacer(minLength: 16)
            QueueFooterIconButton(
                systemImage: "shuffle",
                helpText: String(localized: "Shuffle the queue, keeping the current song first."),
                accessibilityLabel: String(localized: "Shuffle"),
                isEnabled: hasQueue,
                action: player.shuffleQueue
            )
            Spacer()
            self.saveButton
            Spacer()
            QueueFooterIconButton(
                systemImage: "trash",
                helpText: String(localized: "Clear the entire queue and stop playback."),
                accessibilityLabel: String(localized: "Clear Queue"),
                isEnabled: hasQueue,
                tint: .red
            ) {
                let intent = player.beginMusicPlaybackIntent()
                Task { await player.stopAndClearQueue(intent: intent) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var saveButton: some View {
        QueueFooterIconButton(
            systemImage: "text.badge.plus",
            helpText: self.isSavingPlaylist
                ? String(localized: "Saving queue as playlist…")
                : String(localized: "Save the current queue as a new private playlist."),
            accessibilityLabel: String(localized: "Save to Playlist"),
            isEnabled: self.authService.hasPersonalAccount && !self.playerService.queueEntries.isEmpty
                && !self.isSavingPlaylist && self.playerService.ytMusicClient != nil,
            action: self.promptForPlaylistTitle
        )
        .accessibilityIdentifier(AccessibilityID.Queue.saveToPlaylistButton)
    }

    private var history: some View {
        let player = self.playerService
        return HStack(spacing: 8) {
            QueueFooterIconButton(
                systemImage: "arrow.uturn.backward",
                helpText: String(localized: "Undo the last queue change."),
                accessibilityLabel: String(localized: "Undo"),
                isEnabled: player.queueEditor.canUndo
            ) {
                let intent = player.beginMusicPlaybackIntent()
                Task { await player.queueEditor.undoQueue(intent: intent) }
            }
            QueueFooterIconButton(
                systemImage: "arrow.uturn.forward",
                helpText: String(localized: "Redo the last undone queue change."),
                accessibilityLabel: String(localized: "Redo"),
                isEnabled: player.queueEditor.canRedo
            ) {
                let intent = player.beginMusicPlaybackIntent()
                Task { await player.queueEditor.redoQueue(intent: intent) }
            }
        }
    }

    private func promptForPlaylistTitle() {
        let songs = self.playerService.queue
        let owner = self.playerService.library.accountMutationOwner
        let alert = Self.alert("Save Queue to Playlist", "Create a private playlist with all \(songs.count) songs from your queue.", buttons: ["Save", "Cancel"])
        let titleField = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        titleField.placeholderString = "Playlist name"
        alert.accessoryView = titleField
        let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else { return }
            let title = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else {
                Self.alert("Save Failed", "Playlist name is required.", style: .warning).runModal()
                return
            }
            Task { await self.save(title: title, songs: songs, owner: owner) }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            handleResponse(alert.runModal())
        }
    }

    private func save(title: String, songs: [Song], owner: MusicAccountMutationOwner) async {
        guard self.authService.hasPersonalAccount, self.playerService.acceptsAccountMutationOwner(owner), !self.isSavingPlaylist else { return }
        self.isSavingPlaylist = true
        defer { self.isSavingPlaylist = false }
        do {
            _ = try await self.playerService.library.saveQueueAsPlaylist(title: title, songs: songs, owner: owner)
            Self.alert("Playlist Saved", "\"\(title)\" was created with \(songs.count) songs.").runModal()
        } catch {
            DiagnosticsLogger.ui.error("Failed to save queue as playlist: \(error.localizedDescription)")
            Self.alert("Save Failed", "Unable to save queue as playlist. Please try again.", style: .warning).runModal()
        }
    }

    private static func alert(_ title: String, _ message: String, style: NSAlert.Style = .informational, buttons: [String] = ["OK"]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = style
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert
    }
}
