import Foundation

@MainActor
final class ScrobbleQueue {
    static let maxAge: TimeInterval = 14 * 24 * 60 * 60
    static let batchSize = 50

    private(set) var pendingTracks: [ScrobbleTrack] = []
    private let fileURL: URL
    private let logger = DiagnosticsLogger.scrobbling

    var count: Int {
        self.pendingTracks.count
    }

    var isEmpty: Bool {
        self.pendingTracks.isEmpty
    }

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Kaset")) {
        self.fileURL = directory.appending(path: "scrobble-queue.json")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? Data(contentsOf: self.fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let tracks = (try? decoder.decode([ScrobbleTrack].self, from: data)) ?? []
        self.pendingTracks = tracks.filter { !$0.artist.isEmpty && !["", "Loading..."].contains($0.title) }
    }

    func enqueue(_ track: ScrobbleTrack) {
        self.pendingTracks.append(track)
        self.save()
    }

    func flush(to services: [any ScrobbleServiceProtocol]) async {
        let cutoff = Date().addingTimeInterval(-Self.maxAge)
        self.remove { $0.timestamp < cutoff }
        let batch = Array(self.pendingTracks.prefix(Self.batchSize))
        guard !batch.isEmpty else { return }
        var accepted = Set<UUID>()
        for service in services {
            do {
                let results = try await service.scrobble(batch)
                accepted.formUnion(results.filter(\.accepted).map(\.track.id))
                for result in results where !result.accepted {
                    self.logger.warning("\(service.serviceName) rejected \(result.track.title): \(result.errorMessage ?? "unknown reason")")
                }
            } catch is CancellationError {
                return
            } catch {
                self.logger.error("\(service.serviceName) flush failed: \(error.localizedDescription)")
            }
        }
        self.remove { accepted.contains($0.id) }
    }

    private func remove(where shouldRemove: (ScrobbleTrack) -> Bool) {
        let before = self.pendingTracks.count
        self.pendingTracks.removeAll(where: shouldRemove)
        if self.pendingTracks.count != before {
            self.save()
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        do {
            try encoder.encode(self.pendingTracks).write(to: self.fileURL, options: .atomic)
        } catch {
            self.logger.error("Failed to save scrobble queue: \(error.localizedDescription)")
        }
    }
}
