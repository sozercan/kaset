import SwiftUI

struct YouTubeChapterCard: View {
    @Environment(\.mainWindowScale) private var scale
    let chapter: YouTubeChapter
    let isActive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            self.thumbnail
                .frame(width: self.scale.scaled(160), height: self.scale.scaled(90))
                .clipShape(.rect(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text(self.chapter.title)
                    .windowFont(size: 13, weight: .semibold)
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)

                Text(self.chapter.timeText ?? Self.formatTime(self.chapter.startTime))
                    .windowFont(.caption)
                    .foregroundStyle(self.isActive ? .artworkAccent : .artwork(.secondary, else: .secondary))
            }
        }
        .padding(8)
        .frame(width: self.scale.scaled(176), alignment: .leading)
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
            targetSize: CGSize(width: self.scale.scaled(192), height: self.scale.scaled(108))
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "text.append")
                        .windowFont(size: 16, weight: .semibold)
                        .foregroundStyle(.artworkSecondary)
                }
        }
    }

    private static func formatTime(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(0, Int(seconds.rounded(.down)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
