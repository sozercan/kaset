import SwiftUI

struct PodcastEpisodeCard: View {
    let episode: PodcastEpisode
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            VStack(alignment: .leading, spacing: 8) {
                self.artwork
                Text(self.episode.title)
                    .windowFont(.subheadline)
                    .fontWeight(.medium)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text([self.episode.showTitle, self.episode.publishedDate].compactMap(\.self).joined(separator: " • "))
                    .windowFont(.caption)
                    .foregroundStyle(.artworkSecondary)
                    .lineLimit(1)
                if self.episode.playbackProgress > 0 {
                    ProgressView(value: self.episode.playbackProgress)
                        .tint(self.episode.isPlayed ? AnyShapeStyle(.secondary) : AnyShapeStyle(.artworkSystemAccent))
                }
            }
            .frame(width: 200)
        }
        .buttonStyle(.plain)
    }

    private var artwork: some View {
        CachedAsyncImage(url: self.episode.thumbnailURL, targetSize: CGSize(width: 200, height: 112)) { image in
            image.resizable().scaledToFill()
        }
        .frame(width: 200, height: 112)
        .clipShape(.rect(cornerRadius: 8))
        .overlay(alignment: .bottomTrailing) {
            if let duration = self.episode.formattedDuration {
                Text(duration)
                    .windowFont(.caption2)
                    .fontWeight(.medium)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .compatGlass(in: .rect(cornerRadius: 4))
                    .padding(6)
            }
        }
    }
}
