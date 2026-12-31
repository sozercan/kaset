import Foundation

@MainActor
final class ScrobbleQueue {
    static let maxAge: TimeInterval = 14 * 24 * 60 * 60
    static let batchSize = 50

    private struct Entry: Codable {
        private enum CodingKeys: String, CodingKey {
            case pendingServices
        }

        let track: ScrobbleTrack
        var pendingServices: Set<String>

        init(track: ScrobbleTrack, pendingServices: Set<String>) {
            self.track = track
            self.pendingServices = pendingServices
        }

        init(from decoder: any Decoder) throws {
            self.track = try ScrobbleTrack(from: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.pendingServices = try container.decodeIfPresent(Set<String>.self, forKey: .pendingServices) ?? ["Last.fm"]
        }

        func encode(to encoder: any Encoder) throws {
            try self.track.encode(to: encoder)
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(self.pendingServices, forKey: .pendingServices)
        }
    }

    private var entries: [Entry] = []
    private let fileURL: URL
    private let logger = DiagnosticsLogger.scrobbling

    var pendingTracks: [ScrobbleTrack] {
        self.entries.map(\.track)
    }

    var count: Int {
        self.entries.count
    }

    var isEmpty: Bool {
        self.entries.isEmpty
    }

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Kaset")) {
        self.fileURL = directory.appending(path: "scrobble-queue.json")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? Data(contentsOf: self.fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        self.entries = (try? decoder.decode([Entry].self, from: data)) ?? []
    }

    func enqueue(_ track: ScrobbleTrack, for services: Set<String>) {
        guard !services.isEmpty else { return }
        self.entries.append(Entry(track: track, pendingServices: services))
        self.save()
    }

    func flush(to services: [any ScrobbleServiceProtocol]) async {
        let cutoff = Date().addingTimeInterval(-Self.maxAge)
        self.remove { $0.track.timestamp < cutoff }
        for service in services {
            let name = service.serviceName
            let batch = Array(self.entries.lazy.filter { $0.pendingServices.contains(name) }.map(\.track).prefix(Self.batchSize))
            guard !batch.isEmpty else { continue }
            do {
                let results = try await service.scrobble(batch)
                self.settle(results, for: name)
                for result in results where !result.accepted {
                    self.logger.warning("\(name) rejected \(result.track.title): \(result.errorMessage ?? "unknown reason")")
                }
            } catch is CancellationError {
                return
            } catch {
                self.logger.error("\(name) flush failed: \(error.localizedDescription)")
            }
        }
    }

    private func settle(_ results: [ScrobbleResult], for serviceName: String) {
        let settled = Set(results.filter { $0.accepted || $0.isPermanent }.map(\.track.id))
        guard !settled.isEmpty else { return }
        for index in self.entries.indices where settled.contains(self.entries[index].track.id) {
            self.entries[index].pendingServices.remove(serviceName)
        }
        self.entries.removeAll(where: \.pendingServices.isEmpty)
        self.save()
    }

    private func remove(where shouldRemove: (Entry) -> Bool) {
        let before = self.entries.count
        self.entries.removeAll(where: shouldRemove)
        if self.entries.count != before {
            self.save()
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        do {
            try encoder.encode(self.entries).write(to: self.fileURL, options: .atomic)
        } catch {
            self.logger.error("Failed to save scrobble queue: \(error.localizedDescription)")
        }
    }
}
