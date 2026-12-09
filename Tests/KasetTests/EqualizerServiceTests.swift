import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct EqualizerServiceTests {
    typealias StartFailure = EqualizerAudioEngine.StartFailure

    struct StatusCase: Sendable, CustomTestStringConvertible {
        let failure: StartFailure?
        let expected: String
        var testDescription: String {
            "\(String(describing: self.failure)) → \(self.expected)"
        }
    }

    nonisolated static let statusCases = [
        StatusCase(failure: nil, expected: "active"),
        StatusCase(failure: .tap(.noAudioSource), expected: "standby"),
        StatusCase(failure: .tap(.tapCreation(-1)), expected: "permissionNeeded"),
        StatusCase(failure: .tap(.permissionDenied), expected: "permissionNeeded"),
        StatusCase(failure: .invalidTapFormat, expected: "error"),
    ]

    private static func kind(_ status: EqualizerService.Status) -> String {
        switch status {
        case .off: "off"
        case .active: "active"
        case .standby: "standby"
        case .permissionNeeded: "permissionNeeded"
        case let .error(message): message == StartFailure.invalidTapFormat.userFacingMessage ? "error" : "unexpected"
        }
    }

    private static func isPermissionNeeded(_ status: EqualizerService.Status) -> Bool {
        self.kind(status) == "permissionNeeded"
    }

    @Test("Edits replace, clamp, and mark presets as expected")
    func settingsEdits() {
        let service = EqualizerHarness().service
        service.apply(preset: .bassBooster)
        #expect(service.settings.preset == .bassBooster)
        #expect(service.settings.bandGainsDB == EQPreset.bassBooster.bandGainsDB)
        service.setPreamp(-3)
        #expect(service.settings.preset == .bassBooster)
        #expect(service.settings.preampDB == -3)
        service.setGain(forBandAt: 0, to: 1.5)
        #expect(service.settings.preset == .custom)
        #expect(service.settings.bandGainsDB[0] == 1.5)
        service.setGain(forBandAt: 0, to: 999)
        #expect(service.settings.bandGainsDB[0] == EQSettings.maxGainDB)
        service.setGain(forBandAt: 0, to: -999)
        #expect(service.settings.bandGainsDB[0] == EQSettings.minGainDB)
        let before = service.settings.bandGainsDB
        service.setGain(forBandAt: 999, to: 5)
        #expect(service.settings.bandGainsDB == before)
        service.setEnabled(true)
        service.reset()
        #expect(service.settings.preset == .flat)
        #expect(service.settings.bandGainsDB.allSatisfy { $0 == 0 })
        #expect(service.settings.isEnabled)
    }

    @Test("Enabling maps each engine start result to a status", arguments: Self.statusCases)
    func enablingReportsStatus(_ testCase: StatusCase) {
        let harness = EqualizerHarness(testCase.failure.map { .failure($0) } ?? .success(()))
        harness.service.apply(preset: .jazz)
        harness.service.setEnabled(true)
        #expect(harness.engine.startCallCount == 1)
        #expect(harness.service.settings.isEnabled)
        #expect(Self.kind(harness.service.status) == testCase.expected)
        #expect(harness.engine.lastAppliedSettings?.preset == (testCase.failure == nil ? .jazz : nil))
        harness.service.setEnabled(false)
        #expect(harness.service.status == .off)
        #expect(harness.engine.stopCallCount >= 1)
    }

    @Test("Enabling prompts for missing capture permission", arguments: [true, false])
    func enablingRequestsPermission(granted: Bool) {
        let harness = EqualizerHarness()
        harness.permission = false
        harness.grantOnRequest = granted
        harness.service.setEnabled(true)
        #expect(harness.permissionRequests == 1)
        #expect(harness.engine.startCallCount == (granted ? 1 : 0))
        #expect(harness.service.settings.isEnabled)
        #expect(granted ? harness.service.status == .active : Self.isPermissionNeeded(harness.service.status))
    }

    @Test("Launching with a persisted enabled state never prompts")
    func launchDoesNotPrompt() throws {
        let harness = EqualizerHarness()
        harness.permission = false
        try harness.persist(EQSettings(isEnabled: true, preampDB: 0, bandGainsDB: [], preset: .flat))
        #expect(Self.isPermissionNeeded(harness.service.status))
        #expect(harness.permissionRequests == 0)
        #expect(harness.engine.startCallCount == 0)
    }

    @Test("Retrying after a permission failure starts the engine once")
    func retryAfterPermissionRestore() async {
        let harness = EqualizerHarness(.failure(.tap(.tapCreation(-1))))
        harness.service.setEnabled(true)
        harness.engine.startResult = .success(())
        for _ in 0 ..< 5 {
            harness.service.retryStartIfEnabled()
        }
        #expect(await harness.waitUntil { harness.service.status == .active })
        try? await Task.sleep(for: .milliseconds(40))
        #expect(harness.engine.startCallCount == 2)
    }

    @Test("Retrying while disabled does nothing")
    func retryWhileDisabled() async {
        let harness = EqualizerHarness()
        harness.service.retryStartIfEnabled()
        try? await Task.sleep(for: .milliseconds(45))
        #expect(harness.engine.startCallCount == 0)
    }

    @Test("Rescans during playback stop after the retry limit")
    func rescansStopAfterLimit() async {
        let harness = EqualizerHarness(.failure(.tap(.noAudioSource)), playing: true)
        harness.service.setEnabled(true)
        harness.service.retryStartIfEnabled()
        #expect(await harness.waitUntil { harness.engine.startCallCount == 7 })
        try? await Task.sleep(for: .milliseconds(40))
        #expect(harness.engine.startCallCount == 7)
        #expect(harness.service.status == .standby)
    }

    @Test("A rescan starts the engine once WebKit's audio process appears")
    func rescanFindsAudioProcess() async {
        let harness = EqualizerHarness(.failure(.tap(.noAudioSource)), playing: true)
        harness.service.setEnabled(true)
        #expect(await harness.waitUntil { harness.engine.startCallCount >= 3 })
        #expect(harness.service.status == .standby)
        harness.engine.startResult = .success(())
        #expect(await harness.waitUntil { harness.service.status == .active })
    }

    @Test("Rescans stop when playback stops")
    func rescansStopWithPlayback() async {
        let harness = EqualizerHarness(.failure(.tap(.noAudioSource)), playing: true)
        harness.service.setEnabled(true)
        #expect(await harness.waitUntil { harness.engine.startCallCount >= 2 })
        harness.playing = false
        let attempts = harness.engine.startCallCount
        try? await Task.sleep(for: .milliseconds(40))
        #expect(harness.engine.startCallCount == attempts)
    }

    @Test("A missed scan after permission is granted clears the permission warning")
    func missedScanClearsPermissionWarning() async {
        let harness = EqualizerHarness(.failure(.tap(.noAudioSource)), playing: true)
        harness.permission = false
        harness.grantOnRequest = false
        harness.service.setEnabled(true)
        #expect(Self.isPermissionNeeded(harness.service.status))
        harness.permission = true
        harness.service.retryStartIfEnabled()
        #expect(await harness.waitUntil { harness.engine.startCallCount >= 1 })
        #expect(harness.service.status == .standby)
    }

    @Test("A silent tap infers permission denial only after enough playback", arguments: [1.5, 8])
    func silentTapInference(progress: TimeInterval) async {
        let harness = EqualizerHarness(playing: true)
        harness.engine.hasObservedAudio = false
        harness.service.setEnabled(true)
        #expect(harness.service.status == .active)
        let stops = harness.engine.stopCallCount
        harness.progress = progress
        let inferred = await harness.waitUntil(timeout: progress >= 8 ? .seconds(3) : .milliseconds(80)) {
            harness.engine.stopCallCount > stops
        }
        #expect(inferred == (progress >= 8))
        #expect(harness.service.settings.isEnabled)
        #expect(inferred ? Self.isPermissionNeeded(harness.service.status) : harness.service.status == .active)
        harness.service.setEnabled(false)
    }

    @Test("Settings persist, including enabled intent after a permission failure")
    func persistence() async {
        let harness = EqualizerHarness(.failure(.tap(.tapCreation(-1))))
        harness.service.apply(preset: .rock)
        harness.service.setPreamp(-2)
        harness.service.setGain(forBandAt: 1, to: 3.5)
        harness.service.setEnabled(true)
        await harness.service.awaitPendingPersistence()
        let revived = harness.makeService(engine: MockEqualizerAudioEngine()).settings
        #expect(revived.preset == .custom)
        #expect(revived.preampDB == -2)
        #expect(revived.bandGainsDB[1] == 3.5)
        #expect(revived.isEnabled)
    }

    @Test("Persisted settings with a short band list are padded")
    func persistenceNormalisesBandCount() throws {
        let harness = EqualizerHarness()
        try harness.persist(EQSettings(isEnabled: false, preampDB: 0, bandGainsDB: [1, 2, 3], preset: .custom))
        #expect(harness.service.settings.bandGainsDB.count == EQBand.defaultBands.count)
        #expect(harness.service.settings.bandGainsDB.prefix(3) == [1, 2, 3])
    }
}
