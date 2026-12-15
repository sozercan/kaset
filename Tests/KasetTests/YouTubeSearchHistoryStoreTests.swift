import Foundation
import Testing
@testable import Kaset

@Suite("YouTubeSearchHistoryStore", .tags(.service))
struct YouTubeSearchHistoryStoreTests {
    private func makeStore() throws -> YouTubeSearchHistoryStore {
        let suiteName = "YouTubeSearchHistoryStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return YouTubeSearchHistoryStore(defaults: defaults)
    }

    @Test("Records most recent first without case-insensitive duplicates")
    func recordsMostRecentFirst() throws {
        let store = try self.makeStore()

        store.record("swift")
        store.record("  lofi  ")
        store.record("Swift")
        store.record("   ")

        #expect(store.entries == ["Swift", "lofi"])
    }

    @Test("Caps the number of stored entries")
    func capsEntries() throws {
        let store = try self.makeStore()

        for index in 0 ..< YouTubeSearchHistoryStore.maxEntries + 5 {
            store.record("query \(index)")
        }

        #expect(store.entries.count == YouTubeSearchHistoryStore.maxEntries)
        #expect(store.entries.first == "query \(YouTubeSearchHistoryStore.maxEntries + 4)")
    }

    @Test("Removes and clears entries")
    func removesAndClears() throws {
        let store = try self.makeStore()
        store.record("a")
        store.record("b")

        store.remove("A")
        #expect(store.entries == ["b"])

        store.clear()
        #expect(store.entries.isEmpty)
    }
}
