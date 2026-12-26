import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct PlaylistMenuParserTests {
    private typealias Make = InnerTubeFixtures

    private func option(_ id: String, _ title: String, key: String = "playlistAddToOptionRenderer", extra: [String: JSON] = [:]) -> JSON {
        let renderer: [String: JSON] = ["title": Make.runs(title), "serviceEndpoint": ["playlistEditEndpoint": ["playlistId": .string(id)]]]
        return .object([key: .object(renderer.merging(extra) { $1 })])
    }

    private func menu(_ contents: [JSON], extra: [String: JSON] = [:]) -> AddToPlaylistMenu {
        PlaylistMenuParser.parseAddToPlaylistMenu(["addToPlaylistRenderer": .object(["contents": .array(contents)].merging(extra) { $1 })])
    }

    @Test
    func parsesKnownOptionRenderers() {
        let serviceItem: JSON = ["menuServiceItemRenderer": ["serviceEndpoint": ["playlistEditEndpoint": ["playlistId": "PLWORKOUT"]]]]
        let responsive: JSON = ["musicResponsiveListItemRenderer": [
            "flexColumns": [["musicResponsiveListItemFlexColumnRenderer": ["text": Make.runs("Workout")]]],
            "menu": ["menuRenderer": ["items": [serviceItem]]],
        ]]
        let menu = self.menu(
            [self.option("PLROADTRIP", "Road Trip", extra: ["subtitle": Make.runs("Private"), "selected": true]), responsive],
            extra: ["title": Make.runs("Add to playlist"), "createPlaylistEndpoint": [:]]
        )
        #expect(menu.title == "Add to playlist")
        #expect(menu.canCreatePlaylist)
        #expect(menu.options.map(\.playlistId) == ["PLROADTRIP", "PLWORKOUT"])
        #expect(menu.options.map(\.title) == ["Road Trip", "Workout"])
        #expect(menu.options.first?.isSelected == true)
        #expect(menu.options.first?.privacyStatus == .private)
    }

    @Test
    func createAbilityRequiresEndpoint() {
        let menu = self.menu([self.option("PLCREATEENERGY", "Create Energy Mix")], extra: ["title": Make.runs("Create a playlist-style mix")])
        #expect(!menu.canCreatePlaylist)
        #expect(menu.options.map(\.playlistId) == ["PLCREATEENERGY"])
    }

    @Test
    func deduplicatesPlaylistIds() {
        let menu = self.menu([self.option("PLDUP", "Favorites"), self.option("PLDUP", "Favorites Duplicate", key: "addToPlaylistItemRenderer")])
        #expect(menu.options.map(\.title) == ["Favorites"])
    }

    @Test
    func keepsUserPlaylistsNamedLikeTheCreateButton() {
        let create = self.option("PLNONE", "New playlist", extra: ["serviceEndpoint": ["createPlaylistEndpoint": ["playlistId": "PLNONE"]]])
        #expect(self.menu([create, self.option("PLMINE", "New playlist")]).options.map(\.playlistId) == ["PLMINE"])
    }

    @Test
    func ignoresParentContainersWithNestedPlaylistIds() {
        let parent: JSON = ["sectionListRenderer": ["contents": [[
            "title": Make.runs("Parent wrapper should not become option"),
            "serviceEndpoint": ["playlistEditEndpoint": ["playlistId": "PLPARENT"]],
            "items": [self.option("PLACTUAL", "Actual playlist")],
        ]]]]
        #expect(self.menu([parent]).options.map(\.playlistId) == ["PLACTUAL"])
    }

    @Test(arguments: [
        ("UNCHECKED", false), ("CHECKBOX_STATE_UNCHECKED", false), ("NOT_SELECTED", false),
        ("CHECKED", true), ("CHECKBOX_STATE_CHECKED", true), ("SELECTED", true),
    ])
    func checkStatusMapsToSelection(status: String, selected: Bool) {
        let menu = self.menu([self.option("PL", "Playlist", extra: ["checkStatus": .string(status)])])
        #expect(menu.options.map(\.isSelected) == [selected])
    }

    @Test(arguments: [
        (["playlistId": "PLCREATED123", "status": "STATUS_SUCCEEDED"] as JSON, "PLCREATED123" as String?),
        ([
            "actions": [["addToToastAction": ["item": ["notificationTextRenderer": ["navigationEndpoint": ["browseEndpoint": ["playlistId": "PLNESTED456"]]]]]]],
        ] as JSON, "PLNESTED456"),
        (["playlistId": "", "actions": [["navigationEndpoint": ["browseEndpoint": ["playlistId": "PLNESTED789"]]]]] as JSON, "PLNESTED789"),
        (["playlistId": "   ", "actions": [["navigationEndpoint": ["browseEndpoint": ["playlistId": " PLTRIMMED "]]]]] as JSON, "PLTRIMMED"),
        (["command": ["browseEndpoint": ["playlistId": "PLCOMMAND"]]] as JSON, "PLCOMMAND"),
        (["status": "STATUS_SUCCEEDED", "actions": [["addToToastAction": ["item": ["notificationTextRenderer": ["responseText": Make.runs("Created")]]]]]] as JSON, nil),
    ])
    func parsesCreatedPlaylistId(json: JSON, expected: String?) {
        #expect(PlaylistMenuParser.parseCreatedPlaylistId(json)?.rawValue == expected)
    }
}
