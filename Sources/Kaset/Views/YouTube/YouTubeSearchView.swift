import SwiftUI

struct YouTubeSearchView: View {
    @Bindable var viewModel: YouTubeSearchViewModel
    @FocusState private var isSearchFieldFocused: Bool
    @State private var settings = SettingsManager.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsHistoryFailure = false
    @State private var activation = UUID()

    var body: some View {
        VStack(spacing: 0) {
            self.searchHeader

            Group {
                switch self.viewModel.loadingState {
                case .idle:
                    self.idleContent
                case .loading:
                    LoadingView()
                case let .error(error):
                    ErrorView(
                        title: error.title,
                        message: error.message,
                        isRetryable: error.isRetryable
                    ) {
                        Task {
                            await self.viewModel.search()
                        }
                    }
                case .loaded, .loadingMore:
                    let results = self.visibleResults
                    if results.isEmpty, results.next == nil {
                        ContentUnavailableView.search(text: self.viewModel.query)
                    } else {
                        YouTubeSearchResultsList(
                            viewModel: self.viewModel, results: results,
                            requiresManualPaging: self.settings.hideYouTubeShorts && self.viewModel.pageAddedNoVisibleResultsWithoutShorts
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(Text("Search", comment: "YouTube search title"))
        .task(id: HistoryRefreshKey(isIdle: self.isIdle, activation: self.activation)) {
            guard self.isIdle else { return }
            await self.viewModel.loadAccountSearchHistory()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            self.activation = UUID()
        }
        .overlay(alignment: .top) {
            if self.showsHistoryFailure {
                self.historyFailureToast
            }
        }
        .animation(self.reduceMotion ? nil : .spring(duration: 0.3), value: self.showsHistoryFailure)
        .onChange(of: self.viewModel.searchHistoryFailure) { _, _ in
            self.showsHistoryFailure = true
        }
    }

    private struct HistoryRefreshKey: Equatable {
        let isIdle: Bool
        let activation: UUID
    }

    private var visibleResults: YouTubeSearchResponse {
        var results = self.viewModel.results
        if self.settings.hideYouTubeShorts {
            results.videos.removeAll(where: \.isShort)
        }
        return results
    }

    private var isIdle: Bool {
        if case .idle = self.viewModel.loadingState {
            return true
        }
        return false
    }

    private var historyFailureToast: some View {
        ToastView(
            message: String(localized: "Couldn't update YouTube search history."),
            isError: true
        ) {
            self.showsHistoryFailure = false
        }
        .padding(.top, 12)
        .task(id: self.viewModel.searchHistoryFailure) {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self.showsHistoryFailure = false
        }
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var searchHeader: some View {
        VStack(spacing: 10) {
            self.searchField

            Picker(String(localized: "Filter"), selection: self.$viewModel.selectedFilter) {
                ForEach(YouTubeSearchFilter.allCases) { filter in
                    Text(filter.displayName).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.searchFilter)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.artworkSecondary)
                .accessibilityHidden(true)

            TextField(
                String(localized: "Search YouTube"),
                text: self.$viewModel.query
            )
            .textFieldStyle(.plain)
            .focused(self.$isSearchFieldFocused)
            .onSubmit {
                Task {
                    await self.viewModel.search()
                }
            }
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.searchField)

            if !self.viewModel.query.isEmpty {
                Button {
                    self.viewModel.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.artworkSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Clear search"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.5), in: Capsule())
    }

    @ViewBuilder private var idleContent: some View {
        if self.viewModel.visibleRecentSearches.isEmpty,
           self.viewModel.visibleAccountSearchHistory.isEmpty,
           !self.viewModel.isLoadingAccountSearchHistory
        {
            ContentUnavailableView {
                Label(String(localized: "Search YouTube"), systemImage: "magnifyingglass")
            } description: {
                Text("Find videos, channels, and playlists.", comment: "YouTube search empty state")
            }
        } else {
            YouTubeSearchHistoryList(viewModel: self.viewModel) { entry in
                self.isSearchFieldFocused = false
                Task {
                    await self.viewModel.search(historyEntry: entry)
                }
            }
        }
    }
}

extension AccessibilityID.YouTubeContent {
    static let searchField = "youtubeContent.searchField"
    static let searchFilter = "youtubeContent.searchFilter"
    static let searchResults = "youtubeContent.searchResults"
    static let searchHistory = "youtubeContent.searchHistory"
    static let clearRecentSearches = "youtubeContent.clearRecentSearches"
}
