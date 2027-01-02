import SwiftUI

extension [YouTubeVideo] {
    func forDiscovery(showShorts: Bool) -> Self {
        showShorts ? self : self.filter { !$0.isShort }
    }
}

struct YouTubeVideoGrid: View {
    static let columns = [GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 16)]

    let videos: [YouTubeVideo]
    var next: String?
    var filterShorts = false
    var isLoadingMore = false
    var loadMore: (@MainActor () async -> Void)?

    var body: some View {
        let visible = self.videos.forDiscovery(showShorts: !self.filterShorts)
        LazyVGrid(columns: Self.columns, spacing: 20) {
            ForEach(visible) { video in
                NavigationLink(value: YouTubeRoute.watch(video)) {
                    VideoCard(video: video)
                }
                .buttonStyle(.interactiveCard)
            }
            if let next, let loadMore {
                if self.filterShorts {
                    LoadMoreFooter(isLoading: self.isLoadingMore, title: "Load More", loadingTitle: "Loading more...", autoLoad: true, autoLoadTrigger: visible.count, action: loadMore)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .task(id: next) { await loadMore() }
                }
            }
        }
    }
}
