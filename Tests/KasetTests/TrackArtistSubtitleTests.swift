import Testing
@testable import Kaset

@Suite(.tags(.model))
struct TrackArtistSubtitleTests {
    @Test("Matching artists are redundant regardless of case and order")
    func matchingArtistsAreRedundant() {
        #expect(TrackArtistSubtitle.isRedundant(trackArtists: ["Daft Punk"], albumArtists: ["daft punk"]))
        #expect(TrackArtistSubtitle.isRedundant(
            trackArtists: ["Pharrell Williams", "Daft Punk"],
            albumArtists: ["Daft Punk", "Pharrell Williams"]
        ))
    }

    @Test("Featured or different artists stay visible")
    func differingArtistsAreNotRedundant() {
        #expect(!TrackArtistSubtitle.isRedundant(
            trackArtists: ["Daft Punk", "Pharrell Williams"],
            albumArtists: ["Daft Punk"]
        ))
        #expect(!TrackArtistSubtitle.isRedundant(trackArtists: ["Justice"], albumArtists: ["Daft Punk"]))
    }

    @Test("Empty artist lists are never redundant")
    func emptyArtistsAreNotRedundant() {
        #expect(!TrackArtistSubtitle.isRedundant(trackArtists: [], albumArtists: []))
        #expect(!TrackArtistSubtitle.isRedundant(trackArtists: ["Daft Punk"], albumArtists: []))
    }
}
