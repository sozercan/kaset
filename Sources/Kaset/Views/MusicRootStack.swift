import SwiftUI

struct MusicRootStack<Content: View>: View {
    let item: NavigationItem
    let title: String
    let client: any YTMusicClientProtocol
    @ViewBuilder let content: (_ navigate: @escaping ContextMenuNavigate) -> Content
    @State private var navigationPath = NavigationPath()

    var body: some View {
        NavigationStack(path: self.$navigationPath) {
            self.content { self.navigationPath.append($0) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .deepColorText()
                .localizedNavigationTitle(self.title)
                .navigationDestinations(client: self.client)
                .playerBarMusicNavigation(path: self.$navigationPath)
        }
        .playerBarMusicNavigation(path: self.$navigationPath)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PlayerBar()
                .playerBarMusicNavigation(path: self.$navigationPath)
        }
        .popsNavigationStackOnSidebarReselect(path: self.$navigationPath, for: self.item)
        .navigationSwipeBack(path: self.$navigationPath)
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
