import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct PlaylistParserTests {
    private typealias Make = InnerTubeFixtures

    private func detail(_ json: JSON, id: String = "VL123") -> PlaylistDetail {
        PlaylistParser.parsePlaylistWithContinuation(json, playlistId: id).detail
    }

    private func page(title: String = "Title", subtitle: String? = nil, rows: [JSON], extra: [String: JSON] = [:]) -> JSON {
        var header: [String: JSON] = ["title": Make.runs(title)]
        header["subtitle"] = subtitle.map { Make.runs($0) }
        var page = Make.browsePage(header: ["musicDetailHeaderRenderer": .object(header)], sections: [Make.shelf(rows)]).object
        page.merge(extra) { $1 }
        return .object(page)
    }

    private func rows(_ count: Int) -> [JSON] {
        (0 ..< count).map { Make.row("video\($0)", "Track \($0)", columns: [Make.runs("Artist \($0)")]) }
    }

    @Test
    func parsesHeaderAndTracks() {
        let header: JSON = ["musicDetailHeaderRenderer": [
            "title": Make.runs("Test Playlist"),
            "subtitle": Make.runs("Test User", " • ", "10 songs"),
            "description": Make.runs("A great playlist for testing"),
        ]]
        let track = Make.row("playlist-track-1", "Playlist Track 1", columns: [Make.runs("Track Artist 1")])
        let detail = self.detail(Make.browsePage(header: header, sections: [Make.shelf([track])]))
        #expect(detail.id == "VL123")
        #expect(detail.title == "Test Playlist")
        #expect(detail.description == "A great playlist for testing")
        #expect(detail.author?.name == "Test User")
        #expect(detail.tracks.first?.videoId == "playlist-track-1")
        #expect(detail.tracks.first?.title == "Playlist Track 1")
    }

    @Test
    func emptyResponseFallsBackToUnknownPlaylist() {
        let detail = self.detail([:], id: "VL789")
        #expect(detail.id == "VL789")
        #expect(detail.title == "Unknown Playlist")
        #expect(detail.tracks.isEmpty)
    }

    @Test(arguments: [("MPRE12345", true), ("VL12345", false), ("OLAK12345", true), ("RDCLAK", false)])
    func albumDetectionUsesIdPrefix(id: String, isAlbum: Bool) {
        #expect(self.detail(self.page(rows: self.rows(1)), id: id).isAlbum == isAlbum)
    }

    @Test
    func albumUsesSecondSubtitleArtist() {
        let header: JSON = ["musicDetailHeaderRenderer": [
            "title": Make.runs("Album Title"),
            "subtitle": Make.runs("Album"),
            "secondSubtitle": ["runs": [Make.browseRun("Album Artist", id: "UCALBUMARTIST"), ["text": " • "], ["text": "1 song"]]],
        ]]
        let detail = self.detail(Make.browsePage(header: header, sections: [Make.shelf(self.rows(1))]), id: "MPRE-album")
        #expect(detail.isAlbum)
        #expect(detail.author?.name == "Album Artist")
        #expect(detail.author?.id == "UCALBUMARTIST")
        #expect(detail.trackCount == 1)
    }

    @Test
    func albumLibraryTargetComesOnlyFromAlbumHeader() {
        let button: JSON = ["musicPlayButtonRenderer": ["playNavigationEndpoint": ["watchPlaylistEndpoint": ["playlistId": "OLAK-library-target"]]]]
        let related: [String: JSON] = ["relatedAlbum": ["playlistId": "OLAK-unrelated-target"]]
        let withHeader = self.page(rows: self.rows(1), extra: related.merging(["albumHeader": ["musicResponsiveHeaderRenderer": ["buttons": [button]]]]) { $1 })
        #expect(self.detail(withHeader, id: "MPRE-album").libraryTargetId == "OLAK-library-target")
        #expect(self.detail(self.page(rows: self.rows(1), extra: related), id: "MPRE-album").libraryTargetId == nil)
    }

    @Test
    func responsiveAlbumUsesStraplineArtistAndDuration() {
        let header: JSON = ["musicResponsiveHeaderRenderer": [
            "title": Make.runs("2AM"),
            "subtitle": Make.runs("Album", " • ", "2026"),
            "secondSubtitle": Make.runs("1 song", " • ", "2 minutes, 42 seconds"),
            "straplineTextOne": ["runs": [Make.browseRun("Test Artist", id: "UCTESTARTIST")]],
        ]]
        let row = Make.row("video0", "2AM", columns: [Make.runs("2 minutes, 42 seconds")])
        let json: JSON = ["contents": ["twoColumnBrowseResultsRenderer": [
            "tabs": Make.sectionList([header])["tabs"],
            "secondaryContents": ["sectionListRenderer": ["contents": [Make.shelf([row], key: "musicPlaylistShelfRenderer")]]],
        ]]]
        let detail = self.detail(json, id: "MPRE-test-album")
        #expect(detail.isAlbum)
        #expect(detail.author?.name == "Test Artist")
        #expect(detail.author?.id == "UCTESTARTIST")
        #expect(detail.duration == "2 minutes, 42 seconds")
        #expect(detail.tracks.first?.artists.isEmpty == true)
    }

    @Test
    func deleteEligibilityRequiresDeleteAction() {
        let item: JSON = ["menuNavigationItemRenderer": ["navigationEndpoint": ["urlEndpoint": ["url": "https://music.youtube.com/playlist/delete?list=VL-owned"]]]]
        let owned = self.page(rows: self.rows(1), extra: ["actions": ["menuRenderer": ["items": [item]]]])
        #expect(self.detail(owned, id: "VL-owned").canDelete)
        #expect(!self.detail(self.page(rows: self.rows(1)), id: "VL-saved").canDelete)
    }

    @Test
    func playlistDecodingDefaultsCanDeleteToFalse() throws {
        let json = #"{"id":"VL-old-cache","title":"Old Cache","description":null,"thumbnailURL":null,"trackCount":null}"#
        #expect(try !JSONDecoder().decode(Playlist.self, from: Data(json.utf8)).canDelete)
    }

    @Test
    func uploadedSongsBecomeVirtualPlaylist() {
        let row = { (id: String, title: String, artist: String) in
            Make.row(id, title, columns: [Make.runs(artist, " • ", "Uploaded Album")])
        }
        let json = Make.browsePage(sections: [Make.shelf([
            row("upload-video-1", "Uploaded Track 1", "Uploaded Artist"),
            row("upload-video-2", "Uploaded Track 2", "Another Uploaded Artist"),
            Make.continuationItem("uploaded-next-page"),
        ])])
        let playlist = LibraryContentParser.parseUploadedSongsPlaylist(json)
        let response = PlaylistParser.parsePlaylistWithContinuation(json, playlistId: Playlist.uploadedSongsBrowseID)
        #expect(playlist?.id == Playlist.uploadedSongsBrowseID)
        #expect(playlist?.title == "Uploaded Songs")
        #expect(playlist?.trackCount == 2)
        #expect(response.detail.tracks.map(\.artistsDisplay) == ["Uploaded Artist", "Another Uploaded Artist"])
        #expect(response.continuationToken == "uploaded-next-page")
    }

    @Test
    func playlistShelfWinsOverSuggestionsShelf() {
        let json = Make.browsePage(sections: [
            Make.shelf([Make.row("actual-video", "Actual Playlist Track")], key: "musicPlaylistShelfRenderer"),
            Make.shelf([Make.row("suggested-video", "Suggested Track")], extra: ["title": Make.runs("Suggestions")]),
        ])
        let detail = self.detail(json)
        #expect(detail.tracks.map(\.videoId) == ["actual-video"])
        #expect(detail.trackCount == 1)
    }

    @Test
    func trackFlagsComeFromBadgesAndDisplayPolicy() {
        let explicit: [String: JSON] = ["badges": [["musicInlineBadgeRenderer": ["icon": ["iconType": "MUSIC_EXPLICIT_BADGE"]]]]]
        let greyed: [String: JSON] = ["musicItemRendererDisplayPolicy": "MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT"]
        let tracks = self.detail(self.page(rows: [Make.row("a", "A", extra: explicit), Make.row("b", "B", extra: greyed), Make.row("c", "C")])).tracks
        #expect(tracks.map(\.isExplicit) == [true, false, false])
        #expect(tracks.map(\.isPlayable) == [true, false, true])
    }

    @Test
    func responsiveHeaderReportsTrackCountAuthorAndContinuation() {
        let onTap: JSON = ["innertubeCommand": ["browseEndpoint": [
            "browseId": "UC-owner",
            "browseEndpointContextSupportedConfigs": ["browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_USER_CHANNEL"]],
        ]]]
        let header: JSON = ["musicResponsiveHeaderRenderer": [
            "title": Make.runs("Best Video Game Music"),
            "subtitle": Make.runs("Playlist", " • ", "2026"),
            "secondSubtitle": Make.runs("21M views", " • ", "2,429 tracks", " • ", "135+ hours"),
            "facepile": ["avatarStackViewModel": ["text": ["content": "Owner"], "rendererContext": ["commandContext": ["onTap": onTap]]]],
        ]]
        let shelf = Make.shelf(self.rows(100) + [Make.continuationItem("next_page_token_123")], key: "musicPlaylistShelfRenderer")
        let json: JSON = ["contents": ["twoColumnBrowseResultsRenderer": [
            "tabs": Make.sectionList([header])["tabs"],
            "secondaryContents": ["sectionListRenderer": ["contents": [shelf]]],
        ]]]
        let response = PlaylistParser.parsePlaylistWithContinuation(json, playlistId: "VL-big-playlist")
        #expect(response.detail.title == "Best Video Game Music")
        #expect(response.detail.author?.name == "Owner")
        #expect(response.detail.author?.id == "UC-owner")
        #expect(response.detail.trackCount == 2429)
        #expect(response.detail.duration == "135+ hours")
        #expect(response.detail.tracks.count == 100)
        #expect(response.continuationToken == "next_page_token_123")
        #expect(response.hasMore)
    }

    @Test(arguments: [true, false])
    func appendActionContinuation(hasNext: Bool) {
        let items = self.rows(3) + (hasNext ? [Make.continuationItem("next")] : [])
        let json: JSON = ["onResponseReceivedActions": [["appendContinuationItemsAction": ["continuationItems": .array(items)]]]]
        let response = PlaylistParser.parsePlaylistContinuation(json)
        #expect(response.tracks.map(\.videoId) == ["video0", "video1", "video2"])
        #expect(response.hasMore == hasNext)
        #expect(response.continuationToken == (hasNext ? "next" : nil))
    }
}
