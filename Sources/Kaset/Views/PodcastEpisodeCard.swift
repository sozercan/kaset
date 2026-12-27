import SwiftUI

struct PodcastEpisodeCard: View {
    let episode: PodcastEpisode
    let action: () -> Void
    @Environment(\.mainWindowScale) private var scale

    var body: some View {
        let size = self.scale.scaled(CGSize(width: 200, height: 112))
        Button(action: self.action) {
            VStack(alignment: .leading, spacing: 8) {
                self.artwork(size: size)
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
            .frame(width: size.width)
        }
        .buttonStyle(.plain)
    }

    private func artwork(size: CGSize) -> some View {
        CachedAsyncImage(url: self.episode.thumbnailURL, targetSize: size) { image in
            image.resizable().scaledToFill()
        }
        .frame(width: size.width, height: size.height)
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
