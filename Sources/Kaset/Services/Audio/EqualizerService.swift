import CoreAudio
import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class EqualizerService {
    static let shared: EqualizerService = {
        let service = EqualizerService()
        service.listenForDefaultOutputChanges()
        return service
    }()

    enum Status: Equatable {
        case off
        case active
        case standby
        case permissionNeeded(message: String)
        case error(message: String)
    }

    @MainActor
    struct Options {
        var isPlaybackActive: @MainActor () -> Bool = { PlayerService.shared?.isPlaying ?? false }
        var playbackProgress: @MainActor () -> TimeInterval = { PlayerService.shared?.progress ?? 0 }
        var isFeatureAvailable: @MainActor () -> Bool = { SettingsManager.shared.appExperience.includesMusic }
        var hasCapturePermission: @MainActor () -> Bool = { CGPreflightScreenCaptureAccess() }
        var requestCapturePermission: @MainActor () -> Bool = { CGRequestScreenCaptureAccess() }
        var scanRetryInterval: Duration = .seconds(2)
        var tapVerificationPollInterval: Duration = .seconds(2)
        var tapVerificationProgressThreshold: TimeInterval = 8
        var retryStartDelay: Duration = .milliseconds(500)
    }

    private enum Failure {
        case permission
        case engine(EqualizerAudioEngine.StartFailure)
    }

    private static let settingsKey = "settings.equalizer"
    private static let maxScanRetries = 5

    var settings: EQSettings {
        didSet {
            guard self.settings != oldValue else { return }
            self.schedulePersist()
            self.syncEngine()
        }
    }

    private var failure: Failure?
    private let engine: any EqualizerAudioEngineProtocol
    private let defaults: UserDefaults
    private let options: Options
    private let logger = DiagnosticsLogger.equalizer
    private var promptsForPermission = false
    private var scanRetriesLeft = 0
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var verificationTask: Task<Void, Never>?
    @ObservationIgnored private var persistTask: Task<Void, Never>?

    init(engine: any EqualizerAudioEngineProtocol = EqualizerAudioEngine(), defaults: UserDefaults = .standard, options: Options = Options()) {
        self.engine = engine
        self.defaults = defaults
        self.options = options
        var settings = defaults.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(EQSettings.self, from: $0) } ?? .flat
        settings.clampGains()
        self.settings = settings
        self.syncEngine()
    }

    var status: Status {
        switch (self.failure, self.settings.isEnabled, self.engine.isRunning) {
        case (.permission, _, _):
            .permissionNeeded(message: String(
                localized: "Open System Settings → Privacy & Security → Screen & System Audio Recording and enable Kaset, then retry playback or toggle the equalizer off and on."
            ))
        case (_, false, _):
            .off
        case (_, true, true):
            .active
        case let (.engine(failure), true, false) where failure.isPermissionLikely:
            .permissionNeeded(message: failure.userFacingMessage)
        case let (.engine(failure), true, false):
            .error(message: failure.userFacingMessage)
        case (nil, true, false):
            .standby
        }
    }

    func apply(preset: EQPreset) {
        self.update {
            $0.preset = preset
            $0.bandGainsDB = preset.bandGainsDB
        }
    }

    func setGain(forBandAt index: Int, to gainDB: Float) {
        guard self.settings.bandGainsDB.indices.contains(index) else { return }
        self.update {
            $0.bandGainsDB[index] = gainDB
            $0.preset = .custom
        }
    }

    func setPreamp(_ gainDB: Float) {
        self.update { $0.preampDB = gainDB }
    }

    func setEnabled(_ enabled: Bool) {
        self.failure = nil
        self.promptsForPermission = enabled
        self.update { $0.isEnabled = enabled }
        if enabled, self.options.isPlaybackActive() {
            self.retryStartIfEnabled()
        }
    }

    func reset() {
        var next = EQSettings.flat
        next.isEnabled = self.settings.isEnabled
        self.settings = next
    }

    func syncForAppExperience() {
        self.syncEngine()
    }

    func retryStartIfEnabled() {
        guard self.isWanted, !self.engine.isRunning else { return }
        self.scanRetriesLeft = Self.maxScanRetries
        self.scheduleStart(after: self.options.retryStartDelay) { service in
            guard !service.engine.isRunning else { return }
            service.attemptStart(playbackKnownActive: true)
        }
    }

    func awaitPendingPersistence() async {
        await self.persistTask?.value
    }

    private var isWanted: Bool {
        self.settings.isEnabled && self.options.isFeatureAvailable()
    }

    private func update(_ change: (inout EQSettings) -> Void) {
        var next = self.settings
        change(&next)
        next.clampGains()
        self.settings = next
    }

    private func schedulePersist() {
        self.persistTask?.cancel()
        self.persistTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled, let data = try? JSONEncoder().encode(self.settings) else { return }
            self.defaults.set(data, forKey: Self.settingsKey)
        }
    }

    private func syncEngine() {
        if self.isWanted {
            self.attemptStart(playbackKnownActive: false)
        } else {
            self.stopEngine()
            if case .engine = self.failure {
                self.failure = nil
            }
        }
    }

    private func stopEngine() {
        self.startTask?.cancel()
        self.verificationTask?.cancel()
        self.engine.stop()
    }

    private func scheduleStart(after delay: Duration, _ start: @escaping @MainActor (EqualizerService) -> Void) {
        self.startTask?.cancel()
        self.startTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, self.isWanted else { return }
            start(self)
        }
    }

    private func attemptStart(playbackKnownActive: Bool) {
        guard self.ensureCapturePermission() else {
            self.failure = .permission
            self.stopEngine()
            return
        }
        switch self.engine.start() {
        case .success:
            self.failure = nil
            self.scanRetriesLeft = Self.maxScanRetries
            self.engine.apply(settings: self.settings)
            self.verifyTap()
        case let .failure(failure) where failure.isWaitingForPlayback:
            self.failure = nil
            if playbackKnownActive {
                self.scheduleScanRetry()
            }
        case let .failure(failure) where failure.isPermissionLikely:
            self.logger.warning("permission failure — \(String(describing: failure))")
            self.failure = .permission
            self.stopEngine()
        case let .failure(failure):
            self.logger.warning("start failed — \(String(describing: failure))")
            self.failure = .engine(failure)
        }
    }

    private func ensureCapturePermission() -> Bool {
        defer { self.promptsForPermission = false }
        if self.options.hasCapturePermission() {
            return true
        }
        guard self.promptsForPermission else { return false }
        _ = self.options.requestCapturePermission()
        return self.options.hasCapturePermission()
    }

    private func scheduleScanRetry() {
        guard self.scanRetriesLeft > 0 else {
            self.logger.warning("no WebKit audio process to tap after \(Self.maxScanRetries) rescans")
            return
        }
        self.scanRetriesLeft -= 1
        self.scheduleStart(after: self.options.scanRetryInterval) { service in
            guard !service.engine.isRunning, service.options.isPlaybackActive() else { return }
            service.attemptStart(playbackKnownActive: true)
        }
    }

    private func verifyTap() {
        self.verificationTask?.cancel()
        let initialProgress = self.options.playbackProgress()
        self.verificationTask = Task { [weak self] in
            while let interval = self?.options.tapVerificationPollInterval {
                try? await Task.sleep(for: interval)
                guard let self, !Task.isCancelled, self.engine.isRunning, self.settings.isEnabled, !self.engine.hasObservedAudio else { return }
                let progressed = self.options.playbackProgress() - initialProgress
                guard self.options.isPlaybackActive(), progressed >= self.options.tapVerificationProgressThreshold else { continue }
                self.logger.warning("tap stayed silent for \(String(format: "%.1f", progressed))s of active playback — inferring permission denial")
                self.failure = .permission
                self.stopEngine()
                return
            }
        }
    }

    private func handleDefaultOutputChange() {
        guard self.isWanted else { return }
        self.scheduleStart(after: .milliseconds(50)) { service in
            service.logger.info("default output device changed — rebinding equalizer engine")
            service.engine.stop()
            service.attemptStart(playbackKnownActive: service.options.isPlaybackActive())
        }
    }

    private func listenForDefaultOutputChanges() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, nil) { [weak self] _, _ in
            Task { @MainActor in self?.handleDefaultOutputChange() }
        }
        if status != noErr {
            DiagnosticsLogger.equalizer.warning("failed to listen for default-output changes: \(status)")
        }
    }
}
