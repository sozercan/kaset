import Foundation
import Observation

@MainActor
@Observable
final class SearchViewModel {
    let client: any YTMusicClientProtocol
    private(set) var loadingState: LoadingState = .idle
    private(set) var results: SearchResponse = .empty
    private(set) var suggestions: [SearchSuggestion] = []
    private var lastSearchedQuery: String?
    private var isSearchingAll = false
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var suggestionsTask: Task<Void, Never>?
    @ObservationIgnored private var suppressedSuggestionsQuery: String?

    var query = "" {
        didSet {
            self.cancelSearch()
            self.suggestionsTask?.cancel()
            if self.query != self.suppressedSuggestionsQuery {
                self.suppressedSuggestionsQuery = nil
            }
            if self.query.isEmpty {
                self.suggestions = []
                self.lastSearchedQuery = nil
                self.suppressedSuggestionsQuery = nil
            }
            if self.query.isEmpty || self.query != self.lastSearchedQuery {
                self.results = .empty
                self.loadingState = .idle
            }
        }
    }

    var selectedFilter: SearchFilter = .all {
        didSet {
            guard oldValue != self.selectedFilter, !self.query.isEmpty else { return }
            if self.lastSearchedQuery == nil {
                self.searchImmediately()
            } else {
                self.start(after: nil)
            }
        }
    }

    init(client: any YTMusicClientProtocol) {
        self.client = client
    }

    deinit {
        self.searchTask?.cancel()
        self.suggestionsTask?.cancel()
    }

    var shouldShowFilters: Bool {
        guard !self.query.isEmpty, self.lastSearchedQuery == self.query, !self.isSearchingAll else { return false }
        switch self.loadingState {
        case .loading, .loaded, .loadingMore: return true
        case .idle, .error: return false
        }
    }

    var showSuggestions: Bool {
        !self.query.isEmpty && self.query != self.suppressedSuggestionsQuery && !self.suggestions.isEmpty
            && self.results.isEmpty && self.loadingState == .idle
    }

    var hasMoreResults: Bool {
        self.selectedFilter != .all && self.results.hasMore
    }

    var filteredItems: [SearchResultItem] {
        self.results.items.filter(self.selectedFilter.matches)
    }

    func fetchSuggestions() {
        self.suggestionsTask?.cancel()
        guard !self.query.isEmpty, self.query != self.suppressedSuggestionsQuery else {
            self.suggestions = []
            return
        }
        let query = self.query
        self.suggestionsTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let suggestions = try? await self.client.getSearchSuggestions(query: query),
                  self.query == query, query != self.suppressedSuggestionsQuery
            else {
                return
            }
            self.suggestions = suggestions
        }
    }

    func selectSuggestion(_ suggestion: SearchSuggestion) {
        self.clearSuggestions()
        self.suppressedSuggestionsQuery = suggestion.query
        self.query = suggestion.query
        self.search()
    }

    func clearSuggestions() {
        self.suggestionsTask?.cancel()
        self.suggestions = []
    }

    func search() {
        self.clearSuggestions()
        self.suppressedSuggestionsQuery = self.query
        self.start(after: .milliseconds(300))
    }

    func searchImmediately() {
        self.clearSuggestions()
        self.suppressedSuggestionsQuery = self.query
        self.start(after: nil)
    }

    func loadMore() async {
        guard self.hasMoreResults, self.loadingState == .loaded, let token = self.results.continuationToken else { return }
        let base = self.results
        self.loadingState = .loadingMore
        let task = Task {
            let more = try? await self.client.getSearchContinuation(token: token)
            guard !Task.isCancelled else { return }
            if let more {
                self.results = Self.merged([base, more], next: more.continuationToken)
            }
            self.loadingState = .loaded
        }
        self.searchTask = task
        await task.value
    }

    func clear() {
        self.query = ""
        self.results = .empty
        self.suggestions = []
        self.lastSearchedQuery = nil
        self.suppressedSuggestionsQuery = nil
        self.loadingState = .idle
    }

    private func cancelSearch() {
        self.searchTask?.cancel()
        self.isSearchingAll = false
        if self.loadingState == .loadingMore {
            self.loadingState = .loaded
        }
    }

    private func start(after delay: Duration?) {
        self.cancelSearch()
        guard !self.query.isEmpty else {
            self.results = .empty
            self.loadingState = .idle
            return
        }
        self.searchTask = Task {
            if let delay {
                try? await Task.sleep(for: delay)
            }
            await self.performSearch()
        }
    }

    private func performSearch() async {
        guard !Task.isCancelled else { return }
        let query = self.query
        let filter = self.selectedFilter
        self.loadingState = .loading
        self.isSearchingAll = filter == .all
        defer {
            if !Task.isCancelled {
                self.isSearchingAll = false
            }
        }
        do {
            let response = try await filter == .all ? self.searchAll(query) : self.client.search(query, filter: filter)
            guard !Task.isCancelled else { return }
            self.results = response
            self.lastSearchedQuery = query
            self.loadingState = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            self.loadingState = .error(LoadingError(from: error))
        }
    }

    private func searchAll(_ query: String) async throws -> SearchResponse {
        let mixed = await self.attempts(query, filters: [.all])
        if case let .success(response) = mixed[0], !response.isEmpty {
            return response
        }
        if let reauth = Self.reauthError(in: mixed) {
            throw reauth
        }
        guard !Task.isCancelled else { throw CancellationError() }
        let fallbacks = await self.attempts(query, filters: SearchFilter.chips.filter { $0 != .all })
        if let reauth = Self.reauthError(in: fallbacks) {
            throw reauth
        }
        let responses = fallbacks.compactMap { try? $0.get() }
        guard !responses.isEmpty else {
            throw Self.errors(in: fallbacks + mixed).first ?? YTMusicError.unknown(message: "All-filter search failed")
        }
        return Self.merged(responses, next: nil)
    }

    private func attempts(_ query: String, filters: [SearchFilter]) async -> [Result<SearchResponse, any Error>] {
        await withTaskGroup(of: (Int, Result<SearchResponse, any Error>).self) { group in
            for (index, filter) in filters.enumerated() {
                group.addTask { await (index, self.attempt(query, filter: filter)) }
            }
            var results = [Result<SearchResponse, any Error>?](repeating: nil, count: filters.count)
            for await (index, result) in group {
                results[index] = result
            }
            return results.compactMap(\.self)
        }
    }

    private func attempt(_ query: String, filter: SearchFilter) async -> Result<SearchResponse, any Error> {
        do {
            return try await .success(self.client.search(query, filter: filter))
        } catch {
            return .failure(error)
        }
    }

    private static func errors(in attempts: [Result<SearchResponse, any Error>]) -> [any Error] {
        attempts.compactMap { attempt in
            guard case let .failure(error) = attempt else { return nil }
            return error
        }
    }

    private static func reauthError(in attempts: [Result<SearchResponse, any Error>]) -> YTMusicError? {
        self.errors(in: attempts).lazy.compactMap { $0 as? YTMusicError }.first(where: \.requiresReauth)
    }

    private static func merged(_ responses: [SearchResponse], next: String?) -> SearchResponse {
        var seen = Set<String>()
        let items = responses.flatMap(\.items).filter { seen.insert($0.contentIdentity).inserted }
        return SearchResponse(items: items, continuationToken: next)
    }
}
