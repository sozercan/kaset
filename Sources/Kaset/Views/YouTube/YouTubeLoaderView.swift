import SwiftUI

struct YouTubeLoaderView<Value: Sendable, Content: View>: View {
    let loader: YouTubeLoader<Value>
    var empty: YouTubeEmptyState?
    var isEmpty: (Value) -> Bool = { _ in false }
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        Group {
            switch self.loader.state {
            case .idle, .loading:
                LoadingView()
            case let .error(error):
                ErrorView(title: error.title, message: error.message, isRetryable: error.isRetryable) {
                    Task { await self.loader.refresh() }
                }
            case .loaded, .loadingMore:
                if let value = self.loader.value {
                    if let empty, self.isEmpty(value) {
                        empty
                    } else {
                        self.content(value)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: ObjectIdentifier(self.loader)) {
            await self.loader.load()
        }
    }
}
