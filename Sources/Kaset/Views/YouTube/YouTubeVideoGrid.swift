import SwiftUI

struct YouTubeVideoGrid: View {
    static let columns = [GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 16)]

    let videos: [YouTubeVideo]
    var next: String?
    var loadMore: (() async -> Void)?

    var body: some View {
        LazyVGrid(columns: Self.columns, spacing: 20) {
            ForEach(self.videos) { video in
                NavigationLink(value: YouTubeRoute.watch(.init(video))) {
                    VideoCard(video: video)
                }
                .buttonStyle(.interactiveCard)
            }
            if let next, let loadMore {
                ProgressView()
                    .controlSize(.small)
                    .task(id: next) { await loadMore() }
            }
        }
    }
}
