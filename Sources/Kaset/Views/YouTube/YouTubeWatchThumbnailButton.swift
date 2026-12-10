import SwiftUI

struct YouTubeWatchThumbnailButton: View {
    let thumbnailURL: URL?
    let play: () -> Void

    var body: some View {
        Button(action: self.play) {
            CachedAsyncImage(
                url: self.thumbnailURL,
                targetSize: CGSize(width: 1280, height: 720)
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                Rectangle().fill(.black)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(radius: 8)
            }
            .clipShape(.rect(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Play video"))
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchSurface)
    }
}
