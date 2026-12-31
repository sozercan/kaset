import Testing
@testable import Kaset

struct PlaylistTrackFilterTests {
    @Test("Search matches displayed fallback metadata and preserves repeated occurrences")
    func metadata() async throws {
        let filter = PlaylistTrackFilter()
        let song = Song(id: "same", title: "Étude", artists: [], videoId: "same")
        let source = PlaylistTrackFilter.Source(tracks: [song, song], fallbackArtist: "Album, Björk", fallbackAlbum: "Début")
        for query in ["ETUDE", " bjork ", "Debut"] {
            #expect(try await filter.matches(source, query: query) == [0, 1])
        }
        #expect(try await filter.matches(source, query: "missing").isEmpty)
    }

    @Test("Filtering the same video IDs after edits and pagination uses the current positions")
    func updatedResults() async throws {
        let filter = PlaylistTrackFilter()
        let song = Song(id: "same", title: "Original", artists: [Artist(id: "a", name: "García")], videoId: "same")
        var updated = song
        updated.title = "Updated"
        #expect(try await filter.matches(.init(tracks: [song]), query: "garcia") == [0])
        #expect(try await filter.matches(.init(tracks: [song, updated]), query: "updated") == [1])
        #expect(try await filter.matches(.init(tracks: [updated]), query: "updated") == [0])
        #expect(try await filter.matches(.init(tracks: [updated]), query: "original").isEmpty)
    }
}
