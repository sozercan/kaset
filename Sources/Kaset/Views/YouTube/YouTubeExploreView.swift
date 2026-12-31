import SwiftUI

struct YouTubeExploreView: View {
    @Bindable var store: YouTubeViewModelStore

    var body: some View {
        VStack(spacing: 0) {
            Picker(String(localized: "Category"), selection: self.$store.exploreDestination) {
                ForEach(YouTubeDestination.allCases) { destination in
                    Text(destination.displayName).tag(destination)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.exploreCategory)

            YouTubeLoaderView(
                loader: self.store.explore,
                empty: YouTubeEmptyState(title: String(localized: "Nothing here right now"), systemImage: "globe"),
                isEmpty: \.isEmpty
            ) { videos in
                ScrollView {
                    YouTubeVideoGrid(videos: videos)
                        .padding(.vertical, 20)
                        .detailScrollContentInset()
                }
                .topFade(style: .themeOnly)
            }
        }
        .navigationTitle(Text("Explore", comment: "YouTube explore title"))
    }
}

extension AccessibilityID.YouTubeContent {
    static let exploreCategory = "youtubeContent.exploreCategory"
}
