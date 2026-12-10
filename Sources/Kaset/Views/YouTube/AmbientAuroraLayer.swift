import SwiftUI

struct AmbientAuroraLayer: View {
    let colors: [Color]
    let size: CGSize
    let time: TimeInterval?
    let intensity: Double

    @Environment(\.colorScheme) private var colorScheme

    private static let layout: [(x: CGFloat, y: CGFloat)] = [
        (0.28, 0.24), (0.74, 0.20), (0.18, 0.58), (0.82, 0.64), (0.50, 0.42),
    ]

    private static let periods: [Double] = [19, 23, 29, 31, 37]
    private static let phases: [Double] = [0.0, 1.7, 3.1, 4.6, 5.9]

    var body: some View {
        let isDark = self.colorScheme == .dark
        let blend: BlendMode = isDark ? .plusLighter : .normal
        let coreOpacity: Double = (isDark ? 0.55 : 0.30) * self.intensity

        ZStack {
            ForEach(Array(self.colors.prefix(Self.layout.count).enumerated()), id: \.offset) { index, color in
                self.spot(index: index, color: color, coreOpacity: coreOpacity)
                    .blendMode(blend)
            }
        }
        .compositingGroup()
        .blur(radius: 46)
        .frame(width: self.size.width, height: self.size.height)
        .clipped()
    }

    private func spot(index: Int, color: Color, coreOpacity: Double) -> some View {
        let spot = Self.layout[index]
        let period = Self.periods[index]
        let phase = Self.phases[index]
        let elapsed = self.time ?? 0
        let driftX = self.time == nil ? 0 : 0.12 * self.size.width * sin(elapsed / period + phase)
        let driftY = self.time == nil ? 0 : 0.10 * self.size.height * cos(elapsed / (period + 6) + phase)
        let diameter = self.size.width

        return RadialGradient(
            colors: [color.opacity(coreOpacity), .clear],
            center: .center,
            startRadius: 0,
            endRadius: diameter * 0.5
        )
        .frame(width: diameter, height: diameter)
        .position(
            x: spot.x * self.size.width + driftX,
            y: spot.y * self.size.height + driftY
        )
    }
}
