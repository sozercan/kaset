import SwiftUI

struct YouTubeHistoryView: View {
    let loader: YouTubeLoader<[YouTubeVideo]>

    var body: some View {
        YouTubeLoaderView(
            loader: self.loader,
            empty: YouTubeEmptyState(
                title: String(localized: "No history"),
                systemImage: "clock.arrow.circlepath",
                description: Text("Videos you watch appear here.", comment: "Empty YouTube history description")
            ),
            isEmpty: \.isEmpty
        ) { videos in
            ScrollView {
                YouTubeVideoGrid(videos: videos, next: self.loader.next) { await self.loader.loadMore() }
                    .padding(.vertical, 20)
                    .detailScrollContentInset()
            }
            .topFade(style: .themeOnly)
        }
        .navigationTitle(Text("History", comment: "YouTube history title"))
    }
}
