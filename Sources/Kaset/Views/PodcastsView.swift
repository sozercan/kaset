import SwiftUI

struct PodcastsView: View {
    @State private var viewModel: PodcastsViewModel
    @Environment(PlayerService.self) private var playerService

    init(viewModel: PodcastsViewModel) {
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        MusicRootStack(item: .podcasts, title: "Podcasts", client: self.viewModel.client) { navigate in
            FeedStateView(state: self.viewModel.loadingState, retry: self.refresh) {
                LoadingView(String(localized: "Loading podcasts..."))
            } content: {
                self.content(navigate: navigate)
            }
            .refreshable { await self.viewModel.refresh() }
        }
        .task {
            if self.viewModel.loadingState == .idle {
                await self.viewModel.load()
            }
        }
    }

    private func refresh() {
        Task { await self.viewModel.refresh() }
    }

    private func content(navigate: @escaping ContextMenuNavigate) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                ForEach(self.viewModel.items) { section in
                    CarouselShelfSection(accessibilityLabel: section.title, items: section.items, contentInset: DetailContentLayout.horizontalInset) {
                        Text(section.title)
                            .windowFont(.title2)
                            .fontWeight(.bold)
                    } itemContent: { item in
                        self.card(item, navigate: navigate)
                    }
                }
                if self.viewModel.hasMore || self.viewModel.loadingState == .loadingMore {
                    LoadMoreFooter(
                        isLoading: self.viewModel.loadingState == .loadingMore,
                        title: "Load More",
                        loadingTitle: "Loading more...",
                        autoLoad: true,
                        autoLoadTrigger: self.viewModel.items.count
                    ) {
                        await self.viewModel.loadMore()
                    }
                }
            }
            .padding(.vertical, 20)
        }
        .topFade(style: .themeOnly)
    }

    @ViewBuilder
    private func card(_ item: PodcastSectionItem, navigate: @escaping ContextMenuNavigate) -> some View {
        switch item {
        case let .show(show):
            Button {
                navigate(show)
            } label: {
                MediaCard(title: show.title, subtitle: show.author, thumbnailURL: show.thumbnailURL, placeholder: "mic", size: CGSize(width: 160, height: 160))
            }
            .buttonStyle(.plain)
            .contextMenu { PodcastShowContextMenu(show: show) }
        case let .episode(episode):
            PodcastEpisodeCard(episode: episode) { self.play(episode) }
                .contextMenu { EpisodeContextMenu(episode: episode, play: { self.play(episode) }) }
        }
    }

    private func play(_ episode: PodcastEpisode) {
        Task { await self.playerService.play(song: episode.playbackSong) }
    }
}
