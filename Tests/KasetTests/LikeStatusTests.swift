import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct LikeStatusTests {
    @Test("Like statuses use the API's names")
    func encoding() {
        #expect([LikeStatus.like, .dislike, .indifferent].map(\.rawValue) == ["LIKE", "DISLIKE", "INDIFFERENT"])
        #expect(LikeStatus(rawValue: "DISLIKE") == .dislike)
    }
}
