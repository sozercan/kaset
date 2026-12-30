import SwiftUI

struct MediaCard: View {
    let title: String
    var subtitle: String?
    let thumbnailURL: URL?
    let placeholder: String
    var size = CGSize(width: 140, height: 140)
    var isCircular = false
    var isLive = false

    @Environment(\.mainWindowScale) private var scale

    private var displaySize: CGSize {
        CGSize(width: self.scale.scaled(self.size.width).rounded(), height: self.scale.scaled(self.size.height).rounded())
    }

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
                .windowFont(size: 12, weight: .medium)
                .lineLimit(2)
                .multilineTextAlignment(self.textAlignment)
                .frame(width: self.displaySize.width, alignment: self.alignment)
            if let subtitle {
                Text(subtitle)
                    .windowFont(size: 11)
                    .foregroundStyle(.artworkSecondary)
                    .lineLimit(self.isCircular ? 2 : 1)
                    .multilineTextAlignment(self.textAlignment)
                    .frame(width: self.displaySize.width, alignment: self.alignment)
            }
        }
    }

    private var artwork: some View {
        CachedAsyncImage(url: self.thumbnailURL?.highQualityThumbnailURL, targetSize: self.displaySize) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: self.placeholder)
                        .windowFont(.largeTitle)
                        .foregroundStyle(.artworkSecondary)
                }
        }
        .frame(width: self.displaySize.width, height: self.displaySize.height)
        .clipShape(self.isCircular ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 8)))
        .overlay(alignment: .topLeading) {
            if self.isLive {
                LiveBadge().padding(8)
            }
        }
    }
}
