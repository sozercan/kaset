import AppKit

@MainActor
protocol YouTubeWatchPlaybackControlling: AnyObject {
    func prepare(webKitManager: WebKitManager, playerService: YouTubePlayerService, usesCookieFreeDataStore: Bool)
    func load(videoId: String, resumeAt seconds: Double?)
    func cancelPendingLoad() -> Bool
    func play()
    func pause()
    func seek(to time: Double)
    func seekWithRecovery(to seconds: Double, videoId: String)
    func cancelPendingRecoverySeek()
    func setVolume(_ volume: Double)
    func setPlaybackRate(_ rate: Double)
    func showAirPlayPicker(at screenPoint: CGPoint?)
    func mediaOptions() async -> YouTubeMediaOptions
    func setCaptionTrack(_ track: YouTubeCaptionTrack?)
    func setQualityLevel(_ level: String)
    func setAudioTrack(id: String)
    func storyboardSpec(expectedVideoId: String?) async -> String?
    func tearDown()
}
