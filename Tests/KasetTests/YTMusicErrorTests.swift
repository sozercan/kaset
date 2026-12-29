import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct YTMusicErrorTests {
    @Test("API errors include the status code only when there is one")
    func apiErrorDescription() {
        #expect(YTMusicError.apiError(message: "Rate limited", code: 429).errorDescription == "API error (429): Rate limited")
        #expect(YTMusicError.apiError(message: "Something went wrong", code: nil).errorDescription == "API error: Something went wrong")
    }

    @Test("Only auth errors require signing in again", arguments: [
        (YTMusicError.authExpired, true), (.notAuthenticated, true),
        (.networkError(underlying: URLError(.timedOut)), false), (.parseError(message: "Error"), false),
        (.apiError(message: "Error", code: 500), false), (.playbackError(message: "Error"), false),
        (.invalidInput("Error"), false), (.unknown(message: "Error"), false),
    ])
    func requiresReauth(error: YTMusicError, expected: Bool) {
        #expect(error.requiresReauth == expected)
    }

    @Test("networkError debug description contains error type")
    func networkErrorDebugDescription() {
        let underlying = URLError(.notConnectedToInternet)
        let error = YTMusicError.networkError(underlying: underlying)
        let debugDesc = error.debugDescription
        #expect(debugDesc.contains("YTMusicError.networkError"))
    }

    @Test("Non-network error debug description matches error description")
    func nonNetworkErrorDebugDescription() {
        let error = YTMusicError.authExpired
        #expect(error.debugDescription == error.errorDescription)
    }

    @Test("parseError debug description matches error description")
    func parseErrorDebugDescription() {
        let error = YTMusicError.parseError(message: "Bad JSON")
        #expect(error.debugDescription == "Failed to parse response: Bad JSON")
    }
}
