import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct LibraryContentIdentityTests {
    @Test("A partial page updates the earliest album matching either key, even after a target moves")
    func partialAlbumsFollowCurrentIdentities() {
        let first = TestFixtures.makeAlbum(id: "MPRE-a", libraryTargetId: "OLAK-a")
        let second = TestFixtures.makeAlbum(id: "MPRE-b", libraryTargetId: "OLAK-b")
        let bridge = TestFixtures.makeAlbum(id: "MPRE-a", libraryTargetId: "OLAK-b")
        let previous = LibraryContentIdentity.mergingPartialAlbums(existing: [first, second], incoming: [bridge])
        #expect(previous == [bridge, second])

        let moved = TestFixtures.makeAlbum(id: "MPRE-a", libraryTargetId: "OLAK-c")
        let restored = TestFixtures.makeAlbum(id: "MPRE-d", title: "Updated", libraryTargetId: "OLAK-b")
        let new = TestFixtures.makeAlbum(id: "OLAK-a")
        let incoming = LibraryContentIdentity.deduplicatedAlbums([moved, restored, new])
        let result = LibraryContentIdentity.mergingPartialAlbums(existing: previous, incoming: incoming)
        #expect(result == [moved, TestFixtures.makeAlbum(id: "MPRE-b", title: "Updated", libraryTargetId: "OLAK-b"), new])
    }

    @Test("A target match before an ID match wins and preserves missing metadata")
    func partialAlbumsPreferEarlierTarget() {
        let first = TestFixtures.makeAlbum(id: "MPRE-a", title: "Original", libraryTargetId: "OLAK-a")
        let second = TestFixtures.makeAlbum(id: "MPRE-b", libraryTargetId: "OLAK-b")
        let update = Album(id: second.id, title: " Unknown Album ", artists: [], thumbnailURL: nil, year: "2025", trackCount: nil, libraryTargetId: first.libraryTargetId)
        let result = LibraryContentIdentity.mergingPartialAlbums(existing: [first, second], incoming: [update])
        let expected = TestFixtures.makeAlbum(id: first.id, title: first.title, year: "2025", libraryTargetId: first.libraryTargetId)
        #expect(result == [expected, second])
    }

    @Test("Later entries can match appended albums and newly acquired IDs")
    func partialAlbumsTrackNewKeys() {
        let target = TestFixtures.makeAlbum(id: "OLAK-a")
        let promoted = TestFixtures.makeAlbum(id: "MPRE-a", libraryTargetId: target.id)
        let renamed = TestFixtures.makeAlbum(id: promoted.id, title: "Renamed")
        let result = LibraryContentIdentity.mergingPartialAlbums(existing: [], incoming: [target, promoted, renamed])
        #expect(result == [TestFixtures.makeAlbum(id: promoted.id, title: renamed.title, libraryTargetId: target.id)])
    }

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

        #expect(playlists.map(\.id) == ["PL123", "VLPL456"])
        #expect(playlists.first?.title == "Canonical")
    }

    @Test("Artist de-duplication canonicalizes equivalent IDs and keeps first metadata")
    func deduplicatedArtistsCanonicalizesEquivalentIDs() {
        let libraryArtist = Artist(
            id: "MPLAUC-channel-1",
            name: "Artist from Library",
            thumbnailURL: URL(string: "https://example.com/thumb.jpg"),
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
        #expect(artists.first?.thumbnailURL == libraryArtist.thumbnailURL)
        #expect(artists.first?.subtitle == "Library subtitle")
        #expect(artists.first?.profileKind == .artist)
    }
}
