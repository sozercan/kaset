import Foundation

@MainActor
protocol MusicWebPlaying: AnyObject {
    func load(_ load: MusicWebLoad)
    func play()
    func pause()
    func seek(to time: TimeInterval)
    func setVolume(_ volume: Double)
    func injectNext(videoId: String, after sourceVideoId: String)
    func tearDown()
    func rebuildForAuthDataStoreChange(usesCookieFreeDataStore: Bool)
    func showAirPlayPicker(at screenPoint: CGPoint?)
}
