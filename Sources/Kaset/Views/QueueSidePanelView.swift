import SwiftUI

struct QueueSidePanelView: View {
    @Environment(PlayerService.self) private var playerService
    @Environment(\.deepColorTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            self.header
            Divider().opacity(0.3)
            QueueList(isEditable: true)
            Divider().opacity(0.3)
            QueueFooterActions()
        }
        .frame(width: 400)
        .background(self.theme?.glassFill ?? .clear)
        .background(.regularMaterial)
        .clipShape(.rect(cornerRadius: 20))
        .accessibilityIdentifier(AccessibilityID.Queue.container)
    }

    private var header: some View {
        HStack {
            Text(String(localized: "Up Next"))
                .windowFont(.headline)
            Spacer()
            Text("\(self.playerService.queueEntries.count) songs", comment: "Queue song count")
                .windowFont(.caption)
                .foregroundStyle(.artworkSecondary)
            QueueFooterIconButton(
                systemImage: "arrow.triangle.merge",
                helpText: String(localized: "Remove Duplicates: delete repeated songs from the queue and keep the first occurrence of each."),
                accessibilityLabel: String(localized: "Remove Duplicates"),
                isEnabled: self.playerService.queueHasDuplicateEntries
            ) {
                self.playerService.queueEditor.removeDuplicateQueueEntries()
            }
            .accessibilityIdentifier(AccessibilityID.Queue.removeDuplicatesButton)
            Button {
                self.playerService.presentation.toggleQueueDisplayMode()
            } label: {
                Label(String(localized: "Done"), systemImage: "checkmark")
                    .windowFont(size: 12)
                    .foregroundStyle(.artworkSecondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Close side panel"))
            .accessibilityLabel(String(localized: "Close side panel"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

#Preview("Queue Side Panel") {
    QueueSidePanelView()
        .environment(PlayerService())
        .environment(FavoritesManager.shared)
        .frame(height: 600)
}
