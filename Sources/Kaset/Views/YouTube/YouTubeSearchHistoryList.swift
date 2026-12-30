import SwiftUI

struct YouTubeSearchHistoryList: View {
    @Environment(\.themedTopFadeHeight) private var topInset
    let viewModel: YouTubeSearchViewModel
    let selectEntry: (String) -> Void

    private static let manageHistoryURL = URL(string: "https://myactivity.google.com/product/youtube")

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if !self.viewModel.visibleRecentSearches.isEmpty {
                    self.recentSection
                }

                if !self.viewModel.accountSearchHistory.isEmpty || self.viewModel.isLoadingAccountSearchHistory {
                    self.accountSection
                }
            }
            .padding(.top, self.topInset)
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .topFade(style: .themeOnly)
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.searchHistory)
    }

    @ViewBuilder private var recentSection: some View {
        self.header(String(localized: "Recent searches")) {
            Button(String(localized: "Clear")) {
                self.viewModel.clearRecentSearches()
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.clearRecentSearches)
        }
        ForEach(self.viewModel.visibleRecentSearches, id: \.self) { entry in
            self.row(entry, systemImage: "clock.arrow.circlepath") {
                self.viewModel.removeRecentSearch(entry)
            }
        }
    }

    @ViewBuilder private var accountSection: some View {
        self.header(String(localized: "YouTube search history")) {
            if self.viewModel.isLoadingAccountSearchHistory {
                ProgressView()
                    .controlSize(.small)
            } else if let url = Self.manageHistoryURL {
                Link(String(localized: "Manage"), destination: url)
                    .help(String(localized: "Review and delete YouTube search history in your Google Account"))
                    .environment(\.openURL, OpenURLAction { url in
                        self.viewModel.markAccountSearchHistoryStale()
                        return .systemAction(url)
                    })
            }
        }
        .padding(.top, self.viewModel.visibleRecentSearches.isEmpty ? 0 : 12)
        ForEach(self.viewModel.visibleAccountSearchHistory, id: \.self) { entry in
            self.row(entry, systemImage: "magnifyingglass") {
                Task {
                    await self.viewModel.removeAccountSearchHistoryEntry(entry)
                }
            }
        }
    }

    private func header(
        _ title: String,
        @ViewBuilder accessory: () -> some View
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.bold())
            Spacer()
            accessory()
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func row(_ entry: String, systemImage: String, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Button {
                self.selectEntry(entry)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: systemImage)
                        .foregroundStyle(.artworkSecondary)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    Text(entry)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.interactiveRow)

            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.artworkSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Remove from search history"))
            .accessibilityLabel(String(localized: "Remove “\(entry)” from search history"))
        }
    }
}
