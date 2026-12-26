import SwiftUI

struct YouTubePlayerBarArtwork: View {
    let video: YouTubePlayingVideo?

    var body: some View {
        PlayerBarArtworkView(
            width: 57,
            height: 32,
            cornerRadius: 6,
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
                            .foregroundStyle(.artworkSecondary)
                    }
            }
            .frame(width: 57, height: 32)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
        }
        .accessibilityHidden(self.video == nil)
    }
}
