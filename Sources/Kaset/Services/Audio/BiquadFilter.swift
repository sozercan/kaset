import Foundation
import os

final class BiquadFilter {
    struct Coefficients: Equatable {
        var b0: Double, b1: Double, b2: Double, a1: Double, a2: Double

        init() {
            (self.b0, self.b1, self.b2, self.a1, self.a2) = (1, 0, 0, 0, 0)
        }

        init?(band: EQBand, gainDB: Float, sampleRate: Float) {
            guard sampleRate > 0, band.frequencyHz > 0, band.frequencyHz < sampleRate / 2, band.q > 0 else { return nil }
            let omega = 2 * Double.pi * Double(band.frequencyHz) / Double(sampleRate)
            let (a, cosW, sinW) = (pow(10, Double(gainDB) / 40), cos(omega), sin(omega))
            let raw = switch band.type {
            case .peaking: Self.peaking(a: a, cosW: cosW, alpha: sinW / (2 * Double(band.q)))
            case .lowShelf: Self.shelf(sign: 1, a: a, cosW: cosW, sinW: sinW, slope: Double(band.q))
            case .highShelf: Self.shelf(sign: -1, a: a, cosW: cosW, sinW: sinW, slope: Double(band.q))
            }
            let a0 = raw[3]
            guard a0.isFinite, abs(a0) > 1e-10 else { return nil }
            (self.b0, self.b1, self.b2, self.a1, self.a2) = (raw[0] / a0, raw[1] / a0, raw[2] / a0, raw[4] / a0, raw[5] / a0)
        }

        private static func peaking(a: Double, cosW: Double, alpha: Double) -> [Double] {
            [1 + alpha * a, -2 * cosW, 1 - alpha * a, 1 + alpha / a, -2 * cosW, 1 - alpha / a]
        }

        private static func shelf(sign: Double, a: Double, cosW: Double, sinW: Double, slope: Double) -> [Double] {
            let alpha = sinW / 2 * sqrt((a + 1 / a) * (1 / min(slope, 1) - 1) + 2)
            let (plus, minus, root) = (a + 1, sign * (a - 1), 2 * sqrt(a) * alpha)
            return [
                a * (plus - minus * cosW + root), 2 * a * (minus - plus * cosW), a * (plus - minus * cosW - root),
                plus + minus * cosW + root, -2 * (minus + plus * cosW), plus + minus * cosW - root,
            ]
        }

        fileprivate mutating func approach(_ target: Self) {
            let alpha = 0.004
            self.b0 += (target.b0 - self.b0) * alpha
            self.b1 += (target.b1 - self.b1) * alpha
            self.b2 += (target.b2 - self.b2) * alpha
            self.a1 += (target.a1 - self.a1) * alpha
            self.a2 += (target.a2 - self.a2) * alpha
        }
    }

    let band: EQBand
    let target = OSAllocatedUnfairLock(initialState: Coefficients())
    private var current = Coefficients()
    private var latest = Coefficients()
    private var delays = [(0.0, 0.0), (0.0, 0.0)]

    init(band: EQBand) {
        self.band = band
    }

    func configure(gainDB: Float, sampleRate: Float) {
        let coefficients = Coefficients(band: self.band, gainDB: gainDB, sampleRate: sampleRate) ?? Coefficients()
        self.target.withLock { $0 = coefficients }
    }

    func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>?, frameCount: Int) {
        self.latest = self.target.withLockIfAvailable { $0 } ?? self.latest
        let end = self.run(left, frameCount, toward: self.latest, channel: 0)
        if let right {
            _ = self.run(right, frameCount, toward: self.latest, channel: 1)
        }
        self.current = end
    }

    private func run(_ samples: UnsafeMutablePointer<Float>, _ frameCount: Int, toward target: Coefficients, channel: Int) -> Coefficients {
        var c = self.current
        var (z1, z2) = self.delays[channel]
        for index in 0 ..< frameCount {
            c.approach(target)
            let x = Double(samples[index])
            let y = c.b0 * x + z1
            z1 = c.b1 * x - c.a1 * y + z2
            z2 = c.b2 * x - c.a2 * y
            samples[index] = Float(y)
        }
        self.delays[channel] = (z1, z2)
        return c
    }
}
