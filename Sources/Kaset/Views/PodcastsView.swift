import SwiftUI

struct PodcastsView: View {
    let viewModel: PodcastsViewModel
    @Binding var path: NavigationPath

    var body: some View {
        MusicRootStack(title: "Podcasts", client: self.viewModel.client, path: self.$path) { navigate in
            PodcastSectionsPage(viewModel: self.viewModel, navigate: navigate)
        }
    }
}

struct PodcastSectionsPage: View {
    let viewModel: PodcastsViewModel
    let navigate: ContextMenuNavigate
    @Environment(PlayerService.self) private var playerService

    var body: some View {
        FeedStateView(state: self.viewModel.loadingState, retry: self.refresh) {
            LoadingView(String(localized: "Loading podcasts..."))
        } content: {
            self.content
        }
        .refreshable { await self.viewModel.refresh() }
        .task {
            if self.viewModel.loadingState == .idle {
                await self.viewModel.load()
            }
        }
    }

    private func refresh() {
        Task { await self.viewModel.refresh() }
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                ForEach(self.viewModel.items) { section in
                    CarouselShelfSection(accessibilityLabel: section.title, items: section.items, contentInset: DetailContentLayout.horizontalInset) {
                        Text(section.title)
                            .font(.title2)
                            .fontWeight(.bold)
                    } itemContent: { item in
                        self.card(item)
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
    private func card(_ item: PodcastSectionItem) -> some View {
        switch item {
        case let .show(show):
            Button {
                self.navigate(.podcast(show))
            } label: {
                MediaCard(title: show.title, subtitle: show.author, thumbnailURL: show.thumbnailURL, placeholder: "mic", size: CGSize(width: 160, height: 160))
            }
            .buttonStyle(.plain)
            .contextMenu { PodcastShowContextMenu(show: show, navigate: self.navigate) }
        case let .episode(episode):
            PodcastEpisodeCard(episode: episode) { self.play(episode) }
                .contextMenu { EpisodeContextMenu(episode: episode, play: { self.play(episode) }, navigate: self.navigate) }
        }
    }

    private func play(_ episode: PodcastEpisode) {
        Task { await self.playerService.play(song: episode.playbackSong) }
    }
}
