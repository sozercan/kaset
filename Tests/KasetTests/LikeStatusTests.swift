import Testing
@testable import Kaset

@Suite(.tags(.model))
struct LikeStatusTests {
    @Test("Like statuses keep the raw values the API and saved data use")
    func rawValues() {
        #expect([LikeStatus.like, .dislike, .indifferent].map(\.rawValue) == ["LIKE", "DISLIKE", "INDIFFERENT"])
    }
}
