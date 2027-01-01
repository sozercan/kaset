import SwiftUI

struct YouTubeHomeView: View {
    let viewModel: YouTubeHomeViewModel

    var body: some View {
        Group {
            switch self.viewModel.loadingState {
            case .idle, .loading:
                self.loadingGrid
            case let .error(error):
                ErrorView(error: error) { Task { await self.viewModel.refresh() } }
            case .loaded, .loadingMore:
                let showShorts = SettingsManager.shared.showYouTubeShorts
                let videos = self.viewModel.videos.forDiscovery(showShorts: showShorts)
                let sections = self.viewModel.sections.compactMap { section -> YouTubeHomeSection? in
                    var section = section
                    section.videos = section.videos.forDiscovery(showShorts: showShorts)
                    return section.videos.isEmpty ? nil : section
                }
                if sections.isEmpty, videos.isEmpty,
                   !self.viewModel.hasMoreVideos,
                   !self.viewModel.hasMoreTopicRails,
                   !self.viewModel.isLoadingTopicRails
                {
                    YouTubeEmptyState(
                        title: String(localized: "No recommendations yet"),
                        systemImage: "play.rectangle",
                        description: Text("Watch some videos to build your feed.", comment: "Empty YouTube home feed description")
                    )
                } else {
                    self.feedContent(sections: sections, videos: videos)
                }
            }
        }
        .overlay(alignment: .top) {
            YouTubeFeedbackToastOverlay(viewModel: self.viewModel)
        }
        .navigationTitle(Text("Home", comment: "YouTube home feed title"))
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.homeGrid)
        .task(id: ObjectIdentifier(self.viewModel)) {
            await self.viewModel.load()
        }
    }

    private func feedContent(sections: [YouTubeHomeSection], videos: [YouTubeVideo]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                ForEach(sections) { section in
                    self.sectionRail(section)
                }

                if self.viewModel.hasMoreTopicRails || self.viewModel.isLoadingTopicRails {
                    LoadMoreFooter(
                        isLoading: self.viewModel.isLoadingTopicRails,
                        title: "Load More",
                        loadingTitle: "Loading more...",
                        autoLoad: true,
                        autoLoadTrigger: sections.count
                    ) {
                        await self.viewModel.loadMoreTopicRails()
                    }
                }

                if !videos.isEmpty || self.viewModel.hasMoreVideos {
                    self.forYouGrid(videos, showsTitle: !sections.isEmpty && !videos.isEmpty)
                }
            }
            .padding(.vertical, 20)
        }
        .topFade(style: .themeOnly)
        .pullToRefresh {
            await self.viewModel.refresh()
        }
    }

    private func sectionRail(_ section: YouTubeHomeSection) -> some View {
        CarouselShelfSection(
            accessibilityLabel: section.title,
            items: section.videos,
            itemAlignment: .top,
            contentInset: DetailContentLayout.horizontalInset
        ) {
            Text(section.title)
                .font(.title2)
                .fontWeight(.bold)
        } itemContent: { video in
            NavigationLink(value: YouTubeRoute.watch(video)) {
                VideoCard(video: video)
                    .frame(width: 284)
            }
            .buttonStyle(.interactiveCard)
            .youtubeFeedbackContextMenu(for: video) { action in
                self.sendFeedback(action, for: video)
            }
        }
    }

    private func forYouGrid(_ videos: [YouTubeVideo], showsTitle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsTitle {
                Text("For you", comment: "YouTube home recommendation grid heading")
                    .font(.title2)
                    .fontWeight(.bold)
                    .padding(.horizontal, DetailContentLayout.horizontalInset)
            }

            LazyVGrid(columns: YouTubeVideoGrid.columns, spacing: 20) {
                ForEach(videos) { video in
                    NavigationLink(value: YouTubeRoute.watch(video)) {
                        VideoCard(video: video)
                    }
                    .buttonStyle(.interactiveCard)
                    .youtubeFeedbackContextMenu(for: video) { action in
                        self.sendFeedback(action, for: video)
                    }
                }

                if self.viewModel.hasMoreVideos {
                    LoadMoreFooter(isLoading: self.viewModel.loadingState == .loadingMore, title: "Load More", loadingTitle: "Loading more...", autoLoad: true, autoLoadTrigger: videos.count) {
                        await self.viewModel.loadMore()
                    }
                }
            }
            .padding(.horizontal, DetailContentLayout.horizontalInset)
        }
        .task(id: videos.prefix(12).map(\.videoId)) {
            let urls = videos.prefix(12).compactMap(\.thumbnailURL)
            guard !urls.isEmpty else { return }
            await ImageCache.shared.prefetch(
                urls: Array(urls),
                targetSize: CGSize(width: 320, height: 180)
            )
        }
    }

    private func sendFeedback(_ action: YouTubeFeedbackAction, for video: YouTubeVideo) {
        Task {
            await self.viewModel.sendFeedback(action, for: video)
        }
    }

    private var loadingGrid: some View {
        ScrollView {
            LazyVGrid(columns: YouTubeVideoGrid.columns, spacing: 20) {
                ForEach(0 ..< 12, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        SkeletonView.rectangle(cornerRadius: 8)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                        SkeletonView.rectangle(cornerRadius: 4)
                            .frame(width: 220, height: 12)
                        SkeletonView.rectangle(cornerRadius: 4)
                            .frame(width: 140, height: 10)
                    }
                }
            }
            .padding(.vertical, 20)
            .detailScrollContentInset()
        }
        .disabled(true)
    }
}

extension AccessibilityID.YouTubeContent {
    static let homeGrid = "youtubeContent.homeGrid"
}
