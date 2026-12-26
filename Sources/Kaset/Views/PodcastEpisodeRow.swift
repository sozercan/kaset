import SwiftUI

struct PodcastEpisodeRow: View {
    let episode: PodcastEpisode
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            HStack(alignment: .top, spacing: 12) {
                CachedAsyncImage(url: self.episode.thumbnailURL, targetSize: CGSize(width: 80, height: 80)) { image in
                    image.resizable().scaledToFill()
                }
                .frame(width: 80, height: 80)
                .clipShape(.rect(cornerRadius: 6))
                self.details
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(self.episode.title)
                    .windowFont(.headline)
                    .lineLimit(2)
                Spacer()
                if let duration = self.episode.formattedDuration {
                    Text(duration).windowFont(.subheadline).foregroundStyle(.artworkSecondary)
                }
            }
            if let description = self.episode.description {
                Text(description)
                    .windowFont(.subheadline)
                    .foregroundStyle(.artworkSecondary)
                    .lineLimit(2)
            }
            HStack {
                if let date = self.episode.publishedDate {
                    Text(date).foregroundStyle(.artworkSecondary)
                }
                Spacer()
                if self.episode.isPlayed {
                    Label(String(localized: "Played"), systemImage: "checkmark.circle.fill").foregroundStyle(.artworkSecondary)
                }
            }
            .windowFont(.caption)
            if self.episode.playbackProgress > 0, !self.episode.isPlayed {
                ProgressView(value: self.episode.playbackProgress).tint(ArtworkStyle.artworkSystemAccent)
            }
        }
    }
}
