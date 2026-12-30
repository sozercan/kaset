import Foundation
import Testing
@testable import Kaset

struct APISessionConfigurationTests {
    @Test func doesNotSetManualAcceptEncoding() {
        let headers = APISessionConfiguration.make().httpAdditionalHeaders ?? [:]

        #expect(headers["Accept-Encoding"] == nil)
    }

    @Test func keepsBrowserUserAgent() {
        let headers = APISessionConfiguration.make().httpAdditionalHeaders ?? [:]

        #expect(headers["User-Agent"] as? String == APISessionConfiguration.userAgent)
    }
}
