import SwiftUI

struct BrowseLinkView: View {
    let link: BrowseLink
    let client: any YTMusicClientProtocol

    var body: some View {
        switch self.link.endpoint.page {
        case .sections: BrowseSectionsView(viewModel: PagedViewModel(link: self.link, client: self.client))
        case .podcasts: BrowsePodcastsView(title: self.link.title, viewModel: PodcastsViewModel(client: self.client))
        }
    }
}

private struct BrowseSectionsView: View {
    @State private var viewModel: PagedViewModel<HomeSection>
    @Environment(\.playerBarNavigationAction) private var navigation

    init(viewModel: PagedViewModel<HomeSection>) {
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        HomeSectionsPage(kind: .link(title: self.viewModel.title), viewModel: self.viewModel) { self.navigation.open?($0) }
            .deepColorText()
            .navigationTitle(self.viewModel.title)
            .playerBarInset(hiddenOn: self.viewModel.loadingState)
            .task {
                if self.viewModel.loadingState == .idle {
                    await self.viewModel.load()
                }
            }
    }
}

private struct BrowsePodcastsView: View {
    let title: String
    @State private var viewModel: PodcastsViewModel
    @Environment(\.playerBarNavigationAction) private var navigation

    init(title: String, viewModel: PodcastsViewModel) {
        self.title = title
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        PodcastSectionsPage(viewModel: self.viewModel) { self.navigation.open?($0) }
            .deepColorText()
            .navigationTitle(self.title)
            .playerBarInset(hiddenOn: self.viewModel.loadingState)
    }
}
