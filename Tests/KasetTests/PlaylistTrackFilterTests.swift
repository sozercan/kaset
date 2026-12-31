import Testing
@testable import Kaset

struct PlaylistTrackFilterTests {
    @Test("Search matches displayed fallback metadata and preserves repeated occurrences")
    func metadata() async throws {
        let filter = PlaylistTrackFilter()
        let song = Song(id: "same", title: "Étude", artists: [], videoId: "same")
        let fields = PlaylistTrackFilter.Fields(song, fallbackArtist: "Album, Björk", fallbackAlbum: "Début")
        for query in ["ETUDE", " bjork ", "Debut"] {
            #expect(try await filter.matches([fields, fields], query: query) == [0, 1])
        }
        #expect(try await filter.matches([fields], query: "missing").isEmpty)
    }

    @Test("Filtering the same video IDs after edits and pagination uses the current positions")
    func updatedResults() async throws {
        let filter = PlaylistTrackFilter()
        let song = Song(id: "same", title: "Original", artists: [Artist(id: "a", name: "García")], videoId: "same")
        let first = PlaylistTrackFilter.Fields(song, fallbackArtist: nil, fallbackAlbum: nil)
        var updated = song
        updated.title = "Updated"
        let second = PlaylistTrackFilter.Fields(updated, fallbackArtist: nil, fallbackAlbum: nil)
        #expect(try await filter.matches([first], query: "garcia") == [0])
        #expect(try await filter.matches([first, second], query: "updated") == [1])
        #expect(try await filter.matches([second], query: "updated") == [0])
        #expect(try await filter.matches([second], query: "original").isEmpty)
    }
}
