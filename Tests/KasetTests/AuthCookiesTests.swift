import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.service))
struct AuthCookiesTests {
    @Test func authMaterialDerivesHeaderAndPrefersSecureSAPISID() {
        let cookies = [
            TestCookies.make("PREF", "test-pref"),
            TestCookies.make("SAPISID", "mock-fallback"),
            TestCookies.make("__Secure-3PAPISID", "mock-secure"),
            TestCookies.make("SID", "ignored", domain: ".google.com"),
        ]

        let material = WebKitManager.authMaterial(from: cookies, domain: "youtube.com")

        #expect(material.totalCookieCount == 4)
        #expect(material.domainCookieCount == 3)
        #expect(material.cookieHeader?.contains("PREF=test-pref") == true)
        #expect(material.cookieHeader?.contains("SID=ignored") == false)
        #expect(material.sapisid == "mock-secure")
    }

    @Test func expiredSecureCookieDoesNotFallBack() {
        let cookies = [
            TestCookies.make("__Secure-3PAPISID", "mock-expired", expires: Date(timeIntervalSince1970: 1)),
            TestCookies.make("SAPISID", "mock-fallback"),
        ]
        #expect(AuthCookies.sapisid(in: cookies, now: Date(timeIntervalSince1970: 2)) == nil)
    }

    @Test func domainMatchingIncludesSubdomains() {
        let cookies = [
            TestCookies.make("A", domain: ".youtube.com"),
            TestCookies.make("B", domain: "youtube.com"),
            TestCookies.make("C", domain: "music.youtube.com"),
            TestCookies.make("D", domain: "example.com"),
        ]
        #expect(AuthCookies.cookies(cookies, matching: "music.youtube.com").map(\.name).sorted() == ["A", "B", "C"])
    }

    @Test func archiveRoundTripsOnlyValidAuthCookies() throws {
        let cookies = TestCookies.session() + [
            TestCookies.make("HSID", "mock-expired", expires: Date(timeIntervalSince1970: 1)),
            TestCookies.make("SID", "other-site", domain: "example.com"),
        ]

        let data = try #require(AuthCookies.encodeArchive(cookies))
        let restored = AuthCookies.decodeArchive(data)

        #expect(Set(restored.map(\.name)) == ["SAPISID", "SID"])
        #expect(AuthCookies.sapisid(in: restored) == "mock-sapisid")
        #expect(AuthCookies.isRestorableArchive(data))
        #expect(!AuthCookies.isRestorableArchive(Data("not-an-archive".utf8)))
    }

    @Test func archiveRequiresPrimarySession() {
        #expect(AuthCookies.encodeArchive([TestCookies.make("SID"), TestCookies.make("PREF")]) == nil)
    }
}
