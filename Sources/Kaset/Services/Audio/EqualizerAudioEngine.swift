import AudioToolbox
import CoreAudio
import Foundation
import os
import Synchronization

final class EqualizerAudioEngine: EqualizerAudioOutput {
    enum StartFailure: Error, Equatable {
        case noAudioSource
        case permissionDenied
        case tapCreation(OSStatus)
        case aggregateDeviceCreation
        case invalidTapFormat
        case ioProcInstall(OSStatus)
        case engineStart(OSStatus)

        var userFacingMessage: String {
            switch self {
            case .noAudioSource, .permissionDenied, .tapCreation:
                String(localized: "Open System Settings → Privacy & Security → Screen & System Audio Recording and enable Kaset, then toggle the equalizer on again.")
            case .aggregateDeviceCreation:
                String(localized: "Couldn't create the equalizer audio device. Restarting Kaset usually fixes this.")
            case .invalidTapFormat:
                String(localized: "The system didn't report a valid audio format for Kaset's output. Try disabling the equalizer, starting playback, then enabling it again.")
            case let .ioProcInstall(status):
                String(localized: "Couldn't install the audio I/O proc (\(status)).")
            case let .engineStart(status):
                String(localized: "Audio engine failed to start: \("AudioDeviceStart: \(status)")")
            }
        }
    }

    struct RenderParameters: Equatable {
        var preampLinear: Float = 1
        var wetMixTarget: Float = 1
    }

    private struct Running {
        let tap: ProcessTap
        let procID: AudioDeviceIOProcID
        let sampleRate: Float64
    }

    private struct Limiter {
        var envelope: Float = 0
        var gain: Float = 1

        mutating func step(level: Float) -> Float {
            let coefficient: Float = level > self.envelope ? 0.959 : 0.9999
            self.envelope = coefficient * self.envelope + (1 - coefficient) * level
            self.gain += ((self.envelope > 0.99 ? 0.99 / self.envelope : 1) - self.gain) * 0.04
            return self.gain
        }
    }

    let parameters = OSAllocatedUnfairLock(initialState: RenderParameters())
    private let observedAudio = Atomic<Bool>(false)
    private let filters = EQBand.defaultBands.map(BiquadFilter.init(band:))
    private var running: Running?
    private var latest = RenderParameters()
    private var wetMix: Float = 1
    private var limiter = Limiter()

    var isRunning: Bool {
        self.running != nil
    }

    var hasObservedAudio: Bool {
        self.observedAudio.load(ordering: .acquiring)
    }

    deinit {
        self.stop()
    }

    func start() throws(StartFailure) {
        guard self.running == nil else { return }
        self.observedAudio.store(false, ordering: .releasing)
        self.limiter = Limiter()
        let tap = try ProcessTap.create()
        do {
            self.running = try self.startIOProc(tap)
        } catch {
            DiagnosticsLogger.equalizer.error("Equalizer I/O start failed: \(String(describing: error))")
            tap.destroy()
            throw error
        }
    }

    func stop() {
        guard let running else { return }
        self.running = nil
        AudioDeviceStop(running.tap.aggregateID, running.procID)
        AudioDeviceDestroyIOProcID(running.tap.aggregateID, running.procID)
        running.tap.destroy()
        self.observedAudio.store(false, ordering: .releasing)
    }

    func apply(settings: EQSettings) {
        let sampleRate = Float(self.running?.sampleRate ?? 48000)
        self.parameters.withLock {
            $0 = RenderParameters(preampLinear: powf(10, (settings.preampDB + settings.autoTrimDB) / 20), wetMixTarget: settings.isEnabled ? 1 : 0)
        }
        for (filter, gainDB) in zip(self.filters, settings.bandGainsDB) {
            filter.configure(gainDB: gainDB, sampleRate: sampleRate)
        }
    }

    func performRender(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        let count = min(inputs.count, outputs.count)
        for index in 0 ..< count {
            guard let dry = Self.samples(inputs[index], frameCount), let wet = Self.samples(outputs[index], frameCount) else { continue }
            wet.update(from: dry, count: frameCount)
            if !self.observedAudio.load(ordering: .relaxed), UnsafeBufferPointer(start: dry, count: frameCount).contains(where: { $0 != 0 }) {
                self.observedAudio.store(true, ordering: .releasing)
            }
        }
        guard count > 0, let left = Self.samples(outputs[0], frameCount), let leftDry = Self.samples(inputs[0], frameCount) else { return }
        let right = count > 1 ? Self.samples(outputs[1], frameCount) : nil
        let rightDry = count > 1 ? Self.samples(inputs[1], frameCount) : nil
        guard count == 1 || (right != nil && rightDry != nil) else { return }
        for filter in self.filters {
            filter.process(left, right, frameCount: frameCount)
        }
        self.latest = self.parameters.withLockIfAvailable { $0 } ?? self.latest
        let params = self.latest
        var mix = self.wetMix
        for index in 0 ..< frameCount {
            mix += (params.wetMixTarget - mix) * 0.002
            let wetLeft = left[index] * params.preampLinear
            let wetRight = (right?[index] ?? 0) * params.preampLinear
            let gain = self.limiter.step(level: max(abs(wetLeft), abs(wetRight))) * mix
            left[index] = leftDry[index] * (1 - mix) + wetLeft * gain
            right?[index] = (rightDry?[index] ?? 0) * (1 - mix) + wetRight * gain
        }
        self.wetMix = mix
    }

    private static func samples(_ buffer: AudioBuffer, _ frames: Int) -> UnsafeMutablePointer<Float>? {
        buffer.mData?.bindMemory(to: Float.self, capacity: frames)
    }

    private func startIOProc(_ tap: ProcessTap) throws(StartFailure) -> Running {
        guard let rate = ProcessTap.read(tap.aggregateID, kAudioDevicePropertyNominalSampleRate, Float64(0)), rate > 0 else {
            throw .invalidTapFormat
        }
        var procID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, tap.aggregateID, nil) { [unowned self] _, input, _, output, _ in
            let bytes = UnsafeMutableAudioBufferListPointer(output).first?.mDataByteSize ?? 0
            self.performRender(input: input, output: output, frameCount: Int(bytes) / MemoryLayout<Float>.size)
        }
        guard status == noErr, let procID else { throw .ioProcInstall(status) }
        let startStatus = AudioDeviceStart(tap.aggregateID, procID)
        guard startStatus == noErr else {
            AudioDeviceDestroyIOProcID(tap.aggregateID, procID)
            throw .engineStart(startStatus)
        }
        return Running(tap: tap, procID: procID, sampleRate: rate)
    }
}
