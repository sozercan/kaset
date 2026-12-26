import SwiftUI

struct YouTubePlayerBarArtwork: View {
    let video: YouTubeVideo?

    @Environment(\.mainWindowScale) private var scale

    var body: some View {
        let width = self.scale.scaled(57)
        let height = self.scale.scaled(32)
        let radius = self.scale.scaled(6)
        PlayerBarArtworkView(
            width: width,
            height: height,
            cornerRadius: radius,
            showsHoverOverlay: false
        ) {
            CachedAsyncImage(
                url: self.video?.thumbnailURL,
                targetSize: CGSize(width: self.scale.scaled(64), height: self.scale.scaled(36))
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "play.rectangle")
                            .windowFont(size: 16)
                            .foregroundStyle(.artworkSecondary)
                    }
            }
            .frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
        }
        .accessibilityHidden(self.video == nil)
    }
}
