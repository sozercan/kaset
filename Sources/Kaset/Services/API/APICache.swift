import CryptoKit
import Foundation

@MainActor
final class APICache {
    static let shared = APICache()

    enum TTL {
        static let home: TimeInterval = 5 * 60
        static let playlist: TimeInterval = 30 * 60
        static let artist: TimeInterval = 60 * 60
        static let search: TimeInterval = 2 * 60
        static let library: TimeInterval = 5 * 60
        static let lyrics: TimeInterval = 24 * 60 * 60
        static let songMetadata: TimeInterval = 30 * 60
    }

    static let mutationPrefixes = ["browse:", "next:", "like:", "playlist/get_add_to_playlist:"]

    private struct Entry {
        let value: any Sendable
        let requestedAt: ContinuousClock.Instant
        let expiresAt: ContinuousClock.Instant
        var lastAccessed: ContinuousClock.Instant
    }

    private static let maxEntries = 50

    private var entries: [String: Entry] = [:]
    private var invalidations: [String: ContinuousClock.Instant] = [:]

    var count: Int {
        self.entries.count
    }

    func get<Value: Sendable>(_ key: String, as _: Value.Type = Value.self) -> Value? {
        guard var entry = self.entries[key] else { return nil }
        let now = ContinuousClock.now
        guard entry.expiresAt > now else {
            self.entries[key] = nil
            return nil
        }
        entry.lastAccessed = now
        self.entries[key] = entry
        return entry.value as? Value
    }

    func set(_ key: String, _ value: some Sendable, ttl: TimeInterval, requestedAt: ContinuousClock.Instant = .now) {
        let invalidated = self.invalidations.contains { key.hasPrefix($0.key) && $0.value >= requestedAt }
        guard !invalidated, (self.entries[key]?.requestedAt ?? requestedAt) <= requestedAt else { return }
        let now = ContinuousClock.now
        self.entries = self.entries.filter { $0.value.expiresAt > now }
        if self.entries[key] == nil, self.entries.count >= Self.maxEntries,
           let oldest = self.entries.min(by: { $0.value.lastAccessed < $1.value.lastAccessed })?.key
        {
            self.entries[oldest] = nil
        }
        self.entries[key] = Entry(value: value, requestedAt: requestedAt, expiresAt: now + .seconds(ttl), lastAccessed: now)
    }

    func invalidateAll() {
        self.invalidate(matching: "")
    }

    func invalidate(matching prefix: String) {
        self.entries = self.entries.filter { !$0.key.hasPrefix(prefix) }
        self.invalidations[prefix] = .now
    }

    func invalidateMutationCaches() {
        Self.mutationPrefixes.forEach(self.invalidate(matching:))
    }

    static func key(endpoint: String, body: JSON, scope: String) -> String? {
        guard var data = try? body.data() else { return nil }
        data.append(0)
        data.append(Data(scope.utf8))
        let hash = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
        return "\(endpoint):\(hash)"
    }
}
