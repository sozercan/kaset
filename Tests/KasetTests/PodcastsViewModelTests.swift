import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct PodcastsViewModelTests {
    let client = MockYTMusicClient()
    let availability = PodcastsAvailabilityService()

    private func section(_ title: String) -> PodcastSection {
        PodcastSection(id: title, title: title, items: [.show(TestFixtures.makePodcastShow(id: "MPSPPL\(title)"))])
    }

    @Test("Loading sections pages forward and marks podcasts available")
    func loadMarksAvailable() async {
        self.client.podcastResponse = Page(items: [self.section("A")], next: "c1")
        self.client.podcastContinuations["c1"] = Page(items: [self.section("B")])
        self.availability.activateAccount("acct")
        let viewModel = PodcastsViewModel(client: self.client, availabilityService: self.availability, accountId: "acct")

        await viewModel.load()
        await viewModel.loadMore()

        #expect(viewModel.items.map(\.title) == ["A", "B"])
        #expect(!viewModel.hasMore)
        #expect(self.availability.availability == .available)
    }

    @Test(
        "A 404 or empty first page shows an empty list and marks podcasts unavailable",
        arguments: [true, false]
    )
    func notFoundMarksUnavailable(notFound: Bool) async {
        self.client.shouldThrowError = notFound ? YTMusicError.apiError(message: "HTTP 404", code: 404) : nil
        self.client.podcastResponse = Page(items: [])
        self.availability.activateAccount("acct")
        let viewModel = PodcastsViewModel(client: self.client, availabilityService: self.availability, accountId: "acct")

        await viewModel.load()

        #expect(viewModel.loadingState == .loaded)
        #expect(viewModel.items.isEmpty)
        #expect(self.availability.availability == .unavailable)
    }

    @Test("Other failures surface an error without changing availability")
    func otherErrors() async {
        self.client.shouldThrowError = YTMusicError.networkError(underlying: URLError(.timedOut))
        self.availability.activateAccount("acct")
        let viewModel = PodcastsViewModel(client: self.client, availabilityService: self.availability, accountId: "acct")

        await viewModel.load()

        guard case .error = viewModel.loadingState else {
            Issue.record("Expected error state")
            return
        }
        #expect(self.availability.availability == .unknown)
    }

    @Test("Switching accounts resets loaded sections and client session state")
    func accountSwitch() async {
        self.client.podcastResponse = Page(items: [self.section("A")])
        let viewModel = PodcastsViewModel(client: self.client, accountId: "one")
        await viewModel.load()

        viewModel.configure(availabilityService: self.availability, accountId: "one")
        #expect(viewModel.items.count == 1)
        viewModel.configure(availabilityService: self.availability, accountId: "two")

        #expect(viewModel.items.isEmpty)
        #expect(viewModel.loadingState == .idle)
        #expect(self.client.resetSessionStateForAccountSwitchCallCount == 1)
    }
}
