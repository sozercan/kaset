import Testing
@testable import Kaset

@Suite(.tags(.model))
struct PlaylistLibraryEligibilityTests {
    @Test("System collections cannot be added to the library", arguments: [
        "LM", "VLLM", "RDPN", "VLRDPN", "SE", "VLSE", Playlist.uploadedSongsBrowseID,
    ])
    func excludesSystemCollections(id: String) {
        let playlist = TestFixtures.makePlaylist(id: id)

        #expect(!playlist.supportsLibraryToggle)
    }

    @Test("Regular playlists and albums retain library actions", arguments: [
        "PL-test", "VLPL-test", "MPRE-test", "OLAK-test",
    ])
    func allowsRegularContent(id: String) {
        let playlist = TestFixtures.makePlaylist(id: id)

        #expect(playlist.supportsLibraryToggle)
    }
}
