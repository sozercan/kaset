import Foundation
import Observation

@MainActor
@Observable
final class YouTubeSearchHistoryStore {
    static let shared = YouTubeSearchHistoryStore()
    static let maxEntries = 50

    private static let unownedKey = "com.kaset.youtube.searchHistory"

    private(set) var entries: [YouTubeSearchQuery] = []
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

    func record(_ query: YouTubeSearchQuery) {
        self.save([query] + self.entries.filter { $0 != query })
    }

    func remove(_ query: YouTubeSearchQuery) {
        self.save(self.entries.filter { $0 != query })
    }

    func clear() {
        self.save([])
    }

    private func save(_ entries: [YouTubeSearchQuery]) {
        guard self.owner.storageID != nil else { return }
        self.entries = Array(entries.prefix(Self.maxEntries))
        self.write(self.entries, for: self.owner)
    }

    private func write(_ entries: [YouTubeSearchQuery], for owner: LocalDataOwner) {
        guard let key = self.key(for: owner) else { return }
        self.defaults.set(entries.prefix(Self.maxEntries).map(\.text), forKey: key)
    }

    private func adoptUnownedEntries(for owner: LocalDataOwner) -> Bool {
        guard owner.storageID != nil, let unowned = self.defaults.stringArray(forKey: Self.unownedKey) else { return false }
        let owned = self.read(owner)
        self.write(owned + unowned.compactMap(YouTubeSearchQuery.init).filter { !owned.contains($0) }, for: owner)
        self.defaults.removeObject(forKey: Self.unownedKey)
        return true
    }

    private func read(_ owner: LocalDataOwner) -> [YouTubeSearchQuery] {
        (self.key(for: owner).flatMap(self.defaults.stringArray) ?? []).compactMap(YouTubeSearchQuery.init)
    }

    private func key(for owner: LocalDataOwner) -> String? {
        owner.storageID.map { "\(Self.unownedKey).\($0)" }
    }
}
