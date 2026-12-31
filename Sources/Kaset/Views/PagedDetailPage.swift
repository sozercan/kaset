import SwiftUI

struct PagedDetailPage<Item: Sendable, Content: View>: View {
    let viewModel: PagedViewModel<Item>
    let loadingMessage: String
    @ViewBuilder let content: ([Item]) -> Content

    var body: some View {
        FeedStateView(state: self.viewModel.loadingState, requiresConnection: false, retry: self.retry) {
            if self.viewModel.items.isEmpty {
                LoadingView(self.loadingMessage)
            } else {
                self.content(self.viewModel.items)
                    .overlay(alignment: .top) {
                        if self.viewModel.loadingState == .loading {
                            ProgressView()
                                .frame(width: 20, height: 20)
                                .padding()
                        }
                    }
            }
        } content: {
            if self.viewModel.items.isEmpty {
                ErrorView(title: String(localized: "Nothing to show"), message: String(localized: "This list is empty."), retryAction: self.retry)
            } else {
                self.content(self.viewModel.items)
            }
        }
        .deepColorText()
        .navigationTitle(self.viewModel.title)
        .toolbarBackgroundVisibility(.hidden, for: .automatic)
        .topFade()
        .playerBarInset(hiddenOn: self.viewModel.loadingState)
        .task {
            if self.viewModel.loadingState == .idle {
                await self.viewModel.load()
            }
        }
    }

    private func retry() {
        Task { await self.viewModel.load() }
    }
}
