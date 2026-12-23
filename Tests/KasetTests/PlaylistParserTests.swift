import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct PlaylistParserTests {
    private typealias Make = InnerTubeFixtures

    private func detail(_ json: JSON, id: TrackCollectionID = .playlist("VL123")) -> TrackCollectionDetail {
        PlaylistParser.parse(json, id: id).detail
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
    func parsesFixtureHeaderAndTracks() throws {
        let detail = try self.detail(TestFixtures.json("playlist_detail"))
        let playlist = try #require(detail.collection.playlist)
        #expect(playlist.id == "VL123")
        #expect(playlist.title == "Test Playlist")
        #expect(playlist.description == "A great playlist for testing")
        #expect(playlist.author?.name == "Test User")
        #expect(detail.tracks.first?.videoId == "playlist-track-1")
        #expect(detail.tracks.first?.title == "Playlist Track 1")
    }

    @Test
    func emptyResponseFallsBackToUnknownPlaylist() {
        let detail = self.detail([:], id: .playlist("VL789"))
        #expect(detail.collection.id == .playlist("VL789"))
        #expect(detail.collection.playlist != nil && detail.collection.playlist?.title == nil)
        #expect(detail.tracks.isEmpty)
    }

    @Test(arguments: [TrackCollectionID.album("MPRE12345"), .album("OLAK12345"), .playlist("VL12345"), .playlist("RDCLAK"), .uploads])
    func pageKeepsTheRequestedCollectionKind(id: TrackCollectionID) {
        #expect(self.detail(self.page(rows: self.rows(1)), id: id).collection.id == id)
    }

    @Test
    func albumUsesSecondSubtitleArtist() throws {
        let header: JSON = ["musicDetailHeaderRenderer": [
            "title": Make.runs("Album Title"),
            "subtitle": Make.runs("Album"),
            "secondSubtitle": ["runs": [Make.browseRun("Album Artist", id: "UCALBUMARTIST"), ["text": " • "], ["text": "1 song"]]],
        ]]
        let detail = self.detail(Make.browsePage(header: header, sections: [Make.shelf(self.rows(1))]), id: .album("MPRE-album"))
        let album = try #require(detail.collection.album)
        #expect(album.artists.map(\.name) == ["Album Artist"])
        #expect(album.artists.map(\.linkID) == ["UCALBUMARTIST"])
        #expect(album.trackCount == 1)
    }

    @Test
    func albumLibraryTargetComesOnlyFromAlbumHeader() {
        let button: JSON = ["musicPlayButtonRenderer": ["playNavigationEndpoint": ["watchPlaylistEndpoint": ["playlistId": "OLAK-library-target"]]]]
        let related: [String: JSON] = ["relatedAlbum": ["playlistId": "OLAK-unrelated-target"]]
        let withHeader = self.page(rows: self.rows(1), extra: related.merging(["albumHeader": ["musicResponsiveHeaderRenderer": ["buttons": [button]]]]) { $1 })
        #expect(self.detail(withHeader, id: .album("MPRE-album")).collection.album?.libraryTargetId == "OLAK-library-target")
        #expect(self.detail(self.page(rows: self.rows(1), extra: related), id: .album("MPRE-album")).collection.album?.libraryTargetId == nil)
    }

    @Test
    func responsiveAlbumUsesStraplineArtistAndDuration() throws {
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
        let detail = self.detail(json, id: .album("MPRE-test-album"))
        let album = try #require(detail.collection.album)
        #expect(album.artists.map(\.name) == ["Test Artist"])
        #expect(album.artists.map(\.linkID) == ["UCTESTARTIST"])
        #expect(detail.duration == "2 minutes, 42 seconds")
        #expect(detail.tracks.first?.artists.isEmpty == true)
    }

    @Test
    func deleteEligibilityRequiresDeleteAction() {
        let item: JSON = ["menuNavigationItemRenderer": ["navigationEndpoint": ["urlEndpoint": ["url": "https://music.youtube.com/playlist/delete?list=VL-owned"]]]]
        let owned = self.page(rows: self.rows(1), extra: ["actions": ["menuRenderer": ["items": [item]]]])
        #expect(self.detail(owned, id: .playlist("VL-owned")).collection.canDelete)
        #expect(!self.detail(self.page(rows: self.rows(1)), id: .playlist("VL-saved")).collection.canDelete)
    }

    @Test
    func playlistDecodingDefaultsCanDeleteToFalse() throws {
        let json = #"{"id":"VL-old-cache","title":"Old Cache","description":null,"thumbnailURL":null,"trackCount":null}"#
        #expect(try !JSONDecoder().decode(Playlist.self, from: Data(json.utf8)).canDelete)
    }

    @Test
    func uploadedSongsAreTheirOwnCollection() {
        let row = { (id: String, title: String, artist: String) in
            Make.row(id, title, columns: [Make.runs(artist, " • ", "Uploaded Album")])
        }
        let json = Make.browsePage(sections: [Make.shelf([
            row("upload-video-1", "Uploaded Track 1", "Uploaded Artist"),
            row("upload-video-2", "Uploaded Track 2", "Another Uploaded Artist"),
            Make.continuationItem("uploaded-next-page"),
        ])])
        let uploads = LibraryContentParser.parseUploadedSongs(json)
        let response = PlaylistParser.parse(json, id: .uploads)
        #expect(uploads?.trackCount == 2)
        #expect(response.detail.collection.id == .uploads)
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
        #expect(detail.collection.trackCount == 1)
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
        let response = PlaylistParser.parse(json, id: .playlist("VL-big-playlist"))
        #expect(response.detail.collection.displayTitle == "Best Video Game Music")
        #expect(response.detail.collection.playlist?.author?.name == "Owner")
        #expect(response.detail.collection.playlist?.author?.linkID == "UC-owner")
        #expect(response.detail.collection.trackCount == 2429)
        #expect(response.detail.duration == "135+ hours")
        #expect(response.detail.tracks.count == 100)
        #expect(response.continuationToken == "next_page_token_123")
    }

    @Test(arguments: [true, false])
    func appendActionContinuation(hasNext: Bool) {
        let items = self.rows(3) + (hasNext ? [Make.continuationItem("next")] : [])
        let json: JSON = ["onResponseReceivedActions": [["appendContinuationItemsAction": ["continuationItems": .array(items)]]]]
        let response = PlaylistParser.parsePlaylistContinuation(json)
        #expect(response.entries.map(\.song.videoId) == ["video0", "video1", "video2"])
        #expect(response.continuationToken == (hasNext ? "next" : nil))
    }
}
