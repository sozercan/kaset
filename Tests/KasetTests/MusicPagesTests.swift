import Testing
@testable import Kaset

@Suite(.tags(.viewModel))
@MainActor
struct MusicPagesTests {
    @Test("Every page model that outlives an account switch is known to drop the old account's state")
    func pagesSurvivingAccountSwitchAreReviewed() {
        let reviewed: Set = [
            "home: PagedViewModel<HomeSection>", "explore: PagedViewModel<HomeSection>", "charts: PagedViewModel<HomeSection>",
            "moodsAndGenres: PagedViewModel<HomeSection>", "newReleases: PagedViewModel<HomeSection>", "search: SearchViewModel",
            "podcasts: PodcastsViewModel", "likedMusic: PlaylistDetailViewModel", "library: LibraryViewModel", "history: HistoryViewModel",
        ]
        let pages = Mirror(reflecting: MusicPages(client: MockYTMusicClient())).children
        let current = Set(pages.map { "\($0.label ?? ""): \(type(of: $0.value))" })
        #expect(
            current == reviewed,
            "SessionLifecycle.accountScopeChanged keeps these pages alive. Clear their selections and cancel their tasks there, test it, then update this list."
        )
    }
}
