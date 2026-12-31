import Foundation
import Observation

@MainActor
@Observable
final class YouTubeSearchViewModel {
    private struct Context: Equatable {
        let query: String
        let filter: YouTubeSearchFilter
    }

    private enum HistoryLoad {
        case loaded
        case failed
        case superseded
    }

    private(set) var loadingState: LoadingState = .idle
    private(set) var results: YouTubeSearchResponse = .empty
    private(set) var pageAddedNoVisibleResultsWithoutShorts = false
    private(set) var recentSearches: [String]
    private(set) var accountSearchHistory: [String] = []
    private(set) var isLoadingAccountSearchHistory = false
    private(set) var searchHistoryFailure: UUID?
    var query = "" {
        didSet { self.queryChanged(from: oldValue) }
    }

    var selectedFilter: YouTubeSearchFilter = .all {
        didSet {
            guard oldValue != self.selectedFilter else { return }
            guard let context = self.context else { return self.reset() }
            self.results = .empty
            self.resultsContext = nil
            _ = self.start(context)
        }
    }

    @ObservationIgnored private var searchTask: (context: Context, task: Task<Void, Never>)?
    @ObservationIgnored private var pageTask: Task<Void, Never>?
    @ObservationIgnored private var historyTask: Task<HistoryLoad, Never>?
    @ObservationIgnored private var pendingRemovals: [String] = []
    @ObservationIgnored private var historyLoadedAt: Date?
    private var resultsContext: Context?
    let client: any YouTubeClientProtocol
    private let historyStore: YouTubeSearchHistoryStore

    init(client: any YouTubeClientProtocol, historyStore: YouTubeSearchHistoryStore = YouTubeSearchHistoryStore()) {
        self.client = client
        self.historyStore = historyStore
        self.recentSearches = historyStore.entries
    }

    var visibleRecentSearches: [String] {
        self.matchingQuery(self.recentSearches)
    }

    var visibleAccountSearchHistory: [String] {
        self.matchingQuery(self.accountSearchHistory.filter { entry in
            !self.recentSearches.contains { YouTubeSearchHistoryStore.matches($0, entry) }
        })
    }

    private var context: Context? {
        let query = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? nil : Context(query: query, filter: self.selectedFilter)
    }

    func search() async {
        guard let context = self.context else {
            self.reset()
            return
        }
        self.historyStore.record(context.query)
        self.recentSearches = self.historyStore.entries
        self.historyLoadedAt = nil
        await self.start(context).value
    }

    func search(historyEntry: String) async {
        self.query = historyEntry
        await self.search()
    }

    func loadMore() async {
        guard self.loadingState == .loaded, let token = self.results.next, self.resultsContext == self.context, self.pageTask == nil else { return }
        self.loadingState = .loadingMore
        let task = Task {
            do {
                let more = try await self.client.getSearchContinuation(continuation: token)
                guard !Task.isCancelled else { return }
                let videoCount = self.results.videos.count
                let otherCount = self.results.channels.count + self.results.playlists.count
                self.results.append(more)
                self.pageAddedNoVisibleResultsWithoutShorts = self.results.channels.count + self.results.playlists.count == otherCount
                    && self.results.videos.dropFirst(videoCount).allSatisfy(\.isShort)
            } catch {
                guard !Task.isCancelled else { return }
                if !(error is CancellationError) {
                    DiagnosticsLogger.api.error("YouTube search continuation failed: \(error.localizedDescription)")
                    self.results.next = nil
                }
            }
            self.loadingState = .loaded
            self.pageTask = nil
        }
        self.pageTask = task
        await task.value
    }

    func cancelSearch() {
        self.reset()
        self.markAccountSearchHistoryStale()
    }

    func removeRecentSearch(_ entry: String) {
        self.historyStore.remove(entry)
        self.recentSearches = self.historyStore.entries
    }

    func clearRecentSearches() {
        self.historyStore.clear()
        self.recentSearches = []
    }

    @discardableResult
    func loadAccountSearchHistory(force: Bool = false) async -> Bool {
        await self.loadHistory(force: force) == .loaded
    }

    func markAccountSearchHistoryStale() {
        self.historyTask?.cancel()
        self.historyTask = nil
        self.isLoadingAccountSearchHistory = false
        self.historyLoadedAt = nil
    }

    func removeAccountSearchHistoryEntry(_ entry: String) async {
        guard let accountEntry = self.accountSearchHistory.first(where: { YouTubeSearchHistoryStore.matches($0, entry) }) else { return }
        let matches: (String) -> Bool = { YouTubeSearchHistoryStore.matches($0, accountEntry) }
        let index = self.accountSearchHistory.firstIndex(where: matches) ?? 0
        self.historyTask?.cancel()
        self.historyTask = nil
        self.accountSearchHistory.removeAll(where: matches)
        self.pendingRemovals.append(accountEntry)
        do {
            try await self.client.removeSearchHistoryEntry(query: accountEntry)
            self.pendingRemovals.removeAll { $0 == accountEntry }
        } catch {
            self.pendingRemovals.removeAll { $0 == accountEntry }
            guard !(error is CancellationError) else {
                self.historyLoadedAt = nil
                return
            }
            DiagnosticsLogger.api.error("Removing YouTube search history entry failed: \(error.localizedDescription)")
            self.restore(accountEntry, at: index)
            return
        }
        switch await self.loadHistory(force: true) {
        case .loaded where self.accountSearchHistory.contains(where: matches):
            self.searchHistoryFailure = UUID()
        case .loaded:
            break
        case .failed:
            self.historyLoadedAt = nil
            self.restore(accountEntry, at: index)
        case .superseded:
            self.historyLoadedAt = nil
        }
    }

    private func restore(_ entry: String, at index: Int) {
        if !self.accountSearchHistory.contains(where: { YouTubeSearchHistoryStore.matches($0, entry) }) {
            self.accountSearchHistory.insert(entry, at: min(index, self.accountSearchHistory.count))
        }
        self.searchHistoryFailure = UUID()
    }

    private func loadHistory(force: Bool) async -> HistoryLoad {
        while let task = self.historyTask {
            let result = await task.value
            guard force else { return result }
        }
        if !force, let loadedAt = self.historyLoadedAt, Date().timeIntervalSince(loadedAt) < 60 {
            return .loaded
        }
        if self.historyLoadedAt == nil, self.accountSearchHistory.isEmpty {
            self.isLoadingAccountSearchHistory = true
        }
        let task = Task { await self.fetchHistory() }
        self.historyTask = task
        return await task.value
    }

    private func fetchHistory() async -> HistoryLoad {
        let result: HistoryLoad
        do {
            let history = try await self.client.getSearchHistory()
            guard !Task.isCancelled else { return .superseded }
            self.accountSearchHistory = history.filter { entry in
                !self.pendingRemovals.contains { YouTubeSearchHistoryStore.matches($0, entry) }
            }
            self.historyLoadedAt = Date()
            result = .loaded
        } catch is CancellationError {
            guard !Task.isCancelled else { return .superseded }
            result = .superseded
        } catch {
            guard !Task.isCancelled else { return .superseded }
            DiagnosticsLogger.api.error("Loading YouTube search history failed: \(error.localizedDescription)")
            result = .failed
        }
        self.historyTask = nil
        self.isLoadingAccountSearchHistory = false
        return result
    }

    private func start(_ context: Context) -> Task<Void, Never> {
        if let searchTask, searchTask.context == context {
            return searchTask.task
        }
        self.cancelInFlight()
        self.loadingState = .loading
        let task = Task {
            do {
                let results = try await self.client.search(query: context.query, filter: context.filter)
                guard !Task.isCancelled else { return }
                (self.results, self.resultsContext, self.loadingState) = (results, context, .loaded)
                self.pageAddedNoVisibleResultsWithoutShorts = false
            } catch {
                guard !Task.isCancelled else { return }
                DiagnosticsLogger.api.error("YouTube search failed: \(error.localizedDescription)")
                self.loadingState = error is CancellationError ? .idle : .error(LoadingError(from: error))
            }
            self.searchTask = nil
        }
        self.searchTask = (context, task)
        return task
    }

    private func queryChanged(from oldValue: String) {
        let old = oldValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard old != self.context?.query ?? "" else { return }
        self.cancelInFlight()
        if self.context == nil || self.resultsContext?.query != self.context?.query {
            self.reset()
        }
    }

    private func cancelInFlight() {
        self.searchTask?.task.cancel()
        self.searchTask = nil
        self.pageTask?.cancel()
        self.pageTask = nil
    }

    private func reset() {
        self.cancelInFlight()
        (self.results, self.resultsContext, self.loadingState) = (.empty, nil, .idle)
    }

    private func matchingQuery(_ entries: [String]) -> [String] {
        let typed = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? entries : entries.filter { $0.localizedCaseInsensitiveContains(typed) }
    }
}
