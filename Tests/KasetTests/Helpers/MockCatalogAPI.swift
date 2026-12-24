import Foundation
@testable import Kaset

@MainActor
final class MockCatalogAPI {
    struct SectionsCall: Equatable {
        let feed: MusicFeed
        let continuation: String?
        let forceRefresh: Bool
    }

    let failure: MockFailure
    var sectionResponses: [MusicFeed: Page<HomeSection>] = [:]
    var sectionContinuations: [String: Page<HomeSection>] = [:]
    var beforeSectionsReturn: (@MainActor (SectionsCall) async -> Void)?
    var sectionsCalls: [SectionsCall] = []
    var moodCategoryResponse = HomeResponse.empty
    var moodCategoryResponses: [String: HomeResponse] = [:]
    var moodCategoryError: (any Error)?
    var moodCategoryBrowseIds: [String] = []
    var moodCategoryParams: [String?] = []
    var podcastResponse = Page<PodcastSection>(items: [])
    var podcastContinuations: [String: Page<PodcastSection>] = [:]
    var podcastSectionsCalls: [String?] = []
    var beforePodcastSectionsReturn: (@MainActor () async -> Void)?
    var searchResponse = SearchResponse.empty
    var searchResponses: [SearchFilter: SearchResponse] = [:]
    var searchErrors: [SearchFilter: any Error] = [:]
    var beforeSearchReturn: (@Sendable (String, SearchFilter) async -> Void)?
    var searchQueries: [String] = []
    var searchFilters: [SearchFilter] = []
    var searchContinuationResponses: [String: SearchResponse] = [:]
    var beforeSearchContinuationReturn: (@Sendable (String) async -> Void)?
    var getSearchContinuationTokens: [String] = []
    var searchSuggestions: [SearchSuggestion] = []
    var getSearchSuggestionsQueries: [String] = []
    var artistDetails: [ChannelID: ArtistDetail] = [:]
    var artistSongs: [String: [Song]] = [:]
    var getArtistIds: [ChannelID] = []
    var getArtistSongsBrowseIds: [String] = []
    var resetSessionStateForAccountSwitchCallCount = 0

    var moodsAndGenresResponse: HomeResponse {
        get { HomeResponse(sections: self.sectionResponses[.moodsAndGenres]?.items ?? []) }
        set { self.sectionResponses[.moodsAndGenres] = Page(items: newValue.sections) }
    }

    var songsSearchResponse: SearchResponse? {
        get { self.searchResponses[.songs] }
        set { self.searchResponses[.songs] = newValue }
    }

    var getArtistCalled: Bool {
        !self.getArtistIds.isEmpty
    }

    var getArtistSongsCalled: Bool {
        !self.getArtistSongsBrowseIds.isEmpty
    }

    var searchCalled: Bool {
        !self.searchQueries.isEmpty
    }

    var resetSessionStateForAccountSwitchCalled: Bool {
        self.resetSessionStateForAccountSwitchCallCount > 0
    }

    init(failure: MockFailure) {
        self.failure = failure
    }

    func sections(_ feed: MusicFeed, continuation: String?, forceRefresh: Bool) async throws -> Page<HomeSection> {
        let call = SectionsCall(feed: feed, continuation: continuation, forceRefresh: forceRefresh)
        self.sectionsCalls.append(call)
        await self.beforeSectionsReturn?(call)
        try self.failure.check()
        if case let .page(endpoint) = feed {
            self.moodCategoryBrowseIds.append(endpoint.browseId)
            self.moodCategoryParams.append(endpoint.params)
            if let error = self.moodCategoryError {
                throw error
            }
            return Page(items: (self.moodCategoryResponses[endpoint.params ?? ""] ?? self.moodCategoryResponse).sections)
        }
        if let continuation {
            return self.sectionContinuations[continuation] ?? Page(items: [])
        }
        return self.sectionResponses[feed] ?? Page(items: [])
    }

    func podcastSections(continuation: String?) async throws -> Page<PodcastSection> {
        self.podcastSectionsCalls.append(continuation)
        await self.beforePodcastSectionsReturn?()
        try self.failure.check()
        guard let continuation else { return self.podcastResponse }
        return self.podcastContinuations[continuation] ?? Page(items: [])
    }

    func search(_ query: String, filter: SearchFilter) async throws -> SearchResponse {
        self.searchQueries.append(query)
        await self.beforeSearchReturn?(query, filter)
        defer { self.searchFilters.append(filter) }
        if let error = self.searchErrors[filter] {
            throw error
        }
        try self.failure.check()
        let response = self.searchResponses[filter] ?? self.searchResponse
        guard filter != .all else { return response }
        return SearchResponse(items: response.items.filter(filter.matches), continuationToken: response.continuationToken)
    }

    func getSearchContinuation(token: String) async throws -> SearchResponse {
        self.getSearchContinuationTokens.append(token)
        await self.beforeSearchContinuationReturn?(token)
        try self.failure.check()
        return self.searchContinuationResponses[token] ?? .empty
    }

    func getSearchSuggestions(query: String) throws -> [SearchSuggestion] {
        self.getSearchSuggestionsQueries.append(query)
        try self.failure.check()
        return self.searchSuggestions
    }

    func getArtist(id: ChannelID) throws -> ArtistDetail {
        self.getArtistIds.append(id)
        try self.failure.check()
        guard let detail = self.artistDetails[id] else {
            throw YTMusicError.parseError(message: "Artist not found: \(id)")
        }
        return detail
    }

    func getArtistSongs(browseId: String) throws -> [Song] {
        self.getArtistSongsBrowseIds.append(browseId)
        try self.failure.check()
        return self.artistSongs[browseId] ?? []
    }

    func reset() {
        self.sectionsCalls = []
        self.beforeSectionsReturn = nil
        self.moodCategoryBrowseIds = []
        self.moodCategoryParams = []
        self.podcastSectionsCalls = []
        self.beforePodcastSectionsReturn = nil
        self.searchQueries = []
        self.searchFilters = []
        self.beforeSearchReturn = nil
        self.beforeSearchContinuationReturn = nil
        self.getSearchContinuationTokens = []
        self.getSearchSuggestionsQueries = []
        self.getArtistIds = []
        self.getArtistSongsBrowseIds = []
        self.resetSessionStateForAccountSwitchCallCount = 0
    }
}
