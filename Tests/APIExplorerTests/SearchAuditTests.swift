import Foundation
import Testing
@testable import APIExplorer

@Suite("Search audit")
struct SearchAuditTests {
    struct Link {
        let label: String
        let navigation: JSON
        let kind: String
    }

    private static func row(_ label: String, navigation: JSON) -> JSON {
        ["musicResponsiveListItemRenderer": [
            "flexColumns": [
                ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": "Title"]]]]],
                ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": .string(label)]]]]],
            ],
            "navigationEndpoint": navigation,
        ]]
    }

    @Test("Rows the app opens are not reported as unhandled", arguments: [
        Link(label: "Playlist", navigation: ["browseEndpoint": ["browseId": "RDCLAK5uy_mock"]], kind: "playlist"),
        Link(label: "Playlist", navigation: ["watchPlaylistEndpoint": ["playlistId": "RDCLAK5uy_mock"]], kind: "playlist"),
        Link(label: "Album", navigation: ["browseEndpoint": ["browseId": "VLOLAK5uy_mock"]], kind: "album"),
        Link(label: "Folge", navigation: ["watchEndpoint": ["videoId": "mock-video"]], kind: "podcastEpisode"),
        Link(label: "Profil", navigation: ["browseEndpoint": ["browseId": "UCmock"]], kind: "profile"),
    ])
    func appKinds(link: Link) {
        let json: JSON = ["contents": ["tabbedSearchResultsRenderer": ["tabs": [["tabRenderer": ["content": ["sectionListRenderer": [
            "contents": [["musicShelfRenderer": ["contents": [Self.row(link.label, navigation: link.navigation)]]]],
        ]]]]]]]]

        let summary = SearchAudit.summary(json, context: .firstPage)

        #expect(summary.contains("supported=1 (\(link.kind)"))
        #expect(summary.contains("unhandled result rows=0"))
    }
}
