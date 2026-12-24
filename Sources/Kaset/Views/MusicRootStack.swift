import SwiftUI

struct MusicRootStack<Content: View>: View {
    let title: String
    let client: any YTMusicClientProtocol
    @Binding var path: NavigationPath
    @ViewBuilder let content: (_ navigate: @escaping ContextMenuNavigate) -> Content

    var body: some View {
        NavigationStack(path: self.$path) {
            self.content { self.path.append($0) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .deepColorText()
                .localizedNavigationTitle(self.title)
                .musicDestinations(client: self.client)
                .playerBarMusicNavigation(path: self.$path)
        }
        .playerBarMusicNavigation(path: self.$path)
        .playerBarSafeArea {
            PlayerBar()
                .playerBarMusicNavigation(path: self.$path)
        }
        .navigationSwipeBack(path: self.$path)
    }
}

struct FeedStateView<Loading: View, Content: View>: View {
    let state: LoadingState
    var requiresConnection = true
    let retry: () -> Void
    @ViewBuilder let loading: () -> Loading
    @ViewBuilder let content: () -> Content
    @State private var networkMonitor = NetworkMonitor.shared

    var body: some View {
        if self.requiresConnection, !self.networkMonitor.isConnected {
            ErrorView.offline(retry: self.retry)
        } else {
            switch self.state {
            case .idle, .loading: self.loading()
            case .loaded, .loadingMore: self.content()
            case let .error(error): ErrorView(error: error, retryAction: self.retry)
            }
        }
    }
}

struct LoadableView<Value, Content: View>: View {
    private let value: Loadable<Value>
    private let loading: String
    private let retry: @MainActor () async -> Void
    private let content: (Value) -> Content

    init(
        _ value: Loadable<Value>,
        loading: String,
        retry: @escaping @MainActor () async -> Void,
        @ViewBuilder content: @escaping (Value) -> Content
    ) {
        self.value = value
        self.loading = loading
        self.retry = retry
        self.content = content
    }

    var body: some View {
        switch self.value {
        case .idle, .loading: LoadingView(self.loading)
        case let .loaded(value), let .loadingMore(value): self.content(value)
        case let .failed(error): ErrorView(error: error) { Task { await self.retry() } }
        }
    }
}
