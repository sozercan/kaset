import SwiftUI

struct DeepColorTheme: Equatable {
    enum Depth {
        case ambient
        case immersive
    }

    static let surfaceOpacity = 0.7

    enum Motion: Equatable {
        case calm
        case flowing
        case lively

        var speed: Double {
            switch self {
            case .calm: 1.2
            case .flowing: 2
            case .lively: 3.6
            }
        }

        var frameRate: Float {
            switch self {
            case .calm: 12
            case .flowing: 15
            case .lively: 24
            }
        }

        var relief: Double {
            switch self {
            case .calm: 0.045
            case .flowing: 0.065
            case .lively: 0.11
            }
        }
    }

    let depth: Depth
    let motion: Motion
    let mesh: [OKLabColor]
    let base: OKLabColor
    let primary: OKLabColor
    let secondary: OKLabColor
    let tertiary: OKLabColor
    let accent: OKLabColor
    let onAccent: OKLabColor
    let surface: OKLabColor
    let textBackgrounds: [OKLabColor]

    init(palette: ArtworkPalette, backdrop: ArtworkPalette? = nil, depth: Depth, colorScheme: ColorScheme, motion: Motion = .calm) {
        let tones = Tones(depth: depth, isDark: colorScheme == .dark, relief: motion.relief)
        let backdrop = backdrop ?? palette
        let lead = tones.background(backdrop.lead)
        let mesh = Self.arrange(backdrop.swatches.map { swatch in
            let color = tones.background(swatch.color.harmonized(with: backdrop.lead))
            let highest = min(lead.lightness + tones.spread, tones.ceiling / (1 + tones.relief))
            return color.toned(lightness: min(max(color.lightness, lead.lightness - tones.spread), highest), chroma: color.chroma)
        })
        let base = lead.toned(lightness: lead.lightness + tones.baseShift, chroma: lead.chroma * 0.92)
        let surface = lead.toned(lightness: lead.lightness + tones.surfaceShift(from: lead), chroma: lead.chroma * 1.1)
        let textBackgrounds = Self.textBackgrounds(mesh: mesh, base: base, surface: surface, relief: motion.relief, isDark: tones.isDark)
        let hardest = textBackgrounds.max { tones.isDark ? $0.luminance < $1.luminance : $0.luminance > $1.luminance } ?? base
        let accent = tones.accent(palette.accent).readable(on: hardest, ratio: 4.5)

        self.depth = depth
        self.motion = motion
        self.mesh = mesh
        self.base = base
        self.accent = accent
        self.primary = tones.primary(palette.accent).readable(on: hardest, ratio: 6)
        self.secondary = tones.secondary(palette.support).readable(on: hardest, ratio: 4.5)
        self.tertiary = tones.tertiary(palette.support).readable(on: hardest, ratio: 4.5)
        self.surface = surface
        self.textBackgrounds = textBackgrounds
        self.onAccent = tones.onAccent(palette.lead).readable(on: accent, ratio: 4.5)
    }

    func liveMesh(_ frame: ArtworkPalette) -> [OKLabColor] {
        let colors = Self.arrange(frame.swatches.map { $0.color.harmonized(with: frame.lead) })
        let isDark = self.primary.luminance > self.base.luminance
        let limit = self.textBackgrounds.map(\.luminance)
        let boundary = (isDark ? limit.max() : limit.min()) ?? self.base.luminance
        return zip(self.mesh, colors).map { original, sample in
            var lightness = original.lightness
            for _ in 0 ..< 8 {
                let color = sample.toned(lightness: lightness, chroma: min(sample.chroma, 0.155))
                let backgrounds = Self.textBackgrounds(mesh: [color], base: self.base, surface: self.surface, relief: self.motion.relief, isDark: isDark)
                if backgrounds.allSatisfy({ isDark ? $0.luminance <= boundary : $0.luminance >= boundary }) {
                    return color
                }
                lightness += isDark ? -0.01 : 0.01
            }
            return original
        }
    }

    var settle: Double {
        self.depth == .immersive ? 0.82 : 0.45
    }

    var topEdge: OKLabColor {
        OKLabColor.average(Array(self.mesh.prefix(2)))
    }

    var bottomEdge: OKLabColor {
        OKLabColor.average(Array(self.mesh.suffix(2))).mixed(with: self.base, amount: self.settle)
    }

    var glassFill: Color {
        self.base.color.opacity(0.62)
    }

    private static func textBackgrounds(mesh: [OKLabColor], base: OKLabColor, surface: OKLabColor, relief: Double, isDark: Bool) -> [OKLabColor] {
        let moving = mesh.map { $0.toned(lightness: $0.lightness * (isDark ? 1 + relief : 1 - relief), chroma: $0.chroma) }
        let backgrounds = moving + [base]
        return backgrounds + backgrounds.map { $0.mixed(with: surface, amount: Self.surfaceOpacity) }
    }

    private static func arrange(_ colors: [OKLabColor]) -> [OKLabColor] {
        guard let lead = colors.first else { return [] }
        let others = Array(colors.dropFirst().prefix(4))
        let pattern: [Int?] = [nil, 0, 1, nil, 2, 3]
        return pattern.map { index in
            guard let index, !others.isEmpty else { return lead }
            return others[index % others.count]
        }
    }
}

private struct Tones {
    let depth: DeepColorTheme.Depth
    let isDark: Bool
    let relief: Double

    var spread: Double {
        self.depth == .ambient ? 0.045 : 0.06
    }

    func surfaceShift(from lead: OKLabColor) -> Double {
        switch (self.depth, self.isDark) {
        case (.ambient, true): 0.10
        case (.immersive, true): lead.lightness > 0.36 ? -0.10 : 0.09
        case (.ambient, false): -0.05
        case (.immersive, false): 0.07
        }
    }

    var ceiling: Double {
        self.isDark ? 0.47 : 1
    }

    var baseShift: Double {
        switch (self.depth, self.isDark) {
        case (.ambient, true): -0.035
        case (.immersive, true): -0.065
        case (.ambient, false): 0.015
        case (.immersive, false): 0.03
        }
    }

    func background(_ source: OKLabColor) -> OKLabColor {
        let lightness = source.lightness
        let chroma = source.chroma
        switch (self.depth, self.isDark) {
        case (.ambient, true):
            return source.toned(lightness: 0.205 + 0.10 * lightness, chroma: min(chroma * 0.42, 0.066))
        case (.immersive, true):
            let retention = 0.9 - 0.3 * min(chroma / 0.15, 1)
            return source.toned(lightness: min(0.21 + 0.31 * lightness, self.ceiling / (1 + self.relief)), chroma: min(chroma * retention, 0.155))
        case (.ambient, false):
            return source.toned(lightness: 0.925 + 0.04 * lightness, chroma: min(chroma * 0.22, 0.032))
        case (.immersive, false):
            return source.toned(lightness: 0.82 + 0.10 * lightness, chroma: min(chroma * 0.5, 0.085))
        }
    }

    func accent(_ source: OKLabColor) -> OKLabColor {
        source.toned(lightness: self.isDark ? 0.86 : 0.50, chroma: min(source.chroma * 1.1, 0.16))
    }

    func primary(_ source: OKLabColor) -> OKLabColor {
        switch (self.depth, self.isDark) {
        case (.ambient, true): source.toned(lightness: 0.97, chroma: min(source.chroma * 0.1, 0.012))
        case (.immersive, true): source.toned(lightness: 0.93, chroma: min(source.chroma * 0.8, 0.095))
        case (.ambient, false): source.toned(lightness: 0.22, chroma: min(source.chroma * 0.2, 0.02))
        case (.immersive, false): source.toned(lightness: 0.27, chroma: min(source.chroma * 0.6, 0.07))
        }
    }

    func secondary(_ source: OKLabColor) -> OKLabColor {
        switch (self.depth, self.isDark) {
        case (.ambient, true): source.toned(lightness: 0.72, chroma: min(source.chroma * 0.35, 0.045))
        case (.immersive, true): source.toned(lightness: 0.78, chroma: min(source.chroma * 0.85, 0.13))
        case (.ambient, false): source.toned(lightness: 0.48, chroma: min(source.chroma * 0.4, 0.05))
        case (.immersive, false): source.toned(lightness: 0.42, chroma: min(source.chroma * 0.8, 0.11))
        }
    }

    func tertiary(_ source: OKLabColor) -> OKLabColor {
        let secondary = self.secondary(source)
        return secondary.toned(lightness: secondary.lightness + (self.isDark ? -0.12 : 0.12), chroma: secondary.chroma * 0.85)
    }

    func onAccent(_ source: OKLabColor) -> OKLabColor {
        source.toned(lightness: self.isDark ? 0.28 : 0.98, chroma: min(source.chroma * 0.6, self.isDark ? 0.09 : 0.02))
    }
}
