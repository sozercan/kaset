import Testing
@testable import Kaset

@Suite(.tags(.model))
struct PlaylistLibraryEligibilityTests {
    @Test("System collections cannot be toggled in menus or detail headers", arguments: [
        "LM", "VLLM", "RDPN", "VLRDPN", "SE", "VLSE",
    ])
    func excludesSystemCollections(id: String) {
        let playlist = TestFixtures.makePlaylist(id: id)

        #expect(!playlist.supportsLibraryToggle)
    }

    @Test("Regular playlists retain library actions", arguments: [
        "PL-test", "VLPL-test", "RDCLAK-test",
    ])
    func allowsRegularContent(id: String) {
        let playlist = TestFixtures.makePlaylist(id: id)

        #expect(playlist.supportsLibraryToggle)
    }
}
