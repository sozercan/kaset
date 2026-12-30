import Foundation
import Testing
@testable import Kaset

@Suite("InnerTubeSupport", .tags(.api))
struct InnerTubeSupportTests {
    @Test("SAPISIDHASH matches known vector for the YouTube origin")
    func sapisidHashYouTubeOrigin() {
        let hash = InnerTubeSupport.sapisidHash(
            sapisid: "test-sapisid",
            origin: "https://www.youtube.com",
            timestamp: 1_700_000_000
        )
        #expect(hash == "1700000000_14963cac63f39c9532ddd26bf69ca8d5e4d8aab6")
    }

    @Test("SAPISIDHASH matches known vector for the music origin")
    func sapisidHashMusicOrigin() {
        let hash = InnerTubeSupport.sapisidHash(
            sapisid: "test-sapisid",
            origin: "https://music.youtube.com",
            timestamp: 1_700_000_000
        )
        #expect(hash == "1700000000_17d748c166afd876ceb872a291e5befdca771528")
    }

    @Test("The UTC offset keeps the sign YouTube's web client sends", arguments: [(-25200, -420), (0, 0), (3600, 60), (19800, 330)])
    func utcOffsetMinutes(seconds: Int, minutes: Int) throws {
        let zone = try #require(TimeZone(secondsFromGMT: seconds))
        #expect(InnerTubeSupport.utcOffsetMinutes(for: zone) == minutes)
    }
}
