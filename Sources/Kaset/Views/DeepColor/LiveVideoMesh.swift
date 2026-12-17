import SwiftUI

struct LiveVideoMesh: View {
    let theme: DeepColorTheme
    @Environment(YouTubePlayerService.self) private var player
    @State private var loaded: (videoId: String, palette: ArtworkPalette?)?

    var body: some View {
        let videoId = self.liveVideoId
        let sample = videoId.flatMap {
            VideoColorSample(videoId: $0, sheet: self.player.options.storyboard, progress: self.player.progress, duration: self.player.duration)
        }
        DeepColorMesh(theme: self.theme, isFlowing: false, frame: self.loaded?.videoId == videoId ? self.loaded?.palette : nil)
            .equatable()
            .task(id: videoId) {
                guard let videoId, videoId == self.liveVideoId else { return }
                self.player.options.refreshStoryboardIfNeeded()
            }
            .task(id: sample) {
                guard let sample else {
                    self.loaded = nil
                    return
                }
                let palette = await sample.palette()
                guard !Task.isCancelled, sample.videoId == self.liveVideoId else { return }
                self.loaded = (sample.videoId, palette)
            }
    }

    private var liveVideoId: String? {
        guard let video = self.player.currentVideo, video.videoId == self.player.activeInlineVideoId,
              self.player.playback.phase == .live, !self.player.isShowingAd, !self.player.playback.isLive,
              !video.isLive, !video.isShort else { return nil }
        return video.videoId
    }
}

struct VideoColorSample: Equatable {
    let videoId: String
    let frame: StoryboardSheet.Frame?
    private let stillIndex: Int

    var still: URL? {
        URL(string: "https://i.ytimg.com/vi/\(self.videoId)/\(self.stillIndex).jpg")
    }

    init?(videoId: String, sheet: StoryboardSheet?, progress: Double, duration: Double) {
        guard duration.isFinite, duration > 0, progress.isFinite else { return nil }
        let fraction = min(max(progress / duration, 0), 1)
        self.videoId = videoId
        self.frame = sheet?.frame(at: fraction)
        self.stillIndex = min(Int(fraction * 3), 2) + 1
    }

    @concurrent func palette(imageCache: ImageCache = .shared) async -> ArtworkPalette? {
        if let frame, let image = await imageCache.image(for: frame.url),
           !Task.isCancelled, let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let rect = frame.rect(width: source.width, height: source.height),
           let cell = source.cropping(to: rect), let palette = ArtworkPalette.extract(from: cell)
        {
            return palette
        }
        guard !Task.isCancelled, let still else { return nil }
        return await ArtworkPalette.load(still, imageCache: imageCache)
    }
}
