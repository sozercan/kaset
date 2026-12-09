import AudioToolbox
import CoreAudio
import Foundation
import Synchronization

final class EqualizerAudioEngine: EqualizerAudioEngineProtocol {
    struct RenderParameters: Equatable {
        let preampLinear: Float
        let wetMixTarget: Float

        static let unity = Self(preampLinear: 1, wetMixTarget: 1)
    }

    private struct Limiter {
        static let threshold: Float = 0.99
        static let attack: Float = 0.959
        static let release: Float = 0.9999
        static let slew: Float = 0.04

        var envelope: Float = 0
        var gain: Float = 1

        mutating func step(level: Float) -> Float {
            let coefficient = level > self.envelope ? Self.attack : Self.release
            self.envelope = coefficient * self.envelope + (1 - coefficient) * level
            let target = self.envelope > Self.threshold ? Self.threshold / self.envelope : 1
            self.gain += (target - self.gain) * Self.slew
            return self.gain
        }
    }

    private struct Channel {
        let dry: UnsafeMutablePointer<Float>
        let wet: UnsafeMutablePointer<Float>

        init?(_ input: AudioBuffer, _ output: AudioBuffer, frames: Int) {
            guard let dry = input.mData?.bindMemory(to: Float.self, capacity: frames),
                  let wet = output.mData?.bindMemory(to: Float.self, capacity: frames)
            else { return nil }
            self.dry = dry
            self.wet = wet
        }
    }

    private static let fallbackSampleRate: Float64 = 48000
    private static let crossfadeAlpha: Float = 0.002

    let parameters = TripleBuffer(RenderParameters.unity)
    private(set) var isRunning = false
    private let observedAudio = Atomic<Bool>(false)
    private let tapHelper = ProcessTapHelper()
    private let bands: [EQBand]
    private let filters: [BiquadFilter]
    private var ioProcID: AudioDeviceIOProcID?
    private var sampleRate: Float64?
    private var wetMix: Float = 1
    private var limiter = Limiter()
    private let logger = DiagnosticsLogger.equalizer

    var hasObservedAudio: Bool {
        self.observedAudio.load(ordering: .acquiring)
    }

    init(bands: [EQBand] = EQBand.defaultBands) {
        self.bands = bands
        self.filters = bands.map { _ in BiquadFilter() }
    }

    deinit {
        self.destroyIOProc()
    }

    func start() -> Result<Void, StartFailure> {
        guard !self.isRunning else { return .success(()) }
        self.observedAudio.store(false, ordering: .releasing)
        self.limiter = Limiter()
        if case let .failure(reason) = self.tapHelper.start() {
            return .failure(.tap(reason))
        }
        let result = self.startIOProc(on: self.tapHelper.aggregateDeviceID)
        if case let .failure(failure) = result {
            self.logger.error("equalizer I/O start failed: \(String(describing: failure))")
            self.tapHelper.stop()
        }
        return result
    }

    func stop() {
        self.destroyIOProc()
        self.tapHelper.stop()
        self.sampleRate = nil
        self.isRunning = false
        self.observedAudio.store(false, ordering: .releasing)
    }

    func apply(settings: EQSettings) {
        let sampleRate = Float(self.sampleRate ?? Self.fallbackSampleRate)
        self.parameters.publish(RenderParameters(
            preampLinear: powf(10, (settings.preampDB + settings.autoTrimDB) / 20),
            wetMixTarget: settings.isEnabled ? 1 : 0
        ))
        for (band, (filter, gainDB)) in zip(self.bands, zip(self.filters, settings.bandGainsDB)) {
            switch band.type {
            case .peaking:
                filter.setPeakingEQ(frequency: band.frequencyHz, q: band.q, gainDB: gainDB, sampleRate: sampleRate)
            case .lowShelf:
                filter.setLowShelf(frequency: band.frequencyHz, slope: band.q, gainDB: gainDB, sampleRate: sampleRate)
            case .highShelf:
                filter.setHighShelf(frequency: band.frequencyHz, slope: band.q, gainDB: gainDB, sampleRate: sampleRate)
            }
        }
    }

    func performRender(inputBuffers: UnsafePointer<AudioBufferList>, frameCount: UInt32, outputBuffers: UnsafeMutablePointer<AudioBufferList>) {
        let input = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputBuffers))
        let output = UnsafeMutableAudioBufferListPointer(outputBuffers)
        let frames = Int(frameCount)
        let channelCount = min(input.count, output.count)
        for index in 0 ..< channelCount {
            guard let channel = Channel(input[index], output[index], frames: frames) else { continue }
            channel.wet.update(from: channel.dry, count: frames)
            if !self.observedAudio.load(ordering: .relaxed),
               UnsafeBufferPointer(start: channel.dry, count: frames).contains(where: { $0 != 0 })
            {
                self.observedAudio.store(true, ordering: .releasing)
            }
        }
        guard channelCount > 0, let left = Channel(input[0], output[0], frames: frames) else { return }
        let right = channelCount > 1 ? Channel(input[1], output[1], frames: frames) : nil
        if channelCount > 1, right == nil {
            return
        }
        self.mix(left, right, frames: frames)
    }

    private func mix(_ left: Channel, _ right: Channel?, frames: Int) {
        for filter in self.filters {
            filter.process(left.wet, right?.wet, frameCount: frames)
        }
        let params = self.parameters.read()
        var mix = self.wetMix
        for index in 0 ..< frames {
            mix += (params.wetMixTarget - mix) * Self.crossfadeAlpha
            let wetLeft = left.wet[index] * params.preampLinear
            let wetRight = (right?.wet[index] ?? 0) * params.preampLinear
            let gain = self.limiter.step(level: max(abs(wetLeft), abs(wetRight)))
            left.wet[index] = left.dry[index] * (1 - mix) + wetLeft * gain * mix
            if let right {
                right.wet[index] = right.dry[index] * (1 - mix) + wetRight * gain * mix
            }
        }
        self.wetMix = mix
    }

    private func startIOProc(on device: AudioObjectID) -> Result<Void, StartFailure> {
        guard let rate = ProcessTapHelper.read(device, kAudioDevicePropertyNominalSampleRate, Float64(0)), rate > 0 else {
            return .failure(.invalidTapFormat)
        }
        self.sampleRate = rate
        var procID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, device, nil) { [unowned self] _, input, _, output, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(output)
            let frames = buffers.first.map { $0.mDataByteSize / UInt32(MemoryLayout<Float>.size) } ?? 0
            self.performRender(inputBuffers: input, frameCount: frames, outputBuffers: output)
        }
        guard status == noErr, let procID else { return .failure(.ioProcInstall(status)) }
        self.ioProcID = procID
        let startStatus = AudioDeviceStart(device, procID)
        guard startStatus == noErr else {
            self.destroyIOProc()
            return .failure(.engineStart("AudioDeviceStart: \(startStatus)"))
        }
        self.isRunning = true
        self.logger.info("HAL I/O proc started at \(rate) Hz")
        return .success(())
    }

    private func destroyIOProc() {
        let device = self.tapHelper.aggregateDeviceID
        guard let procID = self.ioProcID else { return }
        self.ioProcID = nil
        guard device != kAudioObjectUnknown else { return }
        AudioDeviceStop(device, procID)
        AudioDeviceDestroyIOProcID(device, procID)
    }

    enum StartFailure: Error {
        case tap(ProcessTapHelper.StartFailure)
        case invalidTapFormat
        case ioProcInstall(OSStatus)
        case engineStart(String)

        var isWaitingForPlayback: Bool {
            if case .tap(.noAudioSource) = self {
                return true
            }
            return false
        }

        var isPermissionLikely: Bool {
            switch self {
            case .tap(.tapCreation), .tap(.permissionDenied): true
            default: false
            }
        }

        var userFacingMessage: String {
            switch self {
            case .tap(.noAudioSource):
                String(localized: "The equalizer activates as soon as you start playback.")
            case let .tap(.tapCreation(status)):
                String(localized: "Couldn't capture Kaset's audio (status \(status)). Check Screen & System Audio Recording permission in System Settings.")
            case .tap(.permissionDenied):
                String(localized: "Open System Settings → Privacy & Security → Screen & System Audio Recording and enable Kaset, then toggle the equalizer on again.")
            case .tap(.aggregateDeviceCreation):
                String(localized: "Couldn't create the equalizer audio device. Restarting Kaset usually fixes this.")
            case .invalidTapFormat:
                String(localized: "The system didn't report a valid audio format for Kaset's output. Try disabling the equalizer, starting playback, then enabling it again.")
            case let .ioProcInstall(status):
                String(localized: "Couldn't install the audio I/O proc (\(status)).")
            case let .engineStart(detail):
                String(localized: "Audio engine failed to start: \(detail)")
            }
        }
    }
}
