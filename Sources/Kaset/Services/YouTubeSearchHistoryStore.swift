import Foundation
import Observation

@MainActor
@Observable
final class YouTubeSearchHistoryStore {
    static let shared = YouTubeSearchHistoryStore()
    static let maxEntries = 50

    private static let unownedKey = "com.kaset.youtube.searchHistory"

    private(set) var entries: [String] = []
    private var owner = LocalDataOwner.unknown
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func activate(_ owner: LocalDataOwner, adoptsUnowned: Bool) {
        let adopted = adoptsUnowned && self.adoptUnownedEntries(for: owner)
        guard adopted || owner != self.owner else { return }
        self.owner = owner
        self.entries = self.read(owner)
    }

    func record(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        self.save([trimmed] + self.entries.filter { !Self.matches($0, trimmed) })
    }

    func remove(_ query: String) {
        self.save(self.entries.filter { !Self.matches($0, query) })
    }

    func clear() {
        self.save([])
    }

    static func matches(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(rhs.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }

    private func save(_ entries: [String]) {
        guard let key = self.key(for: self.owner) else { return }
        self.entries = Array(entries.prefix(Self.maxEntries))
        self.defaults.set(self.entries, forKey: key)
    }

    private func adoptUnownedEntries(for owner: LocalDataOwner) -> Bool {
        guard let key = self.key(for: owner), let unowned = self.defaults.stringArray(forKey: Self.unownedKey) else { return false }
        let owned = self.read(owner)
        let merged = owned + unowned.filter { entry in !owned.contains { Self.matches($0, entry) } }
        self.defaults.set(Array(merged.prefix(Self.maxEntries)), forKey: key)
        self.defaults.removeObject(forKey: Self.unownedKey)
        return true
    }

    private func read(_ owner: LocalDataOwner) -> [String] {
        self.key(for: owner).flatMap(self.defaults.stringArray) ?? []
    }

    private func key(for owner: LocalDataOwner) -> String? {
        owner.storageID.map { "\(Self.unownedKey).\($0)" }
    }
}
