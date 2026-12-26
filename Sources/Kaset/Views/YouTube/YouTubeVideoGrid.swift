import SwiftUI

struct YouTubeVideoGrid: View {
    @Environment(\.mainWindowScale) private var scale
    static func columns(for scale: MainWindowScale) -> [GridItem] {
        [GridItem(.adaptive(minimum: scale.scaled(210), maximum: scale.scaled(320)), spacing: scale.scaled(16))]
    }

    let videos: [YouTubeVideo]
    var next: String?
    var loadMore: (() async -> Void)?

    var body: some View {
        LazyVGrid(columns: Self.columns(for: self.scale), spacing: self.scale.scaled(20)) {
            ForEach(self.videos) { video in
                NavigationLink(value: YouTubeRoute.watch(video)) {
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
