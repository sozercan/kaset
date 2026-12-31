import SwiftUI

struct SearchBar: View {
    @Bindable var viewModel: SearchViewModel
    var isFocused: FocusState<Bool>.Binding
    @State private var selectedSuggestion = -1

    private var suggestions: [SearchSuggestion] {
        Array(self.viewModel.suggestions.prefix(7))
    }

    var body: some View {
        VStack(spacing: 12) {
            self.field
                .overlay(alignment: .top) {
                    if self.viewModel.showSuggestions {
                        self.suggestionList
                            .padding(.top, 44)
                    }
                }
                .zIndex(1)
            if self.viewModel.shouldShowFilters {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SearchFilter.chips) { self.chip($0) }
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .onChange(of: self.viewModel.query) { _, _ in
            self.selectedSuggestion = -1
            self.viewModel.fetchSuggestions()
        }
        .onChange(of: self.viewModel.suggestions) { _, _ in
            self.selectedSuggestion = -1
        }
    }

    private var field: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.artworkSecondary)
            TextField(String(localized: "Search songs, albums, artists..."), text: self.$viewModel.query)
                .textFieldStyle(.plain)
                .focused(self.isFocused)
                .onSubmit(self.submit)
                .onKeyPress(.downArrow) { self.moveSelection(by: 1) }
                .onKeyPress(.upArrow) { self.moveSelection(by: -1) }
                .onKeyPress(.escape) {
                    guard self.viewModel.showSuggestions else { return .ignored }
                    self.viewModel.clearSuggestions()
                    return .handled
                }
                .accessibilityIdentifier(AccessibilityID.Search.searchField)
            if !self.viewModel.query.isEmpty {
                Button {
                    self.viewModel.clear()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.artworkSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Clear search"))
                .accessibilityIdentifier(AccessibilityID.Search.clearButton)
            }
        }
        .padding(10)
        .compatGlass(in: .capsule)
    }

    private func submit() {
        HapticService.success()
        if let suggestion = self.suggestions[safe: self.selectedSuggestion] {
            self.viewModel.selectSuggestion(suggestion)
        } else {
            self.viewModel.search()
        }
    }

    private func moveSelection(by step: Int) -> KeyPress.Result {
        guard self.viewModel.showSuggestions else { return .ignored }
        self.selectedSuggestion = min(max(self.selectedSuggestion + step, -1), self.suggestions.count - 1)
        return .handled
    }

    private var suggestionList: some View {
        VStack(spacing: 0) {
            ForEach(Array(self.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                self.suggestionRow(suggestion, index: index)
                if index < self.suggestions.count - 1 {
                    Divider()
                        .padding(.leading, 40)
                }
            }
        }
        .compatGlass(in: .rect(cornerRadius: 8))
        .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 4)
        .accessibilityIdentifier(AccessibilityID.Search.suggestionsContainer)
    }

    private func suggestionRow(_ suggestion: SearchSuggestion, index: Int) -> some View {
        Button {
            self.viewModel.selectSuggestion(suggestion)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.artworkSecondary)
                    .frame(width: 16)
                Text(suggestion.query)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.left")
                    .font(.system(size: 10))
                    .foregroundStyle(.artworkTertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(index == self.selectedSuggestion ? AnyShapeStyle(.artworkSystemAccent.opacity(0.15)) : AnyShapeStyle(.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.Search.suggestion(index: index))
    }

    private func chip(_ filter: SearchFilter) -> some View {
        let isSelected = self.viewModel.selectedFilter == filter
        return Button {
            withAnimation(AppAnimation.spring) {
                self.viewModel.selectedFilter = filter
            }
        } label: {
            Text(filter.displayName)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? AnyShapeStyle(.artworkSystemAccent) : AnyShapeStyle(.artwork(.surface, else: .secondary.opacity(0.2))))
                .foregroundStyle(isSelected ? AnyShapeStyle(.artworkOnAccent) : AnyShapeStyle(.primary))
                .clipShape(.capsule)
        }
        .buttonStyle(.chip)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
