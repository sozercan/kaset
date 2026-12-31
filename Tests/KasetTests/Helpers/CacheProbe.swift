@testable import Kaset

@MainActor
enum CacheProbe {
    private static let key = "browse:cache-probe"

    static func plant() {
        APICache.shared.set(self.key, JSON.string("probe"), ttl: 60)
    }

    static func wasCleared() -> Bool {
        let cleared = APICache.shared.get(Self.key, as: JSON.self) == nil
        Self.plant()
        return cleared
    }
}
