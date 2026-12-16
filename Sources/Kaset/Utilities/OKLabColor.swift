import AppKit
import SwiftUI

struct OKLabColor: Equatable {
    private static let ditherHeadroom = 1.02

    var lightness: Double
    var greenRed: Double
    var blueYellow: Double

    init(lightness: Double, greenRed: Double, blueYellow: Double) {
        self.lightness = lightness
        self.greenRed = greenRed
        self.blueYellow = blueYellow
    }

    init(lightness: Double, chroma: Double, hue: Double) {
        self.init(lightness: lightness, greenRed: chroma * cos(hue), blueYellow: chroma * sin(hue))
    }

    init(red: Double, green: Double, blue: Double) {
        let linear = SIMD3(Self.linear(red), Self.linear(green), Self.linear(blue))
        let long = cbrt((SIMD3(0.4122214708, 0.5363325363, 0.0514459929) * linear).sum())
        let medium = cbrt((SIMD3(0.2119034982, 0.6806995451, 0.1073969566) * linear).sum())
        let short = cbrt((SIMD3(0.0883024619, 0.2817188376, 0.6299787005) * linear).sum())
        let cone = SIMD3(long, medium, short)
        self.init(
            lightness: (SIMD3(0.2104542553, 0.7936177850, -0.0040720468) * cone).sum(),
            greenRed: (SIMD3(1.9779984951, -2.4285922050, 0.4505937099) * cone).sum(),
            blueYellow: (SIMD3(0.0259040371, 0.7827717662, -0.8086757660) * cone).sum()
        )
    }

    var chroma: Double {
        hypot(self.greenRed, self.blueYellow)
    }

    var hue: Double {
        atan2(self.blueYellow, self.greenRed)
    }

    var vector: SIMD3<Double> {
        SIMD3(self.lightness, self.greenRed, self.blueYellow)
    }

    private var linearRGB: SIMD3<Double> {
        let long = self.lightness + 0.3963377774 * self.greenRed + 0.2158037573 * self.blueYellow
        let medium = self.lightness - 0.1055613458 * self.greenRed - 0.0638541728 * self.blueYellow
        let short = self.lightness - 0.0894841775 * self.greenRed - 1.2914855480 * self.blueYellow
        let cubed = SIMD3(long * long * long, medium * medium * medium, short * short * short)
        return SIMD3(
            (SIMD3(4.0767416621, -3.3077115913, 0.2309699292) * cubed).sum(),
            (SIMD3(-1.2684380046, 2.6097574011, -0.3413193965) * cubed).sum(),
            (SIMD3(-0.0041960863, -0.7034186147, 1.7076147010) * cubed).sum()
        )
    }

    private var isInGamut: Bool {
        let rgb = self.linearRGB
        return rgb.min() >= -0.0005 && rgb.max() <= 1.0005
    }

    var displayRGB: SIMD3<Double> {
        let linear = self.linearRGB.clamped(lowerBound: .zero, upperBound: .one)
        return SIMD3(Self.encoded(linear.x), Self.encoded(linear.y), Self.encoded(linear.z))
    }

    var luminance: Double {
        (SIMD3(0.2126, 0.7152, 0.0722) * self.linearRGB.clamped(lowerBound: .zero, upperBound: .one)).sum()
    }

    var color: Color {
        let rgb = self.displayRGB
        return Color(.sRGB, red: rgb.x, green: rgb.y, blue: rgb.z)
    }

    var nsColor: NSColor {
        let rgb = self.displayRGB
        return NSColor(srgbRed: rgb.x, green: rgb.y, blue: rgb.z, alpha: 1)
    }

    static func average(_ colors: [OKLabColor]) -> OKLabColor {
        let mean = colors.map(\.vector).reduce(.zero, +) / Double(max(colors.count, 1))
        return OKLabColor(lightness: mean.x, greenRed: mean.y, blueYellow: mean.z)
    }

    func mixed(with other: OKLabColor, amount: Double) -> OKLabColor {
        let blend = self.vector * (1 - amount) + other.vector * amount
        return OKLabColor(lightness: blend.x, greenRed: blend.y, blueYellow: blend.z)
    }

    func toned(lightness: Double, chroma: Double) -> OKLabColor {
        let hue = self.hue
        let target = OKLabColor(lightness: lightness, chroma: chroma, hue: hue)
        guard !target.isInGamut else { return target }
        var lower = 0.0
        var upper = chroma
        for _ in 0 ..< 12 {
            let middle = (lower + upper) / 2
            if OKLabColor(lightness: lightness, chroma: middle, hue: hue).isInGamut {
                lower = middle
            } else {
                upper = middle
            }
        }
        return OKLabColor(lightness: lightness, chroma: lower, hue: hue)
    }

    func contrast(with other: OKLabColor) -> Double {
        let luminances = [self.luminance, other.luminance].sorted()
        return (luminances[1] + 0.05) / (luminances[0] + 0.05)
    }

    func readable(on background: OKLabColor, ratio: Double) -> OKLabColor {
        let target = ratio * Self.ditherHeadroom
        let isLightText = background.luminance < 0.18
        let step = isLightText ? 0.02 : -0.02
        var candidate = self
        while candidate.contrast(with: background) < target, (0.04 ... 0.98).contains(candidate.lightness + step) {
            candidate = self.toned(lightness: candidate.lightness + step, chroma: self.chroma)
        }
        guard candidate.contrast(with: background) < target else { return candidate }
        return OKLabColor(lightness: isLightText ? 1 : 0, greenRed: 0, blueYellow: 0)
    }

    func harmonized(with lead: OKLabColor) -> OKLabColor {
        guard lead.chroma > 0.03 else { return self }
        let neutrality = max(0, 1 - self.chroma / (lead.chroma * 0.6))
        guard neutrality == 0 else {
            let pull = neutrality * 0.45
            return OKLabColor(
                lightness: self.lightness,
                greenRed: self.greenRed + (lead.greenRed - self.greenRed) * pull,
                blueYellow: self.blueYellow + (lead.blueYellow - self.blueYellow) * pull
            )
        }
        guard self.hueDistance(to: lead) < 0.5 else { return self }
        let turn = atan2(sin(lead.hue - self.hue), cos(lead.hue - self.hue))
        return OKLabColor(lightness: self.lightness, chroma: self.chroma, hue: self.hue + turn * 0.38)
    }

    func hueDistance(to other: OKLabColor) -> Double {
        let difference = abs(self.hue - other.hue)
        return min(difference, 2 * .pi - difference) / .pi
    }

    private static func linear(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    private static func encoded(_ value: Double) -> Double {
        value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
    }
}
