import Foundation
import Observation

@MainActor
@Observable
final class YouTubeVideoOptions {
    static let playbackRateOptions: [Double] = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

    private(set) var media = YouTubeMediaOptions()
    private(set) var userPinnedQuality: String?
    private(set) var rating: YouTubeRating?
    private(set) var watchLater: YouTubeWatchLaterStatus?
    private(set) var chapters: [YouTubeChapter] = []

    @ObservationIgnored var client: (any YouTubeClientProtocol)?
    @ObservationIgnored var accountScope: () -> String = { Principal.nobody.scopeID }
    @ObservationIgnored private var knownScope: String?
    @ObservationIgnored private var videoId: String?
    @ObservationIgnored private var mediaVideoId: String?
    @ObservationIgnored private var mediaTask: Task<Void, Never>?
    @ObservationIgnored private var storyboardTask: Task<StoryboardSheet?, Never>?
    @ObservationIgnored private let controller: any YouTubeWatchPlaybackControlling
    @ObservationIgnored private let logger = DiagnosticsLogger.player

    init(controller: any YouTubeWatchPlaybackControlling) {
        self.controller = controller
    }

    static func playbackRateDisplayName(_ rate: Double, locale: Locale = .autoupdatingCurrent) -> String {
        "\(rate.formatted(.number.precision(.fractionLength(0 ... 2)).locale(locale)))×"
    }

    func reset(videoId: String?) {
        if videoId != self.videoId {
            self.forgetAccountState()
            self.chapters = []
        }
        self.invalidateMedia()
        self.storyboardTask?.cancel()
        self.videoId = videoId
        self.media = YouTubeMediaOptions()
        self.userPinnedQuality = nil
        self.storyboardTask = nil
    }

    func forgetAccountState() {
        self.rating = nil
        self.watchLater = nil
    }

    func followAccount() {
        let scope = self.accountScope()
        guard scope != self.knownScope else { return }
        self.knownScope = scope
        self.forgetAccountState()
    }

    func learnRating(_ rating: YouTubeRating?) {
        self.followAccount()
        self.rating = self.rating ?? rating
    }

    func setChapters(_ chapters: [YouTubeChapter]) {
        self.chapters = chapters.filter { $0.videoId == self.videoId }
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

    func storyboard(for videoId: String) async -> StoryboardSheet? {
        guard videoId == self.videoId else { return nil }
        if let storyboardTask {
            return await storyboardTask.value
        }
        let task = Task<StoryboardSheet?, Never> { [controller] in
            for attempt in 1 ... 3 {
                guard !Task.isCancelled else { return nil }
                if let spec = await controller.storyboardSpec(expectedVideoId: videoId) {
                    return Task.isCancelled ? nil : StoryboardSheet(spec: spec)
                }
                if attempt < 3 {
                    try? await Task.sleep(for: .milliseconds(1500))
                }
            }
            return nil
        }
        self.storyboardTask = task
        return await task.value
    }

    func selectCaptionTrack(_ track: YouTubeCaptionTrack?) {
        self.media.activeCaptionTrack = track
        self.controller.setCaptionTrack(track)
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

    func toggleRating(_ rating: YouTubeRating) async {
        guard let videoId, let client else { return }
        self.followAccount()
        let scope = self.knownScope
        let previous = self.rating
        let requested = previous == rating ? .neutral : rating
        self.rating = requested
        do {
            try await client.rateVideo(videoId: videoId, rating: requested)
            HapticService.toggle()
        } catch {
            self.logger.error("Failed to rate video: \(error.localizedDescription)")
            guard self.isShowing(videoId, for: scope), self.rating == requested else { return }
            self.rating = previous
        }
    }

    func toggleWatchLater() async {
        guard let videoId, let client else { return }
        self.followAccount()
        let scope = self.knownScope
        let previous = self.watchLater
        let requested: YouTubeWatchLaterStatus = previous == .saved ? .notSaved : .saved
        self.watchLater = requested
        do {
            try await client.setWatchLater(requested == .saved, videoId: videoId)
            HapticService.toggle()
        } catch {
            self.logger.error("Failed to edit Watch Later: \(error.localizedDescription)")
            guard self.isShowing(videoId, for: scope), self.watchLater == requested else { return }
            self.watchLater = previous
        }
    }

    private func isShowing(_ videoId: String, for scope: String?) -> Bool {
        self.videoId == videoId && self.accountScope() == scope
    }
}
