import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct ContentIdentityTests {
    @Test("Album IDs with dashes stay navigable", arguments: [
        ("OLAK5uy_a-b", true), ("MPREb_a-b", true), ("MPREb_ab", true), (UUID().uuidString, false),
    ])
    func navigableAlbums(id: String, expected: Bool) {
        #expect(Album(id: id, title: "Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil).hasNavigableId == expected)
    }

    @Test("A new video counterpart changes a home card")
    func cardContent() {
        let song = Song(id: "a", title: "A", artists: [], videoId: "a")
        var withVideo = song
        withVideo.videoCounterpartId = "b"
        #expect(HomeSectionItem.song(song).hasSameCardContent(as: .song(song)))
        #expect(!HomeSectionItem.song(song).hasSameCardContent(as: .song(withVideo)))
    }

    @MainActor
    @Test("Favorite descriptions skip empty and repeated details")
    func favoriteDescriptions() {
        let artist = FavoriteItem.from(TestFixtures.makeArtist(name: "Björk"))
        #expect(artist.accessibilityDescription == "\(artist.title), \(artist.typeLabel)")
        let song = FavoriteItem.from(Song(id: "a", title: "A", artists: [], videoId: "a"))
        #expect(song.accessibilityDescription == "A, \(song.typeLabel)")
    }
}
