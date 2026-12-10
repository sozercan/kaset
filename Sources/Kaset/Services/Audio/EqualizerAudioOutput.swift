import Foundation

protocol EqualizerAudioOutput: AnyObject {
    var isRunning: Bool { get }
    var hasObservedAudio: Bool { get }
    func start() throws(EqualizerAudioEngine.StartFailure)
    func stop()
    func apply(settings: EQSettings)
}
