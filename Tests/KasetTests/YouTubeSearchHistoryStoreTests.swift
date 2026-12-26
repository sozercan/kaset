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
        try store.record(#require(YouTubeSearchQuery("private")))
        for other in [LocalDataOwner.unknown, .guest, .channel("second")] {
            store.activate(other, adoptsUnowned: false)
            #expect(store.entries.isEmpty)
        }
        store.activate(.unknown, adoptsUnowned: false)
        try store.record(#require(YouTubeSearchQuery("unowned")))
        #expect(store.entries.isEmpty)
        #expect(try self.makeStore(.channel("first")).entries.map(\.text) == ["private"])
    }

    @Test("Searches saved by an older version go to one owner, once")
    func adoptOlderSearches() throws {
        try #require(self.defaults).set(["newer", "older"], forKey: "com.kaset.youtube.searchHistory")
        #expect(try self.makeStore(.guest).entries.isEmpty)
        #expect(try self.makeStore(.channel("first"), adoptsUnowned: true).entries.map(\.text) == ["newer", "older"])
        #expect(try self.makeStore(.channel("second"), adoptsUnowned: true).entries.isEmpty)
        #expect(try self.makeStore(.channel("first"), adoptsUnowned: true).entries.map(\.text) == ["newer", "older"])
    }

    @Test("Records most recent first without case-insensitive duplicates")
    func recordsMostRecentFirst() throws {
        let store = try self.makeStore()

        try store.record(#require(YouTubeSearchQuery("swift")))
        try store.record(#require(YouTubeSearchQuery("  lofi  ")))
        try store.record(#require(YouTubeSearchQuery("Swift")))

        #expect(store.entries.map(\.text) == ["Swift", "lofi"])
    }

    @Test("Caps the number of stored entries")
    func capsEntries() throws {
        let store = try self.makeStore()

        for index in 0 ..< YouTubeSearchHistoryStore.maxEntries + 5 {
            try store.record(#require(YouTubeSearchQuery("query \(index)")))
        }

        #expect(store.entries.count == YouTubeSearchHistoryStore.maxEntries)
        #expect(store.entries.first?.text == "query \(YouTubeSearchHistoryStore.maxEntries + 4)")
    }

    @Test("Removes and clears entries")
    func removesAndClears() throws {
        let store = try self.makeStore()
        try store.record(#require(YouTubeSearchQuery("a")))
        try store.record(#require(YouTubeSearchQuery("b")))

        try store.remove(#require(YouTubeSearchQuery("A")))
        #expect(store.entries.map(\.text) == ["b"])

        store.clear()
        #expect(store.entries.isEmpty)
    }
}
