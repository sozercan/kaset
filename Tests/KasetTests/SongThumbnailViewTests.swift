import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct SongThumbnailViewTests {
    @Test("Uses the primary URL until that exact URL fails, then the fallback")
    func fallsBackOnlyAfterPrimaryFails() throws {
        let primary = try #require(URL(string: "https://example.com/primary.jpg"))
        let replacement = try #require(URL(string: "https://example.com/replacement.jpg"))
        let fallback = try #require(URL(string: "https://example.com/fallback.jpg"))

        #expect(SongThumbnailView.url(primary: primary, fallback: fallback, failed: nil) == primary)
        #expect(SongThumbnailView.url(primary: primary, fallback: fallback, failed: primary) == fallback)
        #expect(SongThumbnailView.url(primary: replacement, fallback: fallback, failed: primary) == replacement)
        #expect(SongThumbnailView.url(primary: nil, fallback: fallback, failed: nil) == fallback)
        #expect(SongThumbnailView.url(primary: primary, fallback: nil, failed: primary) == primary)
    }
}
