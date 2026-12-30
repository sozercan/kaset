import SwiftUI

extension [QueueEntry] {
    var indexedQueueIDs: some RandomAccessCollection<(index: Int, id: UUID)> {
        self.indices.lazy.map { (index: $0, id: self[$0].id) }
    }
}

struct QueueList: View {
    let isEditable: Bool

    @Environment(PlayerService.self) private var playerService

    var body: some View {
        let entries = self.playerService.queueEntries
        if entries.isEmpty {
            self.emptyState
        } else {
            let currentID = self.playerService.queueEntryIDOwningCurrentPlayback
            List {
                ForEach(entries.indexedQueueIDs, id: \.id) { index, id in
                    self.row(entries[index], index: index, isCurrent: id == currentID)
                }
                .onMove(perform: self.moveAction)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .accessibilityIdentifier(AccessibilityID.Queue.scrollView)
        }
    }

    private func row(_ entry: QueueEntry, index: Int, isCurrent: Bool) -> some View {
        QueueRow(entry: entry, index: index, isCurrent: isCurrent)
            .moveDisabled(!self.isEditable || isCurrent)
            .swipeActions {
                if self.isEditable, !isCurrent {
                    Button(role: .destructive) {
                        self.playerService.queueEditor.removeFromQueue(entryIDs: [entry.id])
                    } label: {
                        Label(String(localized: "Remove from Queue"), systemImage: "minus.circle")
                    }
                }
            }
            .accessibilityIdentifier(AccessibilityID.Queue.row(index: index))
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    private var moveAction: ((IndexSet, Int) -> Void)? {
        guard self.isEditable else { return nil }
        return { self.move($0, to: $1) }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "list.bullet")
                .windowFont(size: 40)
                .foregroundStyle(.artworkTertiary)
            Text(String(localized: "No Queue"))
                .windowFont(.headline)
                .foregroundStyle(.artworkSecondary)
            Text(String(localized: "Play songs from a playlist or album to build your queue."))
                .windowFont(.subheadline)
                .foregroundStyle(.artworkTertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier(AccessibilityID.Queue.emptyState)
    }

    private func move(_ source: IndexSet, to destination: Int) {
        let entries = self.playerService.queueEntries
        guard source.count == 1, let from = source.first, let entry = entries[safe: from],
              destination != from, destination != from + 1
        else { return }
        self.playerService.queueEditor.reorderQueue(entryID: entry.id, before: entries[safe: destination]?.id)
    }

    static func play(_ entryID: UUID, on player: PlayerService) {
        let reservation = player.reserveMusicPlaybackIntent()
        Task {
            guard let intent = player.claimMusicPlaybackIntent(reservation, queueEntryID: entryID) else { return }
            await player.playFromQueue(entryID: entryID, intent: intent)
        }
    }
}
