import SwiftUI

struct YouTubeChapterCard: View {
    let chapter: YouTubeChapter
    let isActive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            self.thumbnail
                .frame(width: 160, height: 90)
                .clipShape(.rect(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text(self.chapter.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)

                Text(self.chapter.timeText ?? self.chapter.startTime.playbackClock)
                    .font(.caption)
                    .foregroundStyle(self.isActive ? .artworkAccent : .artwork(.secondary, else: .secondary))
            }
        }
        .padding(8)
        .frame(width: 176, alignment: .leading)
        .background(self.cardBackground, in: .rect(cornerRadius: 12))
        .contentShape(.rect(cornerRadius: 10))
    }

    private var cardBackground: ArtworkStyle {
        if self.isActive {
            return .artwork(.surface, else: PackageResourceLookup.brandAccent.opacity(0.14))
        }
        return .artwork(.base, else: .secondary.opacity(0.08))
    }

    private var thumbnail: some View {
        CachedAsyncImage(
            url: self.chapter.thumbnailURL,
            targetSize: CGSize(width: 192, height: 108)
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "text.append")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.artworkSecondary)
                }
        }
    }
}
