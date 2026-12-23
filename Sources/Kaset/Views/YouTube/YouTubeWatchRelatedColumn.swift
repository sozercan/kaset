import SwiftUI

struct YouTubeWatchRelatedColumn: View {
    let loadingState: LoadingState
    let related: [YouTubeVideo]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Related", comment: "Related videos section header")
                .font(.title3.bold())

            switch self.loadingState {
            case .idle, .loading:
                ForEach(0 ..< 5, id: \.self) { _ in
                    self.skeletonRow
                }
            case let .error(error):
                Text(error.message)
                    .font(.callout)
                    .foregroundStyle(.artworkSecondary)
            case .loaded, .loadingMore:
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(self.related) { related in
                        NavigationLink(value: YouTubeRoute.watch(.init(related))) {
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
                .frame(width: 140, height: 79)
            VStack(alignment: .leading, spacing: 6) {
                SkeletonView.rectangle(cornerRadius: 4)
                    .frame(width: 160, height: 12)
                SkeletonView.rectangle(cornerRadius: 4)
                    .frame(width: 100, height: 10)
            }
            Spacer(minLength: 0)
        }
    }
}
