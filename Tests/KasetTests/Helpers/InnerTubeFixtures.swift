import Foundation
@testable import Kaset

enum InnerTubeFixtures {
    static func runs(_ texts: String...) -> JSON {
        ["runs": .array(texts.map { ["text": .string($0)] })]
    }

    static func browseRun(_ text: String, id: String, pageType: String = "MUSIC_PAGE_TYPE_ARTIST") -> JSON {
        let config: JSON = ["browseEndpointContextMusicConfig": ["pageType": .string(pageType)]]
        return ["text": .string(text), "navigationEndpoint": ["browseEndpoint": ["browseId": .string(id), "browseEndpointContextSupportedConfigs": config]]]
    }

    static func row(_ videoId: String, _ title: String, columns: [JSON] = [], extra: [String: JSON] = [:]) -> JSON {
        let flex = ([Self.runs(title)] + columns).map { JSON.object(["musicResponsiveListItemFlexColumnRenderer": ["text": $0]]) }
        let renderer: [String: JSON] = ["playlistItemData": ["videoId": .string(videoId)], "flexColumns": .array(flex)]
        return ["musicResponsiveListItemRenderer": .object(renderer.merging(extra) { $1 })]
    }

    static func responsiveRow(endpoint: JSON, columns: [JSON], extra: [String: JSON] = [:]) -> JSON {
        let flex = columns.map { JSON.object(["musicResponsiveListItemFlexColumnRenderer": ["text": $0]]) }
        let renderer: [String: JSON] = ["navigationEndpoint": endpoint, "flexColumns": .array(flex)]
        return ["musicResponsiveListItemRenderer": .object(renderer.merging(extra) { $1 })]
    }

    static func continuationItem(_ token: String) -> JSON {
        ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": .string(token)]]]]
    }

    static func sectionList(_ sections: [JSON]) -> JSON {
        ["tabs": [["tabRenderer": ["content": ["sectionListRenderer": ["contents": .array(sections)]]]]]]
    }

    static func browsePage(header: JSON = .null, sections: [JSON]) -> JSON {
        ["header": header, "contents": ["singleColumnBrowseResultsRenderer": self.sectionList(sections)]]
    }

    static func carousel(_ title: String, _ items: [JSON]) -> JSON {
        ["musicCarouselShelfRenderer": [
            "header": ["musicCarouselShelfBasicHeaderRenderer": ["title": self.runs(title)]],
            "contents": .array(items),
        ]]
    }

    static func shelf(_ contents: [JSON], key: String = "musicShelfRenderer", extra: [String: JSON] = [:]) -> JSON {
        .object([key: .object(["contents": .array(contents)].merging(extra) { $1 })])
    }
}
