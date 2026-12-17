import SwiftUI

struct DeepColorTheme: Equatable {
    enum Depth {
        case ambient
        case immersive
    }

    static let surfaceOpacity = 0.7

    struct Motion: Equatable {
        static let calm = Motion(speed: 1.2, frameRate: 12, relief: 0.045)
        static let flowing = Motion(speed: 2, frameRate: 15, relief: 0.065)
        static let lively = Motion(speed: 3.6, frameRate: 24, relief: 0.11)

        let speed: Double
        let frameRate: Float
        let relief: Double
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
    private let contrastLimit: Double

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
        let highlight = palette.accent
        let accent = tones.accent(highlight).readable(on: hardest, ratio: 4.5)
        let support = palette.support(for: highlight)
        let secondary = tones.secondary(depth == .ambient && support.chroma < 0.04 ? highlight : support)

        self.depth = depth
        self.motion = motion
        self.mesh = mesh
        self.base = base
        self.accent = accent
        self.primary = tones.primary(highlight).readable(on: hardest, ratio: 6)
        self.secondary = secondary.readable(on: hardest, ratio: 4.5)
        self.tertiary = tones.tertiary(from: secondary).readable(on: hardest, ratio: 4.5)
        self.surface = surface
        self.textBackgrounds = textBackgrounds
        self.contrastLimit = hardest.luminance
        self.onAccent = tones.onAccent(palette.lead).readable(on: accent, ratio: 4.5)
    }

    func liveMesh(_ frame: ArtworkPalette) -> [OKLabColor] {
        let colors = Self.arrange(frame.swatches.map { $0.color.harmonized(with: frame.lead) })
        let isDark = self.primary.luminance > self.base.luminance
        let scale = isDark ? 1 + self.motion.relief : 1 - self.motion.relief
        func readable(_ color: OKLabColor) -> Bool {
            isDark ? color.luminance <= self.contrastLimit : color.luminance >= self.contrastLimit
        }
        return zip(self.mesh, colors).map { original, sample in
            var lightness = original.lightness
            for _ in 0 ..< 8 {
                let color = sample.toned(lightness: lightness, chroma: min(sample.chroma, 0.155))
                let peak = color.toned(lightness: color.lightness * scale, chroma: color.chroma)
                let surface = peak.mixed(with: self.surface, amount: Self.surfaceOpacity)
                if readable(peak), readable(surface) {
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
        case (.ambient, true): source.toned(lightness: 0.72, chroma: min(source.chroma * 0.65, 0.075))
        case (.immersive, true): source.toned(lightness: 0.78, chroma: min(source.chroma * 0.85, 0.13))
        case (.ambient, false): source.toned(lightness: 0.48, chroma: min(source.chroma * 0.65, 0.075))
        case (.immersive, false): source.toned(lightness: 0.42, chroma: min(source.chroma * 0.8, 0.11))
        }
    }

    func tertiary(from secondary: OKLabColor) -> OKLabColor {
        secondary.toned(lightness: secondary.lightness + (self.isDark ? -0.12 : 0.12), chroma: secondary.chroma * 0.85)
    }

    func onAccent(_ source: OKLabColor) -> OKLabColor {
        source.toned(lightness: self.isDark ? 0.28 : 0.98, chroma: min(source.chroma * 0.6, self.isDark ? 0.09 : 0.02))
    }
}
