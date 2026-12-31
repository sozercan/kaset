import AppKit
import Observation

@MainActor
@Observable
final class NowPlayingArtwork {
    private static let size = CGSize(width: 300, height: 300)

    private var loaded: (videoID: String, image: NSImage)?
    @ObservationIgnored private var requested: [URL] = []
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private let cache: ImageCache

    init(cache: ImageCache = .shared) {
        self.cache = cache
    }

    isolated deinit {
        self.loading?.cancel()
    }

    func image(for track: Song?) -> NSImage? {
        self.loaded?.videoID == track?.videoId ? self.loaded?.image : nil
    }

    func load(for track: Song) {
        let urls = Self.urls(for: track)
        guard urls != self.requested else { return }
        self.requested = urls
        self.loading?.cancel()
        self.loading = Task { [weak self, cache] in
            for url in urls {
                let image = await cache.image(for: url, targetSize: Self.size)
                guard !Task.isCancelled else { return }
                if let image {
                    self?.loaded = (track.videoId, image)
                    return
                }
            }
        }
    }

    static func urls(for track: Song) -> [URL] {
        [track.thumbnailURL.flatMap(self.enlarged), track.thumbnailURL, track.fallbackThumbnailURL].compactMap(\.self)
    }

    private static func enlarged(_ url: URL) -> URL? {
        guard url.host()?.hasSuffix("googleusercontent.com") == true else { return nil }
        return URL(string: url.absoluteString.replacing(/w\d+-h\d+/, with: "w600-h600"))
    }
}
