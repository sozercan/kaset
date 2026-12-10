import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct LikeStatusTests {
    @Test("Like statuses and feedback tokens round-trip through their API encoding")
    func encoding() throws {
        #expect([LikeStatus.like, .dislike, .indifferent].map(\.rawValue) == ["LIKE", "DISLIKE", "INDIFFERENT"])
        #expect(LikeStatus(rawValue: "DISLIKE") == .dislike)
        let tokens = FeedbackTokens(add: "mock-token", remove: nil)
        let decoded = try JSONDecoder().decode(FeedbackTokens.self, from: JSONEncoder().encode(tokens))
        #expect(decoded == tokens)
    }
}
