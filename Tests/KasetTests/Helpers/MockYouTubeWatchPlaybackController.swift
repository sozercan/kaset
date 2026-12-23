import AppKit
@testable import Kaset

@MainActor
final class MockYouTubeWatchPlaybackController: YouTubeWatchPlaybackControlling {
    private(set) var log: [String] = []
    private(set) var cookieFreeStores: [Bool] = []
    private(set) var loads: [(videoId: String, resumeAt: Double?)] = []
    private(set) var volumes: [Double] = []
    private(set) var playbackRates: [Double] = []
    private(set) var selections: [String] = []
    var cancelsLoad = false
    var replies: [YouTubeMediaOptions] = []
    var options = YouTubeMediaOptions()
    var storyboard: String?
    private(set) var storyboardRequests: [String?] = []

    func count(_ command: String) -> Int {
        self.log.count { $0 == command }
    }

    func clearLog() {
        self.log.removeAll()
    }

    func prepare(webKitManager _: WebKitManager, playerService _: YouTubePlayerService, usesCookieFreeDataStore: Bool) {
        self.cookieFreeStores.append(usesCookieFreeDataStore)
        self.log.append("prepare")
    }

    func load(videoId: String, resumeAt seconds: Double?) {
        self.log.append("load")
        self.loads.append((videoId, seconds))
    }

    func cancelPendingLoad() -> Bool {
        self.log.append("cancelLoad")
        return self.cancelsLoad
    }

    func play() {
        self.log.append("play")
    }

    func pause() {
        self.log.append("pause")
    }

    func seek(to time: Double) {
        self.log.append("seek(\(time))")
    }

    func seekWithRecovery(to seconds: Double, videoId: String) {
        self.log.append("recoverySeek(\(seconds),\(videoId))")
    }

    func cancelPendingRecoverySeek() {
        self.log.append("cancelSeek")
    }

    func setVolume(_ volume: Double) {
        self.volumes.append(volume)
    }

    func setPlaybackRate(_ rate: Double) {
        self.playbackRates.append(rate)
    }

    func showAirPlayPicker(at _: CGPoint?) {
        self.log.append("airplay")
    }

    func mediaOptions() async -> YouTubeMediaOptions {
        self.log.append("mediaOptions")
        return self.replies.isEmpty ? self.options : self.replies.removeFirst()
    }

    func setCaptionTrack(_ track: YouTubeCaptionTrack?) {
        self.selections.append("caption:\(track?.id ?? "off")")
    }

    func setQualityLevel(_ level: String) {
        self.selections.append("quality:\(level)")
    }

    func setAudioTrack(id: String) {
        self.selections.append("audio:\(id)")
    }

    func storyboardSpec(expectedVideoId: String?) async -> String? {
        self.storyboardRequests.append(expectedVideoId)
        return self.storyboard
    }

    func tearDown() {
        self.log.append("tearDown")
    }
}
