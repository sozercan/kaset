import SwiftUI

struct QueueView: View {
    @Environment(PlayerService.self) private var playerService

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text(String(localized: "Up Next"))
                        .windowFont(.headline)
                    Spacer()
                    if self.playerService.queueEntries.count > 1 {
                        Button(String(localized: "Clear")) { self.playerService.clearQueue() }
                            .windowFont(.subheadline)
                            .foregroundStyle(.red)
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(AccessibilityID.Queue.clearButton)
                    }
                    Button {
                        self.playerService.presentation.toggleQueueDisplayMode()
                    } label: {
                        Label(String(localized: "Edit"), systemImage: "square.and.pencil")
                            .windowFont(size: 12)
                            .foregroundStyle(.artworkSecondary)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Open queue in side panel"))
                    .accessibilityLabel(String(localized: "Open queue in side panel"))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                Divider().opacity(0.3)
                QueueList(isEditable: false)
            }
            .frame(width: 280)
            .compatGlass(interactive: true, in: .rect(cornerRadius: 20))
        }
        .compatGlassTransition(.materialize)
        .accessibilityIdentifier(AccessibilityID.Queue.container)
    }
}

#Preview("Queue View") {
    QueueView()
        .environment(PlayerService())
        .environment(FavoritesManager.shared)
        .frame(height: 600)
}
