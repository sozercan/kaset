import Foundation

@MainActor
protocol MusicOutput: AnyObject {
    func play()
    func pause()
    func seek(to time: TimeInterval)
    func setVolume(_ volume: Double)
}

@MainActor
protocol MusicWebPlaying: MusicOutput {
    func load(_ load: MusicWebLoad)
    func injectNext(videoId: String, after sourceVideoId: String)
    func tearDown()
    func rebuildForAuthDataStoreChange(usesCookieFreeDataStore: Bool)
    func showAirPlayPicker(at screenPoint: CGPoint?)
}
