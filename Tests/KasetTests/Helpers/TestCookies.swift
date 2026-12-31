import Foundation

enum TestCookies {
    static func make(_ name: String, _ value: String = "test-cookie", domain: String = ".youtube.com", expires: Date? = nil) -> HTTPCookie {
        var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: value, .domain: domain, .path: "/", .secure: "TRUE"]
        properties[.expires] = expires
        guard let cookie = HTTPCookie(properties: properties) else {
            preconditionFailure("Invalid test cookie")
        }
        return cookie
    }

    static func session(_ sapisid: String = "mock-sapisid") -> [HTTPCookie] {
        [self.make("SAPISID", sapisid), self.make("SID", "mock-sid"), self.make("PREF", "test-pref")]
    }
}
