import Foundation
import Testing
@testable import Kaset

@Suite("YouTubeSearchHistoryStore", .tags(.service))
@MainActor
struct YouTubeSearchHistoryStoreTests {
    private let defaults = UserDefaults(suiteName: "YouTubeSearchHistoryStoreTests.\(UUID().uuidString)")

    private func makeStore(_ owner: LocalDataOwner = .guest, adoptsUnowned: Bool = false) throws -> YouTubeSearchHistoryStore {
        let store = try YouTubeSearchHistoryStore(defaults: #require(self.defaults))
        store.activate(owner, adoptsUnowned: adoptsUnowned)
        return store
    }

    @Test("Searches of one owner are never shown to another")
    func searchesStayWithTheirOwner() throws {
        let store = try self.makeStore(.channel("first"))
        store.record("private")
        for other in [LocalDataOwner.unknown, .guest, .channel("second")] {
            store.activate(other, adoptsUnowned: false)
            #expect(store.entries.isEmpty)
        }
        store.activate(.unknown, adoptsUnowned: false)
        store.record("unowned")
        #expect(store.entries.isEmpty)
        #expect(try self.makeStore(.channel("first")).entries == ["private"])
    }

    @Test("Searches saved by an older version go to one owner, once")
    func adoptOlderSearches() throws {
        try #require(self.defaults).set(["newer", "older"], forKey: "com.kaset.youtube.searchHistory")
        #expect(try self.makeStore(.guest).entries.isEmpty)
        #expect(try self.makeStore(.channel("first"), adoptsUnowned: true).entries == ["newer", "older"])
        #expect(try self.makeStore(.channel("second"), adoptsUnowned: true).entries.isEmpty)
        #expect(try self.makeStore(.channel("first"), adoptsUnowned: true).entries == ["newer", "older"])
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
