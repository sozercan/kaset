import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct MusicIDTests {
    @Test("Both forms of a playlist ID are the same playlist")
    func playlistForms() throws {
        let id: PlaylistID = "VLPL123"
        #expect(id == "PL123")
        #expect(id.rawValue == "PL123")
        #expect(id.browseID == "VLPL123")
        let decoded = try JSONDecoder().decode([PlaylistID].self, from: Data(#"["VLPL123", "PL123"]"#.utf8))
        #expect(Set(decoded) == [id])
        #expect(try String(bytes: JSONEncoder().encode([id]), encoding: .utf8) == #"["PL123"]"#)
    }

    @Test("Only mixes are radio playlists", arguments: [
        (PlaylistID("RDCLAKx"), true), ("VLRDEMx", true), ("RDPN", false), ("PLRD", false), ("LM", false),
    ])
    func radio(id: PlaylistID, expected: Bool) {
        #expect(id.isRadio == expected)
    }

    @Test("Albums browse by page ID or by their prefixed audio playlist")
    func albumForms() {
        #expect(AlbumID("MPREb_x").browseID == "MPREb_x")
        #expect(AlbumID("MPREb_x").audioPlaylistID == nil)
        #expect(AlbumID("VLOLAKx") == "OLAKx")
        #expect(AlbumID("OLAKx").browseID == "VLOLAKx")
        #expect(AlbumID("OLAK5uy-with-hyphens").isBrowsable)
        #expect(!AlbumID("550e8400-e29b-41d4-a716-446655440000").isBrowsable)
    }

    @Test("Saved songs drop albums that never had a page")
    func unlinkedSavedAlbum() throws {
        let saved = { (albumID: AlbumID) in
            var song = TestFixtures.makeSong(id: "v")
            song.album = TestFixtures.makeAlbum(id: albumID)
            return try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(song)).album?.id
        }
        #expect(try saved("MPREb_x") == "MPREb_x")
        #expect(try saved("550e8400-e29b-41d4-a716-446655440000") == nil)
    }

    @Test("Browse targets are recognized by their ID form", arguments: [
        ("MPREb_x", BrowseTarget.album("MPREb_x")),
        ("VLOLAKx", .album("OLAKx")),
        ("VLPLx", .playlist("PLx")),
        ("RDCLAKx", .playlist("RDCLAKx")),
        ("UCx", .artist("UCx")),
        ("MPSPPLx", .podcastShow("MPSPPLx")),
        ("FEmusic_charts", nil),
    ] as [(String, BrowseTarget?)])
    func browseTargets(id: String, expected: BrowseTarget?) {
        #expect(BrowseTarget(browseId: id) == expected)
    }

    @Test("A page type outranks the ID form")
    func pageTypes() {
        #expect(BrowseTarget(browseId: "UCx", pageType: "MUSIC_PAGE_TYPE_USER_CHANNEL") == .profile("UCx"))
        #expect(BrowseTarget(browseId: "FEx", pageType: "MUSIC_PAGE_TYPE_AUDIOBOOK") == .album("FEx"))
    }
}
