import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
struct WhatsNewTests {
    struct ReleaseCase: Sendable, CustomTestStringConvertible {
        let version: WhatsNew.Version
        let releases: [String: String]
        let expected: String?
        var presented = false

        var testDescription: String {
            "\(self.version) → \(self.expected ?? "nil")"
        }
    }

    private let defaults = UserDefaults(suiteName: "com.kaset.test.WhatsNew") ?? .standard

    init() {
        self.defaults.removePersistentDomain(forName: "com.kaset.test.WhatsNew")
    }

    @Test("Versions parse components, keep suffixes, and compare by value", arguments: [
        ("1.2.3", [1, 2, 3], "1.2.3"), ("1.0.0-beta.1", [1, 0, 0], "1.0.0-beta.1"), ("0.0.0-dev.abc123", [0, 0, 0], "0.0.0-dev.abc123"),
        ("2.5", [2, 5, 0], "2.5.0"), ("3", [3, 0, 0], "3.0.0"), ("", [0, 0, 0], "0.0.0"),
    ])
    func versionParsing(input: String, components: [Int], description: String) {
        let version = WhatsNew.Version(input)
        #expect([version.major, version.minor, version.patch] == components)
        #expect(version.description == description)
        #expect(version == WhatsNew.Version(description))
    }

    @Test("The store tracks presented versions independently, including prereleases")
    func store() {
        let store = WhatsNewVersionStore(defaults: self.defaults)
        store.markPresented("1.0.0-beta.1")
        store.markPresented("1.0.0")
        #expect(store.hasPresented("1.0.0") && store.hasPresented("1.0.0-beta.1"))
        #expect(!store.hasPresented("1.0.1"))
    }

    @Test("Fallback features exist and avoid legacy onboarding or account-only copy")
    func fallbackCopy() {
        for entry in WhatsNewProvider.fallbackCollection {
            guard case let .features(features) = entry.content else { continue }
            #expect(!features.isEmpty)
            let copy = features.flatMap { [$0.title, $0.subtitle] }.joined(separator: " ").lowercased()
            #expect(!["welcome", "your library", "liked songs", "playlists"].contains { copy.contains($0) })
        }
    }

    @Test("Only the exact release or static entry for a version is shown", arguments: [
        ReleaseCase(version: "1.0.0", releases: [:], expected: "features"),
        ReleaseCase(version: "1.0.0", releases: [:], expected: nil, presented: true),
        ReleaseCase(version: "1.0.2", releases: [:], expected: nil),
        ReleaseCase(version: "0.12.0", releases: ["latest": "v0.13.0"], expected: nil),
        ReleaseCase(version: "0.12.3", releases: ["tags/v0.12.0": "v0.12.0"], expected: nil),
        ReleaseCase(version: "0.12.0", releases: ["tags/v0.12.0": "v0.13.0"], expected: nil),
        ReleaseCase(version: "2.5", releases: ["tags/v2.5": "v2.5"], expected: "v2.5"),
        ReleaseCase(version: "1.0.0-beta.1", releases: ["tags/v1.0.0-beta.1": "v1.0.0-beta.1"], expected: "v1.0.0-beta.1"),
    ])
    func fetchesExactRelease(release: ReleaseCase) async {
        let store = WhatsNewVersionStore(defaults: self.defaults)
        if release.presented {
            store.markPresented(release.version)
        }
        let result = await WhatsNewProvider.fetchWhatsNew(for: release.version, store: store, session: Self.session(release.releases))
        switch result?.content {
        case .features: #expect(release.expected == "features")
        case let .releaseNotes(notes): #expect(notes == "Notes for \(release.expected ?? "")")
        case nil: #expect(release.expected == nil)
        }
    }

    @Test("Manual reopen bypasses the presented-version check")
    func manualReopen() async {
        let store = WhatsNewVersionStore(defaults: self.defaults)
        store.markPresented("1.0.0")
        let result = await WhatsNewProvider.fetchWhatsNew(
            for: "1.0.0", store: store, respectingPresentedVersions: false, session: Self.session(["tags/v1.0.0": "v1.0.0"])
        )
        #expect(result?.content == .releaseNotes("Notes for v1.0.0"))
    }

    @Test("Release notes keep the What's New section, normalize CRLF, and drop wrapper sections", arguments: [
        (
            "Star intro\r\n\r\n## What's New\r\n\r\n### Queue Enhancements\r\n\r\n- Faster queue updates\r\n\r\n## New Contributors\r\n\r\n- @new-contributor made it\r\n",
            "### Queue Enhancements\n\n- Faster queue updates"
        ),
        (
            "Intro\n\n## What's New\n\n**Queue**\nSide panel\n\n**Fixes**\n- One\n- Two\n\n## New Contributors\n\n- someone\n\n## Full Changelog\n\n- link",
            "**Queue**\nSide panel\n\n**Fixes**\n- One\n- Two"
        ),
        ("Brief summary\n\n## Installation\n\n- Drag Kaset to Applications\n\n## Verification\n\n- SHA256: abc123", "Brief summary"),
    ])
    func cleansReleaseNotes(body: String, expected: String) {
        #expect(WhatsNewProvider.cleanReleaseBody(body) == expected)
    }

    @Test("Release notes parse into headings, paragraphs, lists, and code, skipping comments and breaks")
    func markdownBlocks() {
        let markdown = "# Title\n<!-- hidden\nstill hidden -->\nFirst line\nsecond line\n\n- one\n2. two\n---\n<br>\n```\nlet x = 1\n```"
        #expect(MarkdownBlock.parse(markdown) == [
            .heading(level: 1, text: "Title"), .paragraph("First line second line"), .list(["one", "two"]), .code("let x = 1"),
        ])
    }

    private static func session(_ releases: [String: String]) -> URLSession {
        MockURLProtocol.makeMockSession { request in
            let key = request.url?.path.replacingOccurrences(of: "/repos/sozercan/kaset/releases/", with: "") ?? ""
            let body: JSON = releases[key].map { tag in
                ["tag_name": .string(tag), "body": .string("Notes for \(tag)"), "html_url": "https://github.com/sozercan/kaset/releases"]
            } ?? [:]
            let response = request.url.flatMap { HTTPURLResponse(url: $0, statusCode: releases[key] == nil ? 404 : 200, httpVersion: nil, headerFields: nil) }
            return try (#require(response), body.data())
        }
    }
}
