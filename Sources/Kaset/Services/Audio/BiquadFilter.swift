import Foundation

final class BiquadFilter {
    struct Coefficients: Equatable {
        var b0: Double
        var b1: Double
        var b2: Double
        var a1: Double
        var a2: Double

        static let identity = Self(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)

        fileprivate mutating func approach(_ target: Self, alpha: Double) {
            self.b0 += (target.b0 - self.b0) * alpha
            self.b1 += (target.b1 - self.b1) * alpha
            self.b2 += (target.b2 - self.b2) * alpha
            self.a1 += (target.a1 - self.a1) * alpha
            self.a2 += (target.a2 - self.a2) * alpha
        }
    }

    private struct Delay {
        var z1: Double = 0
        var z2: Double = 0
    }

    private static let smoothingAlpha: Double = 0.004

    let targets = TripleBuffer(Coefficients.identity)
    private var current = Coefficients.identity
    private var left = Delay()
    private var right = Delay()

    private struct Terms {
        let a: Double
        let cosW: Double
        let sinW: Double

        init?(_ frequency: Float, _ gainDB: Float, _ sampleRate: Float) {
            guard sampleRate > 0, frequency > 0 else { return nil }
            let omega = 2 * Double.pi * Double(frequency) / Double(sampleRate)
            self.a = pow(10, Double(gainDB) / 40)
            self.cosW = cos(omega)
            self.sinW = sin(omega)
        }
    }

    func setPeakingEQ(frequency: Float, q: Float, gainDB: Float, sampleRate: Float) {
        guard q > 0, let t = Terms(frequency, gainDB, sampleRate) else { return }
        let alpha = t.sinW / (2 * Double(q))
        self.install([1 + alpha * t.a, -2 * t.cosW, 1 - alpha * t.a, 1 + alpha / t.a, -2 * t.cosW, 1 - alpha / t.a])
    }

    func setLowShelf(frequency: Float, slope: Float, gainDB: Float, sampleRate: Float) {
        self.setShelf(sign: 1, frequency: frequency, slope: slope, gainDB: gainDB, sampleRate: sampleRate)
    }

    func setHighShelf(frequency: Float, slope: Float, gainDB: Float, sampleRate: Float) {
        self.setShelf(sign: -1, frequency: frequency, slope: slope, gainDB: gainDB, sampleRate: sampleRate)
    }

    func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>?, frameCount: Int) {
        let target = self.targets.read()
        let end = Self.run(left, frameCount, from: self.current, toward: target, delay: &self.left)
        if let right {
            _ = Self.run(right, frameCount, from: self.current, toward: target, delay: &self.right)
        }
        self.current = end
    }

    private static func run(
        _ samples: UnsafeMutablePointer<Float>,
        _ frameCount: Int,
        from start: Coefficients,
        toward target: Coefficients,
        delay: inout Delay
    ) -> Coefficients {
        var c = start
        var (z1, z2) = (delay.z1, delay.z2)
        for index in 0 ..< frameCount {
            c.approach(target, alpha: self.smoothingAlpha)
            let x = Double(samples[index])
            let y = c.b0 * x + z1
            z1 = c.b1 * x - c.a1 * y + z2
            z2 = c.b2 * x - c.a2 * y
            samples[index] = Float(y)
        }
        delay = Delay(z1: z1, z2: z2)
        return c
    }

    private func setShelf(sign: Double, frequency: Float, slope: Float, gainDB: Float, sampleRate: Float) {
        guard slope > 0, let t = Terms(frequency, gainDB, sampleRate) else { return }
        let a = t.a
        let alpha = t.sinW / 2 * sqrt((a + 1 / a) * (1 / min(Double(slope), 1) - 1) + 2)
        let plus = a + 1
        let minus = sign * (a - 1)
        let twoSqrtAAlpha = 2 * sqrt(a) * alpha
        self.install([
            a * (plus - minus * t.cosW + twoSqrtAAlpha),
            2 * a * (minus - plus * t.cosW),
            a * (plus - minus * t.cosW - twoSqrtAAlpha),
            plus + minus * t.cosW + twoSqrtAAlpha,
            -2 * (minus + plus * t.cosW),
            plus + minus * t.cosW - twoSqrtAAlpha,
        ])
    }

    private func install(_ raw: [Double]) {
        let a0 = raw[3]
        guard a0.isFinite, abs(a0) > 1e-10 else { return }
        let scale = 1 / a0
        self.targets.publish(Coefficients(b0: raw[0] * scale, b1: raw[1] * scale, b2: raw[2] * scale, a1: raw[4] * scale, a2: raw[5] * scale))
    }
}
