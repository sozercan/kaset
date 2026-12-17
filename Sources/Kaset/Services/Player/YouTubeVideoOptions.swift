import Foundation
import Observation

@MainActor
@Observable
final class YouTubeVideoOptions {
    static let playbackRateOptions: [Double] = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

    private(set) var media = YouTubeMediaOptions()
    private(set) var userPinnedQuality: String?
    private(set) var storyboard: StoryboardSheet?
    private(set) var rating = YouTubeRating.none
    private(set) var isInWatchLater = false
    private(set) var chapters: [YouTubeChapter] = []

    @ObservationIgnored var client: (any YouTubeClientProtocol)?
    @ObservationIgnored private var videoId: String?
    @ObservationIgnored private var mediaVideoId: String?
    @ObservationIgnored private var storyboardVideoId: String?
    @ObservationIgnored private var mediaTask: Task<Void, Never>?
    @ObservationIgnored private var storyboardTask: Task<Void, Never>?
    @ObservationIgnored private let controller: any YouTubeWatchPlaybackControlling
    @ObservationIgnored private let logger = DiagnosticsLogger.player

    init(controller: any YouTubeWatchPlaybackControlling) {
        self.controller = controller
    }

    static func playbackRateDisplayName(_ rate: Double, locale: Locale = .autoupdatingCurrent) -> String {
        "\(rate.formatted(.number.precision(.fractionLength(0 ... 2)).locale(locale)))×"
    }

    func reset(videoId: String?) {
        self.invalidateMedia()
        self.storyboardTask?.cancel()
        self.videoId = videoId
        self.media = YouTubeMediaOptions()
        self.userPinnedQuality = nil
        self.storyboard = nil
        self.storyboardVideoId = nil
        self.rating = .none
        self.isInWatchLater = false
        self.chapters = []
    }

    func setChapters(_ chapters: [YouTubeChapter]) {
        guard let videoId = self.videoId else { return }
        self.chapters = chapters.filter { $0.videoId == nil || $0.videoId == videoId }
    }

    func invalidateMedia() {
        self.mediaTask?.cancel()
        self.mediaVideoId = nil
        self.media.audioTracks = []
        self.media.activeAudioTrackID = nil
    }

    func refreshMediaIfNeeded() {
        guard let videoId = self.videoId, self.mediaVideoId != videoId else { return }
        self.mediaVideoId = videoId
        self.mediaTask = Task { [controller] in
            for attempt in 1 ... 3 {
                let selection = self.media.activeAudioTrackID
                var options = await controller.mediaOptions()
                guard !Task.isCancelled else { return }
                if self.media.activeAudioTrackID != selection {
                    options.activeAudioTrackID = self.media.activeAudioTrackID
                }
                if !options.qualityLevels.isEmpty, !options.qualityLevels.contains("auto") {
                    options.qualityLevels.append("auto")
                }
                self.media = options
                guard !options.isComplete, attempt < 3 else { return }
                try? await Task.sleep(for: .milliseconds(1500))
            }
        }
    }

    func refreshStoryboardIfNeeded() {
        guard let videoId = self.videoId, self.storyboardVideoId != videoId else { return }
        self.storyboardVideoId = videoId
        self.storyboard = nil
        self.storyboardTask = Task { [controller] in
            for attempt in 1 ... 3 {
                let spec = await controller.storyboardSpec(expectedVideoId: videoId)
                guard !Task.isCancelled else { return }
                if let spec {
                    self.storyboard = StoryboardSheet(spec: spec)
                    return
                }
                guard attempt < 3 else { return }
                try? await Task.sleep(for: .milliseconds(1500))
            }
        }
    }

    func selectCaptionTrack(languageCode: String?) {
        self.media.activeCaptionLanguageCode = languageCode
        self.controller.setCaptionTrack(languageCode: languageCode)
        HapticService.toggle()
    }

    func selectQuality(_ level: String) {
        self.media.currentQuality = level
        self.userPinnedQuality = level == "auto" ? nil : level
        self.controller.setQualityLevel(level)
        HapticService.toggle()
    }

    func selectAudioTrack(id: String) {
        guard self.media.audioTracks.contains(where: { $0.id == id }) else { return }
        self.media.activeAudioTrackID = id
        self.controller.setAudioTrack(id: id)
        HapticService.toggle()
    }

    func toggleLike() async {
        await self.setRating(self.rating == .like ? .none : .like)
    }

    func toggleDislike() async {
        await self.setRating(self.rating == .dislike ? .none : .dislike)
    }

    func toggleWatchLater() async {
        guard let videoId, let client else { return }
        let saved = !self.isInWatchLater
        self.isInWatchLater = saved
        do {
            try await client.setWatchLater(saved, videoId: videoId)
            HapticService.toggle()
        } catch {
            self.logger.error("Failed to edit Watch Later: \(error.localizedDescription)")
            self.isInWatchLater = !saved
        }
    }

    private func setRating(_ rating: YouTubeRating) async {
        guard let videoId, let client else { return }
        let previous = self.rating
        self.rating = rating
        do {
            try await client.rateVideo(videoId: videoId, rating: rating)
            HapticService.toggle()
        } catch {
            self.logger.error("Failed to rate video: \(error.localizedDescription)")
            self.rating = previous
        }
    }
}
