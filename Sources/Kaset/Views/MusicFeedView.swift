import SwiftUI

enum MusicFeedRoot {
    case home
    case explore
    case charts
    case moodsAndGenres
    case newReleases

    var navigationItem: NavigationItem {
        switch self {
        case .home: .home
        case .explore: .explore
        case .charts: .charts
        case .moodsAndGenres: .moodsAndGenres
        case .newReleases: .newReleases
        }
    }

    var scrollViewIdentifier: String {
        switch self {
        case .home: AccessibilityID.Home.scrollView
        case .explore: AccessibilityID.Explore.scrollView
        case .charts: "chartsView.scrollView"
        case .moodsAndGenres: "moodsAndGenresView.scrollView"
        case .newReleases: "newReleasesView.scrollView"
        }
    }
}

struct MusicFeedView: View {
    let root: MusicFeedRoot
    @State private var viewModel: PagedViewModel<HomeSection>

    init(_ root: MusicFeedRoot, viewModel: PagedViewModel<HomeSection>) {
        self.root = root
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        MusicRootStack(item: self.root.navigationItem, title: self.root.navigationItem.rawValue, client: self.viewModel.client) { navigate in
            HomeSectionsPage(kind: .feed(self.root), viewModel: self.viewModel, navigate: navigate)
        }
        .task {
            if self.viewModel.loadingState == .idle {
                await self.viewModel.load()
            }
        }
    }
}

struct MoodCategoryDetailView: View {
    @State private var viewModel: PagedViewModel<HomeSection>
    @Environment(\.playerBarNavigationAction) private var navigation

    init(viewModel: PagedViewModel<HomeSection>) {
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        HomeSectionsPage(kind: .moodCategory(title: self.viewModel.title), viewModel: self.viewModel) { value in
            if let artist = value as? Artist {
                self.navigation.openArtist?(artist)
            } else if let playlist = value as? Playlist {
                self.navigation.openAlbum?(playlist)
            }
        }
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
