import Foundation

@MainActor
final class QueueMetadataEnricher {
    static let maxAttempts = 3

    var initialDelay: Duration = .seconds(2)
    var retryDelay: Duration = .seconds(30)

    private unowned let player: PlayerService
    private var attempts: [UUID: Int] = [:]
    private var task: Task<Void, Never>?

    init(player: PlayerService) {
        self.player = player
    }

    func queueDidChange() {
        self.attempts.removeAll()
        self.schedule()
    }

    func schedule(after delay: Duration? = nil) {
        self.task?.cancel()
        self.task = nil
        guard self.player.ytMusicClient != nil, !self.pendingEntries().isEmpty else { return }
        let delay = delay ?? self.initialDelay
        self.task = Task { [player = self.player] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            await player.enricher.run()
        }
    }

    private func pendingEntries() -> [QueueEntry] {
        self.player.queueEntries.filter {
            QueueSongMetadata.needsEnrichment($0.song) && self.attempts[$0.id, default: 0] < Self.maxAttempts
        }
    }

    private func run() async {
        guard let client = self.player.ytMusicClient else { return }
        let entries = self.pendingEntries()
        for entry in entries {
            self.attempts[entry.id, default: 0] += 1
            let response = try? await client.getSong(videoId: entry.song.videoId)
            guard !Task.isCancelled else { return }
            if let response {
                self.player.playbackQueue.updateSong(id: entry.id) { song in
                    guard song.videoId == entry.song.videoId, QueueSongMetadata.needsEnrichment(song) else { return song }
                    return QueueSongMetadata.merging(current: song, response: response, includesAccountMetadata: false)
                }
            }
            if entries.count > 1 {
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        self.player.session.saveSoon()
        self.schedule(after: self.retryDelay)
    }
}
