import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.api))
@MainActor
struct APICacheTests {
    let cache = APICache()

    @Test("Values round-trip by key and type, and overwrites replace them")
    func roundTrip() {
        self.cache.set("browse:a", ["a": 1] as JSON, ttl: 60)
        self.cache.set("raw", Data("bytes".utf8), ttl: 60)

        #expect(self.cache.get("browse:a", as: JSON.self) == ["a": 1])
        #expect(self.cache.get("raw", as: Data.self) == Data("bytes".utf8))
        #expect(self.cache.get("raw", as: JSON.self) == nil)
        #expect(self.cache.get("missing", as: JSON.self) == nil)

        self.cache.set("browse:a", ["a": 2] as JSON, ttl: 60)
        #expect(self.cache.get("browse:a", as: JSON.self) == ["a": 2])
    }

    @Test("Entries expire after their TTL")
    func expiry() async throws {
        self.cache.set("search:a", JSON.string("x"), ttl: 0.05)
        try await Task.sleep(for: .milliseconds(100))
        #expect(self.cache.get("search:a", as: JSON.self) == nil)
    }

    @Test("Older in-flight responses cannot overwrite a newer write")
    func olderResponsesLose() {
        let older = ContinuousClock.now
        let newer = older + .milliseconds(10)
        self.cache.set("browse:a", JSON.string("new"), ttl: 60, requestedAt: newer)
        self.cache.set("browse:a", JSON.string("old"), ttl: 60, requestedAt: older)
        #expect(self.cache.get("browse:a", as: JSON.self) == "new")
    }

    @Test("Invalidation clears matching entries and rejects writes requested before it")
    func invalidationFencesInFlightWrites() {
        let requestedAt = ContinuousClock.now
        self.cache.set("browse:a", JSON.number(1), ttl: 60)
        self.cache.set("search:a", JSON.number(1), ttl: 60)

        self.cache.invalidate(matching: "browse:")
        self.cache.set("browse:b", JSON.number(2), ttl: 60, requestedAt: requestedAt)
        self.cache.set("search:b", JSON.number(2), ttl: 60, requestedAt: requestedAt)

        #expect(self.cache.get("browse:a", as: JSON.self) == nil)
        #expect(self.cache.get("browse:b", as: JSON.self) == nil)
        #expect(self.cache.get("search:a", as: JSON.self) == 1)
        #expect(self.cache.get("search:b", as: JSON.self) == 2)

        self.cache.invalidateAll()
        #expect(self.cache.get("search:a", as: JSON.self) == nil)
    }

    @Test("Mutations clear browse, next, like and add-to-playlist entries but keep lyrics and search")
    func mutationInvalidation() {
        let keys = ["browse:a", "next:a", "like:a", "playlist/get_add_to_playlist:a", "search:a", "lyrics:a"]
        for key in keys {
            self.cache.set(key, JSON.number(1), ttl: 60)
        }

        self.cache.invalidateMutationCaches()

        #expect(keys.filter { self.cache.get($0, as: JSON.self) != nil } == ["search:a", "lyrics:a"])
    }

    @Test("The least recently used entry is evicted at capacity")
    func eviction() {
        for index in 0 ..< 50 {
            self.cache.set("k\(index)", JSON.number(Double(index)), ttl: 60)
        }
        _ = self.cache.get("k0", as: JSON.self)
        self.cache.set("k50", JSON.number(Double(50)), ttl: 60)

        #expect(self.cache.count == 50)
        #expect(self.cache.get("k0", as: JSON.self) == 0)
        #expect(self.cache.get("k1", as: JSON.self) == nil)
    }

    @Test("Cache keys are stable per body and differ by body and account scope")
    func keys() throws {
        let body: JSON = ["browseId": "FEmusic_home", "context": ["client": ["hl": "en"]]]
        let key = try #require(APICache.key(endpoint: "browse", body: body, scope: "primary"))

        #expect(key.hasPrefix("browse:"))
        #expect(APICache.key(endpoint: "browse", body: body, scope: "primary") == key)
        #expect(APICache.key(endpoint: "browse", body: body, scope: "brand") != key)
        #expect(APICache.key(endpoint: "browse", body: ["browseId": "FEmusic_home", "context": ["client": ["hl": "tr"]]], scope: "primary") != key)
    }
}
