import SwiftUI

struct MediaCard: View {
    let title: String
    var subtitle: String?
    let thumbnailURL: URL?
    let placeholder: String
    var size = CGSize(width: 140, height: 140)
    var isCircular = false
    var isLive = false

    private var alignment: Alignment {
        self.isCircular ? .center : .leading
    }

    private var textAlignment: TextAlignment {
        self.isCircular ? .center : .leading
    }

    var body: some View {
        VStack(alignment: self.alignment.horizontal, spacing: 8) {
            self.artwork
            Text(self.title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(self.textAlignment)
                .frame(width: self.size.width, alignment: self.alignment)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.artworkSecondary)
                    .lineLimit(self.isCircular ? 2 : 1)
                    .multilineTextAlignment(self.textAlignment)
                    .frame(width: self.size.width, alignment: self.alignment)
            }
        }
    }

    private var artwork: some View {
        CachedAsyncImage(url: self.thumbnailURL?.highQualityThumbnailURL, targetSize: self.size) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: self.placeholder)
                        .font(.largeTitle)
                        .foregroundStyle(.artworkSecondary)
                }
        }
        .frame(width: self.size.width, height: self.size.height)
        .clipShape(self.isCircular ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 8)))
        .overlay(alignment: .topLeading) {
            if self.isLive {
                LiveBadge().padding(8)
            }
        }
    }
}
