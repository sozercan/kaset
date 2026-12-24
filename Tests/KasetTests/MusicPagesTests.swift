import Testing
@testable import Kaset

@Suite(.tags(.viewModel))
@MainActor
struct MusicPagesTests {
    @Test("Every page model that outlives an account switch is known to drop the old account's state")
    func pagesSurvivingAccountSwitchAreReviewed() {
        let reviewed: Set = [
            "PagedViewModel<HomeSection>", "SearchViewModel", "PodcastsViewModel", "PlaylistDetailViewModel", "LibraryViewModel", "HistoryViewModel",
        ]
        let pages = Mirror(reflecting: MusicPages(client: MockYTMusicClient())).children
        let unreviewed = pages.map { String(describing: type(of: $0.value)) }.filter { !reviewed.contains($0) }
        #expect(!pages.isEmpty)
        #expect(
            unreviewed.isEmpty,
            "SessionLifecycle.accountScopeChanged keeps these pages alive. Clear their selections and cancel their tasks there, test it, then add them here."
        )
    }
}
