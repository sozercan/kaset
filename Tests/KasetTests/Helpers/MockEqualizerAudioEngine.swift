import Foundation
@testable import Kaset

final class MockEqualizerAudioEngine: EqualizerAudioEngineProtocol {
    var startResult: Result<Void, EqualizerAudioEngine.StartFailure>
    var hasObservedAudio = true
    private(set) var isRunning = false
    private(set) var startCallCount = 0
    private(set) var stopCallCount = 0
    private(set) var lastAppliedSettings: EQSettings?

    init(startResult: Result<Void, EqualizerAudioEngine.StartFailure> = .success(())) {
        self.startResult = startResult
    }

    func start() -> Result<Void, EqualizerAudioEngine.StartFailure> {
        self.startCallCount += 1
        self.isRunning = (try? self.startResult.get()) != nil
        return self.startResult
    }

    func stop() {
        self.stopCallCount += 1
        self.isRunning = false
    }

    func apply(settings: EQSettings) {
        self.lastAppliedSettings = settings
    }
}

@MainActor
final class EqualizerHarness {
    var playing = false
    var progress: TimeInterval = 0
    var permission = true
    var grantOnRequest = true
    private(set) var permissionRequests = 0
    let engine: MockEqualizerAudioEngine
    let defaults: UserDefaults
    private(set) lazy var service = self.makeService()

    init(_ startResult: Result<Void, EqualizerAudioEngine.StartFailure> = .success(()), playing: Bool = false) {
        let suite = "EqualizerHarness.\(UUID().uuidString)"
        self.defaults = UserDefaults(suiteName: suite) ?? .standard
        self.engine = MockEqualizerAudioEngine(startResult: startResult)
        self.playing = playing
    }

    func makeService(engine: MockEqualizerAudioEngine? = nil) -> EqualizerService {
        var options = EqualizerService.Options()
        options.isPlaybackActive = { [weak self] in self?.playing ?? false }
        options.playbackProgress = { [weak self] in self?.progress ?? 0 }
        options.isFeatureAvailable = { true }
        options.hasCapturePermission = { [weak self] in self?.permission ?? false }
        options.requestCapturePermission = { [weak self] in self?.requestPermission() ?? false }
        options.scanRetryInterval = .milliseconds(10)
        options.tapVerificationPollInterval = .milliseconds(20)
        options.retryStartDelay = .milliseconds(15)
        return EqualizerService(engine: engine ?? self.engine, defaults: self.defaults, options: options)
    }

    func persist(_ settings: EQSettings) throws {
        try self.defaults.set(JSONEncoder().encode(settings), forKey: "settings.equalizer")
    }

    func waitUntil(timeout: Duration = .seconds(3), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() {
                return true
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    private func requestPermission() -> Bool {
        self.permissionRequests += 1
        self.permission = self.grantOnRequest
        return self.grantOnRequest
    }
}
