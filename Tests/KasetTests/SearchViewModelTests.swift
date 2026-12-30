import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.viewModel), .timeLimit(.minutes(1)))
@MainActor
struct SearchViewModelTests {
    var mockClient: MockYTMusicClient
    var viewModel: SearchViewModel

    init() {
        self.mockClient = MockYTMusicClient()
        self.viewModel = SearchViewModel(client: self.mockClient)
    }

    func waitForSuggestionFetch(
        query: String,
        timeout: Duration = .seconds(3)
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout

        while clock.now < deadline {
            if self.mockClient.getSearchSuggestionsQueries.contains(query) {
                return
            }
            try? await Task.sleep(for: .milliseconds(25))
        }

        Issue.record("Timed out waiting for suggestion fetch for query: \(query)")
    }

    func waitUntil(
        _ condition: @autoclosure () -> Bool,
        description: String,
        timeout: Duration = .seconds(3)
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout

        while clock.now < deadline {
            if condition() {
                return
            }
            try? await Task.sleep(for: .milliseconds(10))
        }

        Issue.record("Timed out waiting for \(description)")
    }

    @Test("Clear resets state")
    func clearResetsState() {
        self.viewModel.query = "test query"
        self.viewModel.selectedFilter = .songs

        self.viewModel.clear()

        #expect(self.viewModel.query.isEmpty)
        #expect(self.viewModel.loadingState == .idle)
        #expect(self.viewModel.results.allItems.isEmpty)
    }

    @Test("Albums filter preserves audiobook semantics")
    func albumsFilterIncludesAudiobooks() async {
        let album = Album(
            id: "MPREalbum",
            title: "Album",
            artists: [],
            thumbnailURL: nil,
            year: nil,
            trackCount: nil
        )
        let audiobook = Album(
            id: "MPREb_audiobook",
            title: "Audiobook",
            artists: [],
            thumbnailURL: nil,
            year: nil,
            trackCount: nil
        )
        self.mockClient.searchResponses[.albums] = SearchResponse(items: [
            .album(album),
            .audiobook(audiobook),
        ])

        self.viewModel.query = "spoken word"
        self.viewModel.selectedFilter = .albums
        self.viewModel.searchImmediately()
        await self.waitUntil(
            self.viewModel.filteredItems.count == 2,
            description: "album and audiobook results"
        )

        #expect(self.viewModel.filteredItems.map(\.id) == [
            "album-MPREalbum",
            "audiobook-MPREb_audiobook",
        ])
    }

    @Test("Selecting suggestion suppresses follow-up autocomplete fetch")
    func selectingSuggestionSuppressesFollowUpAutocompleteFetch() async throws {
        let suggestion = SearchSuggestion(query: "daft punk")
        self.mockClient.searchSuggestions = [suggestion]

        self.viewModel.selectSuggestion(suggestion)

        self.viewModel.fetchSuggestions()
        try await Task.sleep(for: .milliseconds(250))

        #expect(self.viewModel.query == suggestion.query)
        #expect(self.viewModel.suggestions.isEmpty)
        #expect(self.viewModel.showSuggestions == false)
        #expect(self.mockClient.getSearchSuggestionsQueries.isEmpty)
    }

    @Test("Editing after submitted suggestion re-enables autocomplete")
    func editingAfterSubmittedSuggestionReenablesAutocomplete() async {
        let suggestion = SearchSuggestion(query: "daft punk")
        self.mockClient.searchSuggestions = [SearchSuggestion(query: "daft punk random access memories")]

        self.viewModel.selectSuggestion(suggestion)
        self.viewModel.query = "daft punk r"
        self.viewModel.fetchSuggestions()
        await self.waitForSuggestionFetch(query: "daft punk r")

        #expect(self.mockClient.getSearchSuggestionsQueries == ["daft punk r"])
        #expect(self.viewModel.suggestions.count == 1)
        #expect(self.viewModel.showSuggestions == true)
    }

    @Test("Filter chips remain visible after empty filtered search")
    func filterChipsRemainVisibleAfterEmptyFilteredSearch() async {
        self.mockClient.searchResponse = .empty
        self.viewModel.query = "Versus Music Official"
        self.viewModel.selectedFilter = .artists

        self.viewModel.searchImmediately()
        await self.waitUntil(
            self.viewModel.loadingState == .loaded,
            description: "filtered search to load"
        )

        #expect(self.viewModel.loadingState == .loaded)
        #expect(self.viewModel.filteredItems.isEmpty)
        #expect(self.viewModel.shouldShowFilters)
    }
}
