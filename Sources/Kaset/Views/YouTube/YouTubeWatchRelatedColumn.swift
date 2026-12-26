import SwiftUI

struct YouTubeWatchRelatedColumn: View {
    @Environment(\.mainWindowScale) private var scale
    let loadingState: LoadingState
    let related: [YouTubeVideo]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Related", comment: "Related videos section header")
                .windowFont(.title3, weight: .bold)

            switch self.loadingState {
            case .idle, .loading:
                ForEach(0 ..< 5, id: \.self) { _ in
                    self.skeletonRow
                }
            case let .error(error):
                Text(error.message)
                    .windowFont(.callout)
                    .foregroundStyle(.artworkSecondary)
            case .loaded, .loadingMore:
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(self.related) { related in
                        NavigationLink(value: YouTubeRoute.watch(related)) {
                            YouTubeRelatedVideoRow(video: related)
                        }
                        .buttonStyle(.interactiveRow)
                    }
                }
            }
        }
    }

    private var skeletonRow: some View {
        HStack(spacing: 12) {
            SkeletonView.rectangle(cornerRadius: 8)
                .frame(width: self.scale.scaled(140), height: self.scale.scaled(79))
            VStack(alignment: .leading, spacing: 6) {
                SkeletonView.rectangle(cornerRadius: 4)
                    .frame(width: self.scale.scaled(160), height: self.scale.scaled(12))
                SkeletonView.rectangle(cornerRadius: 4)
                    .frame(width: self.scale.scaled(100), height: self.scale.scaled(10))
            }
            Spacer(minLength: 0)
        }
    }
}
