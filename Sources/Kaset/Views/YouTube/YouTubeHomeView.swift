import SwiftUI

struct YouTubeHomeView: View {
    @Environment(\.mainWindowScale) private var scale
    let viewModel: YouTubeHomeViewModel

    var body: some View {
        Group {
            switch self.viewModel.loadingState {
            case .idle, .loading:
                self.loadingGrid
            case let .error(error):
                ErrorView(
                    title: error.title,
                    message: error.message,
                    isRetryable: error.isRetryable
                ) {
                    Task {
                        await self.viewModel.refresh()
                    }
                }
            case .loaded, .loadingMore:
                if self.viewModel.sections.isEmpty,
                   self.viewModel.videos.isEmpty,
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
                    self.feedContent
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

    private var feedContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                ForEach(self.viewModel.sections) { section in
                    self.sectionRail(section)
                }

                if self.viewModel.hasMoreTopicRails || self.viewModel.isLoadingTopicRails {
                    LoadMoreFooter(
                        isLoading: self.viewModel.isLoadingTopicRails,
                        title: "Load more topics",
                        loadingTitle: "Loading topics...",
                        autoLoad: true,
                        autoLoadTrigger: self.viewModel.sections.count
                    ) {
                        await self.viewModel.loadMoreTopicRails()
                    }
                }

                if !self.viewModel.videos.isEmpty || self.viewModel.hasMoreVideos {
                    self.forYouGrid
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
                .windowFont(.title2)
                .fontWeight(.bold)
        } itemContent: { video in
            NavigationLink(value: YouTubeRoute.watch(video)) {
                VideoCard(video: video)
                    .frame(width: self.scale.scaled(284))
            }
            .buttonStyle(.interactiveCard)
            .youtubeFeedbackContextMenu(for: video) { action in
                self.sendFeedback(action, for: video)
            }
        }
    }

    private var forYouGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !self.viewModel.sections.isEmpty, !self.viewModel.videos.isEmpty {
                Text("For you", comment: "YouTube home recommendation grid heading")
                    .windowFont(.title2)
                    .fontWeight(.bold)
                    .padding(.horizontal, DetailContentLayout.horizontalInset)
            }

            LazyVGrid(columns: YouTubeVideoGrid.columns(for: self.scale), spacing: self.scale.scaled(20)) {
                ForEach(self.viewModel.videos) { video in
                    NavigationLink(value: YouTubeRoute.watch(video)) {
                        VideoCard(video: video)
                    }
                    .buttonStyle(.interactiveCard)
                    .youtubeFeedbackContextMenu(for: video) { action in
                        self.sendFeedback(action, for: video)
                    }
                }

                if let next = self.viewModel.next {
                    ProgressView()
                        .controlSize(.small)
                        .gridCellColumns(1)
                        .task(id: next) {
                            await self.viewModel.loadMore()
                        }
                }
            }
            .padding(.horizontal, DetailContentLayout.horizontalInset)
        }
        .task(id: self.firstThumbnailBatchKey) {
            let urls = self.viewModel.videos.prefix(12).compactMap(\.thumbnailURL)
            guard !urls.isEmpty else { return }
            await ImageCache.shared.prefetch(
                urls: Array(urls),
                targetSize: self.scale.thumbnailSize
            )
        }
    }

    private func sendFeedback(_ action: YouTubeFeedbackAction, for video: YouTubeVideo) {
        Task {
            await self.viewModel.sendFeedback(action, for: video)
        }
    }

    private var firstThumbnailBatchKey: String {
        "\(self.scale.rawValue)-" + self.viewModel.videos.prefix(12).map(\.videoId).joined(separator: ",")
    }

    private var loadingGrid: some View {
        ScrollView {
            LazyVGrid(columns: YouTubeVideoGrid.columns(for: self.scale), spacing: self.scale.scaled(20)) {
                ForEach(0 ..< 12, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        SkeletonView.rectangle(cornerRadius: 8)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                        SkeletonView.rectangle(cornerRadius: 4)
                            .frame(height: self.scale.scaled(12))
                            .frame(maxWidth: self.scale.scaled(220))
                        SkeletonView.rectangle(cornerRadius: 4)
                            .frame(height: self.scale.scaled(10))
                            .frame(maxWidth: self.scale.scaled(140))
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
