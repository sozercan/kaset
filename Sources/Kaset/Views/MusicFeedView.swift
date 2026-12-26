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
    @Binding var path: NavigationPath
    @State private var viewModel: PagedViewModel<HomeSection>

    init(_ root: MusicFeedRoot, viewModel: PagedViewModel<HomeSection>, path: Binding<NavigationPath>) {
        self.root = root
        self._path = path
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        MusicRootStack(title: self.root.navigationItem.rawValue, client: self.viewModel.client, path: self.$path) { navigate in
            HomeSectionsPage(kind: .feed(self.root), viewModel: self.viewModel, navigate: navigate)
        }
        .task {
            if self.viewModel.loadingState == .idle {
                await self.viewModel.load()
            }
        }
    }
}
