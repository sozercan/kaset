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
        case permissionNeeded
        case error(String)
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
        var retryStartDelay: Duration = .milliseconds(500)
    }

    private enum Failure {
        case permission
        case engine(EqualizerAudioEngine.StartFailure)
    }

    private static let settingsKey = "settings.equalizer"

    var settings: EQSettings {
        didSet {
            guard self.settings != oldValue else { return }
            self.defaults.set(try? JSONEncoder().encode(self.settings), forKey: Self.settingsKey)
            self.syncEngine()
        }
    }

    private var failure: Failure?
    private var promptsForPermission = false
    private let engine: any EqualizerAudioOutput
    private let defaults: UserDefaults
    private let options: Options
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var verificationTask: Task<Void, Never>?

    init(engine: any EqualizerAudioOutput = EqualizerAudioEngine(), defaults: UserDefaults = .standard, options: Options = Options()) {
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
        case (.permission, _, _): .permissionNeeded
        case (_, false, _): .off
        case (_, true, true): .active
        case let (.engine(failure), true, false): .error(failure.userFacingMessage)
        case (nil, true, false): .standby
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
        self.settings = EQSettings(isEnabled: self.settings.isEnabled, preampDB: 0, bandGainsDB: EQPreset.flat.bandGainsDB, preset: .flat)
    }

    func syncForAppExperience() {
        self.syncEngine()
    }

    func retryStartIfEnabled() {
        guard self.isWanted, !self.engine.isRunning else { return }
        self.scheduleStart(after: self.options.retryStartDelay, restarting: false)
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

    private func syncEngine() {
        guard self.isWanted else {
            self.stopEngine()
            if case .engine = self.failure {
                self.failure = nil
            }
            return
        }
        if self.engine.isRunning {
            self.engine.apply(settings: self.settings)
        } else {
            self.attemptStart()
        }
    }

    private func stopEngine() {
        self.startTask?.cancel()
        self.verificationTask?.cancel()
        self.engine.stop()
    }

    private func scheduleStart(after delay: Duration, restarting: Bool) {
        self.startTask?.cancel()
        self.startTask = Task { [weak self, options] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.isWanted else { return }
            if restarting {
                self.engine.stop()
            } else if self.engine.isRunning {
                return
            }
            for rescan in 0 ... 5 {
                guard self.attemptStart(), rescan < 5 else { return }
                try? await Task.sleep(for: options.scanRetryInterval)
                guard !Task.isCancelled, self.isWanted, !self.engine.isRunning, options.isPlaybackActive() else { return }
            }
        }
    }

    @discardableResult
    private func attemptStart() -> Bool {
        guard self.ensureCapturePermission() else {
            self.failPermission()
            return false
        }
        do {
            try self.engine.start()
            self.failure = nil
            self.engine.apply(settings: self.settings)
            self.verifyTap()
        } catch .noAudioSource {
            self.failure = nil
            return true
        } catch .permissionDenied, .tapCreation {
            self.failPermission()
        } catch {
            DiagnosticsLogger.equalizer.warning("Equalizer start failed: \(String(describing: error))")
            self.failure = .engine(error)
        }
        return false
    }

    private func failPermission() {
        self.failure = .permission
        self.stopEngine()
    }

    private func ensureCapturePermission() -> Bool {
        defer { self.promptsForPermission = false }
        guard !self.options.hasCapturePermission(), self.promptsForPermission else { return self.options.hasCapturePermission() }
        _ = self.options.requestCapturePermission()
        return self.options.hasCapturePermission()
    }

    private func verifyTap() {
        self.verificationTask?.cancel()
        let initialProgress = self.options.playbackProgress()
        self.verificationTask = Task { [weak self, options] in
            while !Task.isCancelled {
                try? await Task.sleep(for: options.tapVerificationPollInterval)
                guard !Task.isCancelled, let self, self.engine.isRunning, !self.engine.hasObservedAudio else { return }
                if options.isPlaybackActive(), options.playbackProgress() - initialProgress >= 8 {
                    DiagnosticsLogger.equalizer.warning("Equalizer tap stayed silent during playback; inferring permission denial")
                    self.failPermission()
                    return
                }
            }
        }
    }

    nonisolated static func outputChangeListener(for service: EqualizerService) -> AudioObjectPropertyListenerBlock {
        { @Sendable [weak service] _, _ in
            Task { @MainActor in
                guard let service, service.isWanted else { return }
                service.scheduleStart(after: .milliseconds(50), restarting: true)
            }
        }
    }

    private func listenForDefaultOutputChanges() {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, nil, Self.outputChangeListener(for: self))
    }
}
