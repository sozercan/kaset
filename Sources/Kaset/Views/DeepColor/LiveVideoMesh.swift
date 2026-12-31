import SwiftUI

struct LiveVideoMesh: View {
    let theme: DeepColorTheme
    @Environment(YouTubePlayerService.self) private var player
    @State private var prepared: (videoId: String, sheet: StoryboardSheet?)?
    @State private var loaded: (videoId: String, palette: ArtworkPalette?)?

    var body: some View {
        let videoId = self.player.liveColorVideoId
        let sample = self.prepared.flatMap { source -> VideoColorSample? in
            guard source.videoId == videoId else { return nil }
            return VideoColorSample(videoId: source.videoId, sheet: source.sheet, progress: self.player.progress, duration: self.player.duration)
        }
        DeepColorMesh(theme: self.theme, isFlowing: false, frame: self.loaded?.videoId == videoId ? self.loaded?.palette : nil)
            .equatable()
            .task(id: videoId) {
                self.prepared = nil
                guard let videoId, videoId == self.player.liveColorVideoId else { return }
                let sheet = await self.player.options.storyboard(for: videoId)
                guard !Task.isCancelled, videoId == self.player.liveColorVideoId else { return }
                await VideoColorSample.prefetch(videoId: videoId, sheet: sheet)
                guard !Task.isCancelled, videoId == self.player.liveColorVideoId else { return }
                self.prepared = (videoId, sheet)
            }
            .task(id: sample) {
                guard let sample else {
                    self.loaded = nil
                    return
                }
                let palette = await sample.palette()
                guard !Task.isCancelled, sample.videoId == self.player.liveColorVideoId else { return }
                self.loaded = (sample.videoId, palette)
            }
    }
}

extension YouTubePlayerService {
    var liveColorVideoId: String? {
        guard self.surfaceLocation == .inline, let video = self.currentVideo, video.videoId == self.activeInlineVideoId,
              self.playback.phase == .live, !self.isShowingAd, !self.playback.isLive,
              !video.isLive, !video.isShort else { return nil }
        return video.videoId
    }
}

struct VideoColorSample: Equatable {
    let videoId: String
    let frame: StoryboardSheet.Frame?
    private let stillIndex: Int

    var still: URL? {
        Self.stillURL(videoId: self.videoId, index: self.stillIndex)
    }

    private static func stillURL(videoId: String, index: Int) -> URL? {
        URL(string: "https://i.ytimg.com/vi/\(videoId)/\(index).jpg")
    }

    static func prefetch(videoId: String, sheet: StoryboardSheet?, imageCache: ImageCache = .shared) async {
        if let sheet {
            await imageCache.prefetch(urls: sheet.sheetURLs)
            if sheet.frame(at: 1) != nil, sheet.sheetURLs.allSatisfy({ imageCache.cachedImage(for: $0) != nil }) {
                return
            }
        }
        guard !Task.isCancelled else { return }
        let stills = (1 ... 3).compactMap { Self.stillURL(videoId: videoId, index: $0) }
        await imageCache.prefetch(urls: stills)
    }

    init?(videoId: String, sheet: StoryboardSheet?, progress: Double, duration: Double) {
        guard duration.isFinite, duration > 0, progress.isFinite else { return nil }
        let fraction = min(max(progress / duration, 0), 1)
        self.videoId = videoId
        self.frame = sheet?.frame(at: fraction)
        self.stillIndex = min(Int(fraction * 3), 2) + 1
    }

    @concurrent func palette(imageCache: ImageCache = .shared) async -> ArtworkPalette? {
        if let frame, let image = imageCache.cachedImage(for: frame.url),
           !Task.isCancelled, let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let rect = frame.rect(width: source.width, height: source.height),
           let cell = source.cropping(to: rect), let palette = ArtworkPalette.extract(from: cell)
        {
            return palette
        }
        guard !Task.isCancelled, let still, let image = imageCache.cachedImage(for: still) else { return nil }
        return await ArtworkPalette.extract(from: image)
    }
}
