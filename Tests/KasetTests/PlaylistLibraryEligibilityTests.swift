import Testing
@testable import Kaset

@Suite(.tags(.model))
struct PlaylistLibraryEligibilityTests {
    @Test("System collections cannot be toggled in menus or detail headers", arguments: [
        "LM", "VLLM", "RDPN", "VLRDPN", "SE", "VLSE",
    ])
    func excludesSystemCollections(id: PlaylistID) {
        let playlist = TestFixtures.makePlaylist(id: id)

        #expect(playlist.id.isSystemList)
    }

    @Test("Regular playlists retain library actions", arguments: [
        "PL-test", "VLPL-test", "RDCLAK-test",
    ])
    func allowsRegularContent(id: PlaylistID) {
        let playlist = TestFixtures.makePlaylist(id: id)

        #expect(!playlist.id.isSystemList)
    }
}
