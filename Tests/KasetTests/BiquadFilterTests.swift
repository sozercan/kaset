import CoreAudio
import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.service))
struct BiquadFilterTests {
    enum Shape: Sendable {
        case flat
        case peaking(Float, Float)
        case lowShelf(Float, Float)
        case highShelf(Float, Float)

        func make() -> BiquadFilter {
            let filter = BiquadFilter()
            switch self {
            case .flat: break
            case let .peaking(hz, gain): filter.setPeakingEQ(frequency: hz, q: 1, gainDB: gain, sampleRate: BiquadFilterTests.sampleRate)
            case let .lowShelf(hz, gain): filter.setLowShelf(frequency: hz, slope: 0.71, gainDB: gain, sampleRate: BiquadFilterTests.sampleRate)
            case let .highShelf(hz, gain): filter.setHighShelf(frequency: hz, slope: 0.71, gainDB: gain, sampleRate: BiquadFilterTests.sampleRate)
            }
            return filter
        }
    }

    struct ResponseCase: Sendable, CustomTestStringConvertible {
        let shape: Shape
        let signalHz: Float
        let peak: ClosedRange<Float>
        var testDescription: String {
            "\(self.shape) @ \(self.signalHz) Hz"
        }
    }

    static let sampleRate: Float = 48000

    static let responses = [
        ResponseCase(shape: .flat, signalHz: 1000, peak: 0.99 ... 1.01),
        ResponseCase(shape: .peaking(1000, 6), signalHz: 1000, peak: 1.7 ... 2.3),
        ResponseCase(shape: .peaking(1000, -6), signalHz: 1000, peak: 0.4 ... 0.6),
        ResponseCase(shape: .peaking(60, 12), signalHz: 8000, peak: 0.85 ... 1.15),
        ResponseCase(shape: .lowShelf(200, 6), signalHz: 60, peak: 1.6 ... 2.2),
        ResponseCase(shape: .lowShelf(200, 12), signalHz: 8000, peak: 0.85 ... 1.15),
        ResponseCase(shape: .highShelf(5000, 6), signalHz: 12000, peak: 1.6 ... 2.2),
        ResponseCase(shape: .highShelf(5000, 12), signalHz: 100, peak: 0.9 ... 1.1),
    ]

    static func sine(_ hz: Float, count: Int) -> [Float] {
        let omega = 2 * Float.pi * hz / self.sampleRate
        return (0 ..< count).map { sinf(omega * Float($0)) }
    }

    static func filtered(_ filter: BiquadFilter, _ channels: [Float]...) -> [[Float]] {
        var left = channels[0]
        var right = channels.dropFirst().first ?? []
        let stereo = channels.count > 1
        left.withUnsafeMutableBufferPointer { leftBuffer in
            right.withUnsafeMutableBufferPointer { rightBuffer in
                guard let base = leftBuffer.baseAddress else { return }
                filter.process(base, stereo ? rightBuffer.baseAddress : nil, frameCount: leftBuffer.count)
            }
        }
        return stereo ? [left, right] : [left]
    }

    @Test("Each filter shape produces the expected steady-state gain", arguments: Self.responses)
    func frequencyResponse(_ testCase: ResponseCase) {
        let output = Self.filtered(testCase.shape.make(), Self.sine(testCase.signalHz, count: 8192))[0]
        let peak = output.suffix(2048).map(abs).max() ?? 0
        #expect(testCase.peak.contains(peak))
    }

    @Test("Extreme gains stay numerically stable over a long run")
    func extremeGainStaysStable() {
        let output = Self.filtered(Shape.peaking(1000, 12).make(), Self.sine(1000, count: 48000))[0]
        let finite = output.allSatisfy(\.isFinite)
        #expect(finite)
    }

    @Test("Stereo channels share coefficients but not state")
    func stereoMatchesMonoPerChannel() {
        let signal = Self.sine(1000, count: 4096)
        let stereo = Self.filtered(Shape.peaking(1000, 6).make(), signal, Array(repeating: 0, count: signal.count))
        let mono = Self.filtered(Shape.peaking(1000, 6).make(), signal)[0]
        #expect(stereo[0] == mono)
        #expect(stereo[1].allSatisfy { abs($0) < 1e-6 })
        #expect((stereo[0].suffix(1024).map(abs).max() ?? 0) > 1.5)
    }

    @Test("A reserved triple-buffer slot survives writer wraparound")
    func tripleBufferReservedSlot() {
        let buffer = TripleBuffer(0)
        buffer.publish(1)
        let snapshot = buffer.read {
            for value in 2 ... 7 {
                buffer.publish(value)
            }
        }
        #expect(snapshot == 1)
        #expect(buffer.read() == 7)
    }

    @Test("Filters publish the latest coefficients", arguments: [6, -6] as [Float])
    func filterPublishesLatestTargets(gain: Float) {
        let filter = Shape.peaking(1000, -gain).make()
        filter.setPeakingEQ(frequency: 1000, q: 1, gainDB: gain, sampleRate: Self.sampleRate)
        #expect(filter.targets.read() == Shape.peaking(1000, gain).make().targets.read())
    }
}

struct EqualizerRenderTests {
    static func settings(enabled: Bool, gainDB: Float) -> EQSettings {
        EQSettings(isEnabled: enabled, preampDB: 3, bandGainsDB: Array(repeating: gainDB, count: EQBand.defaultBands.count), preset: .custom)
    }

    static func render(_ engine: EqualizerAudioEngine, channels: Int, blocks: Int) -> [[Float]] {
        let frames = 256
        let dry = BiquadFilterTests.sine(1000, count: frames).map { $0 * 0.5 }
        let pointers = (0 ..< channels * 2).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: frames) }
        let inList = AudioBufferList.allocate(maximumBuffers: channels)
        let outList = AudioBufferList.allocate(maximumBuffers: channels)
        defer {
            pointers.forEach { $0.deallocate() }
            free(inList.unsafeMutablePointer)
            free(outList.unsafeMutablePointer)
        }
        let bytes = UInt32(frames * MemoryLayout<Float>.size)
        for channel in 0 ..< channels {
            inList[channel] = AudioBuffer(mNumberChannels: 1, mDataByteSize: bytes, mData: pointers[channel])
            outList[channel] = AudioBuffer(mNumberChannels: 1, mDataByteSize: bytes, mData: pointers[channels + channel])
        }
        for _ in 0 ..< blocks {
            pointers.prefix(channels).forEach { $0.update(from: dry, count: frames) }
            engine.performRender(inputBuffers: inList.unsafePointer, frameCount: UInt32(frames), outputBuffers: outList.unsafeMutablePointer)
        }
        return pointers.suffix(channels).map { output in (0 ..< frames).map { output[$0] - dry[$0] } }
    }

    @Test("Render publishes the latest parameters")
    func publishesParameters() {
        let engine = EqualizerAudioEngine()
        let settings = Self.settings(enabled: false, gainDB: -6)
        engine.apply(settings: settings)
        #expect(engine.parameters.read() == .init(preampLinear: powf(10, (settings.preampDB + settings.autoTrimDB) / 20), wetMixTarget: 0))
    }

    @Test("Disabled EQ crossfades to the dry signal", arguments: [1, 2])
    func disabledIsDry(channels: Int) {
        let engine = EqualizerAudioEngine()
        engine.apply(settings: Self.settings(enabled: false, gainDB: 6))
        let delta = Self.render(engine, channels: channels, blocks: 200)
        #expect(delta.allSatisfy { $0.allSatisfy { abs($0) < 1e-4 } })
        #expect(engine.hasObservedAudio)
    }

    @Test("Enabled EQ changes the signal and stays finite", arguments: [1, 2])
    func enabledIsWet(channels: Int) {
        let engine = EqualizerAudioEngine()
        engine.apply(settings: Self.settings(enabled: true, gainDB: 6))
        let delta = Self.render(engine, channels: channels, blocks: 200)
        let finite = delta.allSatisfy { $0.allSatisfy(\.isFinite) }
        #expect(finite)
        #expect(delta.allSatisfy { ($0.map(abs).max() ?? 0) > 0.05 })
        #expect(channels == 1 || delta[0] == delta[1])
    }
}
