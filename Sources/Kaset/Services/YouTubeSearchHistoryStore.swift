import Foundation

struct YouTubeSearchHistoryStore: @unchecked Sendable {
    static let maxEntries = 50

    private static let key = "com.kaset.youtube.searchHistory"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var entries: [String] {
        self.defaults.stringArray(forKey: Self.key) ?? []
    }

    func record(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updated = self.entries.filter { !Self.matches($0, trimmed) }
        updated.insert(trimmed, at: 0)
        self.defaults.set(Array(updated.prefix(Self.maxEntries)), forKey: Self.key)
    }

    func remove(_ query: String) {
        self.defaults.set(self.entries.filter { !Self.matches($0, query) }, forKey: Self.key)
    }

    func clear() {
        self.defaults.removeObject(forKey: Self.key)
    }

    static func matches(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(rhs.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }
}
