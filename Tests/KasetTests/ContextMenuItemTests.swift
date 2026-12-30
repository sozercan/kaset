import Testing
@testable import Kaset

@Suite(.tags(.model))
struct ContextMenuItemTests {
    @Test("Search, home, and favorite items map to one menu item kind")
    func mapping() {
        let album = TestFixtures.makeAlbum()
        guard case .audiobook = ContextMenuItem(SearchResultItem.audiobook(album)),
              case .song = ContextMenuItem(SearchResultItem.video(TestFixtures.makeSong())),
              case .artist = ContextMenuItem(SearchResultItem.profile(TestFixtures.makeArtist())),
              case .album = ContextMenuItem(HomeSectionItem.album(album)),
              case .podcastShow = ContextMenuItem(FavoriteItem.from(TestFixtures.makePodcastShow()))
        else {
            Issue.record("Unexpected menu item kind")
            return
        }
        #expect(ContextMenuItem.audiobook(album).favorite?.contentId == album.id)
        #expect(ContextMenuItem.episode(TestFixtures.makePodcastEpisode()).favorite == nil)
        #expect(ContextMenuItem.album(album).shareURL == album.shareURL)
    }
}
