import SwiftUI

struct YouTubePlayerBarArtwork: View {
    let video: YouTubeVideo?

    var body: some View {
        PlayerBarArtworkView(
            width: 57,
            height: 32,
            cornerRadius: 6,
            glowSources: self.glowSources,
            glowIdentity: self.video?.videoId,
            glowTargetSize: CGSize(width: 64, height: 36),
            showsHoverOverlay: false
        ) {
            CachedAsyncImage(
                url: self.video?.thumbnailURL,
                targetSize: CGSize(width: 64, height: 36)
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "play.rectangle")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
            }
            .frame(width: 57, height: 32)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
        }
        .accessibilityHidden(self.video == nil)
    }

    private var glowSources: [URL] {
        guard let video = self.video else { return [] }
        let fallback = URL(string: "https://i.ytimg.com/vi/\(video.videoId)/mqdefault.jpg")
        var seen = Set<URL>()
        return [fallback, video.thumbnailURL].compactMap { url in
            guard let url, seen.insert(url).inserted else { return nil }
            return url
        }
    }
}
