import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct AlbumPlaylistBrowseTests {
    private static let albumPlaylistID: AlbumID = "OLAK5uy_lqcFZTOPHGwcnP0nYMzNuY0IES0fl7Fe4"
    private static let albumBrowseID: AlbumID = "MPREb_tQfaWH32ovE"

    @Test("Playlists and album playlists browse with a VL prefix, albums and uploads as-is")
    func playlistBrowseIDs() {
        #expect(TrackCollectionID.album(Self.albumPlaylistID).browseID == "VL\(Self.albumPlaylistID)")
        #expect(TrackCollectionID.playlist("PLTEST").browseID == "VLPLTEST")
        #expect(TrackCollectionID.playlist("VLPLTEST").browseID == "VLPLTEST")
        #expect(TrackCollectionID.album(Self.albumBrowseID).browseID == Self.albumBrowseID.rawValue)
        #expect(TrackCollectionID.playlist("RDCLAKTEST").browseID == "VLRDCLAKTEST")
        #expect(TrackCollectionID.uploads.browseID == "FEmusic_library_privately_owned_tracks")
    }

    @Test("An album's VL playlist page parses its tracks and keeps the OLAK library target")
    func parseHeaderlessAlbumPlaylist() throws {
        let data = try TestFixtures.json("album_playlist_without_header")

        let detail = PlaylistParser.parse(data, id: .album(Self.albumPlaylistID)).detail

        let album = try #require(detail.collection.album)
        #expect(album.libraryTargetId == Self.albumPlaylistID.audioPlaylistID)
        #expect(album.title == "Unknown Album")
        #expect(detail.tracks.map(\.videoId) == ["wqaKHHxQFZc", "cNavPZ8GA6I", "3HuXFfq79I8"])
        #expect(detail.tracks.first?.title == "Come Together (2019 Mix)")
        #expect(detail.tracks.first?.artistsDisplay == "The Beatles")
        #expect(detail.tracks.allSatisfy { $0.album?.id == Self.albumBrowseID })
    }
}
