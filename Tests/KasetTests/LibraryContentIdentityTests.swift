import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct LibraryContentIdentityTests {
    @Test("Playlist de-duplication keeps first equivalent item")
    func deduplicatedPlaylistsKeepsFirstEquivalentItem() {
        let canonicalPlaylist = TestFixtures.makePlaylist(id: "PL123", title: "Canonical")
        let browsePlaylist = TestFixtures.makePlaylist(id: "VLPL123", title: "Browse")
        let otherPlaylist = TestFixtures.makePlaylist(id: "VLPL456", title: "Other")

        let playlists = LibraryContentIdentity.deduplicatedPlaylists([
            canonicalPlaylist,
            browsePlaylist,
            otherPlaylist,
        ])

        #expect(playlists.map(\.id) == ["PL123", "PL456"])
        #expect(playlists.first?.title == "Canonical")
    }

    @Test("Library artist IDs are the channel's ID")
    func libraryArtistIDsAreChannelIDs() {
        let artist = Artist(id: "MPLAUC-channel-1", name: "Artist 1")
        #expect(artist.id == "UC-channel-1")
        #expect(artist.id.rawValue == "UC-channel-1")
    }

    @Test("Artist de-duplication canonicalizes equivalent IDs and keeps first metadata")
    func deduplicatedArtistsCanonicalizesEquivalentIDs() {
        let libraryArtist = Artist(
            id: "MPLAUC-channel-1",
            name: "Artist from Library",
            thumbnailURL: nil,
            subtitle: "Library subtitle",
            profileKind: .artist
        )
        let channelArtist = Artist(
            id: "UC-channel-1",
            name: "Artist from Channel",
            thumbnailURL: nil,
            subtitle: "Channel subtitle",
            profileKind: .profile
        )

        let artists = LibraryContentIdentity.deduplicatedArtists([libraryArtist, channelArtist])

        #expect(artists.count == 1)
        #expect(artists.first?.id == "UC-channel-1")
        #expect(artists.first?.name == "Artist from Library")
        #expect(artists.first?.subtitle == "Library subtitle")
        #expect(artists.first?.profileKind == .artist)
    }
}
