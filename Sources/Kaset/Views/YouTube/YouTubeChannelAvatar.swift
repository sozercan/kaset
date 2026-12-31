import SwiftUI

struct YouTubeChannelAvatar: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        CachedAsyncImage(url: self.url, targetSize: CGSize(width: self.size, height: self.size)) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Circle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "person.fill")
                        .font(.system(size: self.size * 0.35))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
        }
        .frame(width: self.size, height: self.size)
        .clipShape(.circle)
    }
}
