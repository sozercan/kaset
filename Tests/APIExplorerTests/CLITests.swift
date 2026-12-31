import Foundation
import Testing
@testable import APIExplorer

@Suite("API Explorer CLI and credentials")
struct CLITests {
    private func command(_ arguments: String...) throws(UsageError) -> Command {
        try CLI.parse(arguments).0
    }

    private func cookie(_ name: String, _ domain: String) throws -> HTTPCookie {
        try #require(HTTPCookie(properties: [.domain: domain, .path: "/", .name: name, .value: "test-cookie"]))
    }

    @Test("Commands parse into typed cases with optional positionals")
    func parsesCommands() throws {
        #expect(try self.command() == .help)
        #expect(try self.command("browse", "FEmusic_home") == .browse(id: "FEmusic_home", params: nil))
        #expect(try self.command("continuation", "mock-token") == .continuation(token: "mock-token", endpoint: "browse"))
        #expect(try self.command("continuation", "mock-token", "next") == .continuation(token: "mock-token", endpoint: "next"))
        #expect(try self.command("discover", "help") == .discoverHelp)
        #expect(try self.command("audio-probe", "test") == .audioProbe(videoID: "test", source: .guest))
        #expect(try self.command("audio-probe-account", "test") == .audioProbe(videoID: "test", source: .account))
        #expect(try self.command("play-report-probe", "test") == .playReportProbe(videoID: "test", send: false))
        #expect(try self.command("play-report-send", "test", "--confirm-history-write") == .playReportProbe(videoID: "test", send: true))
        #expect(try self.command("signin-probe", "brand", "2") == .signinProbe(brand: "brand", authUser: 2, next: nil))
        #expect(try self.command("browse", "--help") == .help)
        #expect(try self.command("browse", "x", "-h") == .help)
        #expect(try self.command("--", "browse", "--help") == .browse(id: "--help", params: nil))
        #expect(try self.command("--", "browse", "-private") == .browse(id: "-private", params: nil))
        #expect(try self.command("ask-video-parity", "test-video") == .askParity(videoID: "test-video", extraArguments: false))
        #expect(try self.command("ask-video-parity", "test-video", "--follow-up") == .askParity(videoID: "test-video", extraArguments: true))
        let (_, options) = try CLI.parse(["discover", "browse", "{}", "--follow", "1", "--limit", "5", "-o", "-", "--ios-music", "--guest"])
        #expect(options.follow == [1] && options.limit == 5 && options.settings.output == "-" && options.mobile == .ios && options.settings.guest)
    }

    @Test("Usage errors cover arity, unknown commands, flag values, and option scope")
    func rejectsInvalidInvocations() {
        let cases: [([String], String)] = [
            (["browse"], "Usage: browse <browseId> [params]"),
            (["audio-probe-account", "test", "--guest"], "requires a signed-in Music session"),
            (["play-report-probe", "test", "--guest"], "requires a signed-in Music session"),
            (["play-report-probe", "test", "--youtube"], "requires a signed-in Music session"),
            (["play-report-send", "test"], "--confirm-history-write is required"),
            (["play-report-probe", "test", "--confirm-history-write"], "--confirm-history-write is required"),
            (["continuation", "mock-token", "get_panel"], "continuation endpoint must be browse, search, or next"),
            (["continuation", "mock-token", "/youtubei/v1/streaming_panel"], "continuation endpoint must be browse, search, or next"),
            (["unknown"], "Unknown command: unknown"),
            (["browse", "x", "--gest"], "Unknown option"),
            (["search-audit", "ambient", "mix"], "Usage: search-audit <query>"),
            (["signin-probe", "brand", "one"], "authuserIndex must be a nonnegative integer"),
            (["signin-probe", "brand", "--", "-1"], "authuserIndex must be a nonnegative integer"),
            (["browse", "x", "--brand", "-x"], "--brand requires an account ID"),
            (["browse", "x", "--limit", "5"], "--follow and --limit are supported only by discover"),
            (["discover", "browse", "--limit", "501"], "--limit requires an integer between 1 and 500"),
            (["discover", "browse"] + Array(repeating: ["--follow", "0"], count: 6).flatMap(\.self), "--follow requires a nonnegative entry index, at most 5 times"),
            (["discover", "browse", "--ios-music", "--android-music"], "Select only one mobile client profile"),
            (["browse", "x", "--ios-music"], "Mobile profiles are supported only by discover and cannot be combined with --youtube"),
            (["discover", "browse", "--mobile-cookie-only"], "--mobile-web-key and --mobile-cookie-only require a discover mobile profile"),
            (["discover", "browse", "--ios-music", "--mobile-token-file", "t", "--guest"], "--mobile-token-file requires mobile discover"),
            (["action", "x", "--prompt-file", "p"], "--prompt-file is supported only by ask-video-free-text-test"),
            (["browse", "x", "--hl", " "], "Invalid --hl value"),
            (["browse", "x", "--client-version", "1.a"], "Invalid --client-version value"),
            (["ask-video-live-test", "v"], "ask-video-live-test requires --confirm-live-ai"),
            (["ask-video-live-test", "v", "--confirm-live-ai", "--guest"], "ask-video-live-test received an unsupported"),
            (["ask-video-free-text-test", "v", "--confirm-live-ai"], "ask-video-free-text-test requires --prompt-file"),
            (["ask-video-free-text-test", "v", "--confirm-live-ai", "--prompt-file", "p", "-v"], "received an unsupported option"),
        ]
        for (arguments, message) in cases {
            #expect {
                try CLI.parse(arguments)
            } throws: { error in
                (error as? UsageError)?.lines.first?.contains(message) == true
            }
        }
        #expect(throws: Never.self) { try CLI.parse(["ask-video-live-test", "v", "--confirm-live-ai", "--follow-up", "--fresh-chats", "3"]) }
        #expect(throws: Never.self) { try CLI.parse(["ask-video-free-text-test", "v", "--confirm-live-ai", "--prompt-file", "-"]) }
    }

    @Test("Only successful statuses count as success", arguments: [(200, true), (299, true), (404, false), (500, false), (302, false)])
    func httpStatus(status: Int, succeeded: Bool) {
        #expect(HTTP.isSuccess(status) == succeeded)
        #expect(HTTP.icon(status) == (succeeded ? "✅" : "❌"))
    }

    @Test("Analyzing a missing file reports failure")
    func analyzeMissingFile() {
        #expect(!Commands.analyzeFile("/nonexistent/\(UUID().uuidString).json"))
    }

    @Test("Client versions accept only numeric dot-separated components", arguments: [
        ("1", true), ("9.06.4", true), ("1.20231204.01.00", true), (String(repeating: "1", count: 64), true),
        ("", false), (".", false), ("1..2", false), ("1.", false), (".1", false), ("1.a.2", false), ("1.2\r\nInjected", false),
        ("１.２", false), (String(repeating: "1", count: 65), false)
    ])
    func clientVersion(version: String, valid: Bool) {
        #expect(Flag.isClientVersion(version) == valid)
    }

    @Test("Cookie filtering uses DNS label boundaries for dotted and bare domains")
    func cookieDomainBoundaries() throws {
        let domains = [
            ("exact", "music.youtube.com"), ("dotted-exact", ".music.youtube.com"), ("parent-bare", "youtube.com"),
            ("parent-dotted", ".youtube.com"), ("false-suffix", ".tube.com"), ("false-bare", "tube.com"),
            ("evil-prefix", ".notyoutube.com"), ("other-subdomain", ".www.youtube.com"),
        ]
        let cookies = try domains.map { try self.cookie($0.0, $0.1) }
        #expect(Set(Credentials.matching(cookies, host: "music.youtube.com").map(\.name)) == ["exact", "dotted-exact", "parent-bare", "parent-dotted"])
        let credentials = try Credentials(cookies: [self.cookie("VISITOR_INFO1_LIVE", ".youtube.com")], target: .music)
        #expect(credentials.cookieHeader == "VISITOR_INFO1_LIVE=test-cookie" && !credentials.isUsable)
        let signed = try Credentials(cookies: [self.cookie("SAPISID", ".youtube.com")], target: .music)
        #expect(signed.isUsable && signed.authorization(allProofs: false)?.hasPrefix("SAPISIDHASH ") == true)
    }

    @Test("Cookie archive selection preserves container authority after logout")
    func cookieBackupSelection() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let appSupport = home.appendingPathComponent("Library/Application Support")
        let legacy = appSupport.appendingPathComponent("Kaset/cookies.dat")
        let container = { (id: String) in home.appendingPathComponent("Library/Containers/\(id)/Data/Library/Application Support/Kaset/cookies.dat") }
        let (release, debug) = (container("com.sertacozercan.Kaset"), container("com.sertacozercan.Kaset.debug"))
        let selected = { Credentials.backupFile(appSupport: appSupport, homeDirectory: home) }
        #expect(selected() == nil)
        for (url, expected) in [(legacy, legacy), (release, nil), (release, release), (debug, nil), (debug, debug)] as [(URL, URL?)] {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            #expect(expected == nil || FileManager.default.createFile(atPath: url.path, contents: Data("test-cookie".utf8)))
            #expect(selected() == expected)
        }
    }

    @Test("Account discovery skips transient and unknown slots, and DATASYNC_ID identity is classified")
    func accountDiscovery() async throws {
        func menu(_ name: String, handle: String? = nil) throws -> Data {
            var header: [String: JSON] = ["accountName": ["runs": [["text": .string(name)]]]]
            header["channelHandle"] = handle.map { ["runs": [["text": .string($0)]]] }
            let popup: JSON = ["multiPageMenuRenderer": ["header": ["activeAccountHeaderRenderer": .object(header)]]]
            return try JSON.object(["actions": [["openPopupAction": ["popup": popup]]]]).data()
        }
        let slots = try [
            AccountSlot(menu: menu("Primary", handle: "@primary")), AccountSlot(status: 408), AccountSlot(menu: Data("{}".utf8)),
            AccountSlot(menu: menu("")), AccountSlot(menu: menu("Brand", handle: "@brand")), AccountSlot(status: 404),
        ]
        var probed: [Int] = []
        let outcome = await AccountDiscovery.run(maxAttempts: 8) { index in
            probed.append(index)
            return slots[min(index, 5)] ?? .unavailable
        }
        #expect(probed == [0, 1, 2, 3, 4, 5])
        #expect(outcome.accounts == [.init(index: 0, detail: "Primary", handle: "@primary"), .init(index: 4, detail: "Brand", handle: "@brand")])
        #expect(outcome.transient == [.init(index: 1, detail: "HTTP 408")])
        #expect(outcome.unknown.map(\.index) == [2, 3])
        #expect(AccountSlot(status: 200) == nil && AccountSlot(status: 405) == .unknown("Unexpected HTTP 405"))
        let menus: [(String, AccountSlot)] = [
            (#"{"error":{"code":408}}"#, .transient("API error 408")), (#"{"error":{"code":400}}"#, .unknown("API error 400")),
            (#"{"error":{"code":404}}"#, .unavailable), (#"{"error":{"status":"INTERNAL"}}"#, .unknown("API error without status code")),
            ("[]", .unknown("Invalid or non-object JSON response")), ("not-json", .unknown("Invalid or non-object JSON response")),
        ]
        for (body, slot) in menus {
            #expect(AccountSlot(menu: Data(body.utf8)) == slot)
        }
        let early = await AccountDiscovery.run(maxAttempts: 4) { $0 == 1 ? .unknown("Unexpected HTTP 405") : ($0 == 3 ? .unavailable : .found(name: "A", handle: nil)) }
        #expect(early.accounts.map(\.index) == [0, 2] && early.unknown == [.init(index: 1, detail: "Unexpected HTTP 405")])
        let identities: [(String?, SessionIdentity)] = [
            ("user123||", .primary), ("brandA||user123", .requestedBrand), ("brandB||user123", .otherBrand(length: 6)), (nil, .absent), ("", .absent),
            ("||user123", .malformed), ("not-delimited", .malformed), ("a||b||c", .malformed),
        ]
        for (dataSyncID, expected) in identities {
            #expect(SessionIdentity(dataSyncID: dataSyncID, expectedBrand: "brandA") == expected)
        }
        #expect(SessionIdentity(dataSyncID: "user123||", expectedBrand: nil) == .primary && SessionIdentity(dataSyncID: "brandB||user123", expectedBrand: nil) == .otherBrand(length: 6))
    }

    @Test("Saved-response summaries hide values, error text, and arbitrary keys")
    func savedSummaryRedaction() {
        let sentinel = "MOCK_SENTINEL_98765"
        let error = ResponseSummary.saved(["error": ["code": 400, "message": .string(sentinel), sentinel: .null]])
        #expect(error.contains("Error object keys") && !error.contains(sentinel))
        let item: JSON = ["musicResponsiveListItemRenderer": [
            "title": ["runs": [["text": .string(sentinel)]]],
            "menu": ["menuRenderer": ["items": [["menuServiceItemRenderer": [
                "icon": ["iconType": .string("LIBRARY_" + sentinel)],
                "serviceEndpoint": ["feedbackEndpoint": ["feedbackToken": .string("mock-token-" + sentinel)]],
            ]]]]],
        ]]
        let content = ResponseSummary.saved([
            "contents": ["musicPlaylistShelfRenderer": ["contents": [item]]],
            "header": ["musicResponsiveHeaderRenderer": ["title": .string(sentinel)]],
            sentinel + "Renderer": ["nested": 1],
        ])
        #expect(content.contains("musicPlaylistShelfRenderer") && content.contains("LIBRARY_OTHER"))
        #expect(!content.contains(sentinel))
    }
}
