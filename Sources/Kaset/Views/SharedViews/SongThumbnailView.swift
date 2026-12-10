import SwiftUI

struct SongThumbnailView: View {
    let song: Song
    var size: CGFloat = 48
    var cornerRadius: CGFloat = 6

    @State private var failedURL: URL?

    var body: some View {
        CachedAsyncImage(
            url: self.activeURL,
            targetSize: CGSize(width: max(self.size, 1), height: max(self.size, 1)),
            onFailure: self.failureHandler
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "music.note")
                        .foregroundStyle(.secondary)
                }
        }
        .frame(width: self.size, height: self.size)
        .clipShape(.rect(cornerRadius: self.cornerRadius))
    }

    private var primaryURL: URL? {
        self.song.thumbnailURL?.highQualityThumbnailURL
    }

    private var activeURL: URL? {
        Self.url(primary: self.primaryURL, fallback: self.song.fallbackThumbnailURL, failed: self.failedURL)
    }

    private var failureHandler: (@MainActor () -> Void)? {
        guard let primary = self.primaryURL, self.activeURL == primary,
              let fallback = self.song.fallbackThumbnailURL, fallback != primary
        else { return nil }
        return { self.failedURL = primary }
    }

    static func url(primary: URL?, fallback: URL?, failed: URL?) -> URL? {
        guard let primary, primary != failed || fallback == nil else { return fallback }
        return primary
    }
}
