import SwiftUI

struct PlayerBarProgressTrack: View {
    let width: CGFloat
    let fraction: Double
    let segments: [PlayerBarProgressSegment]
    let prominentSegmentID: String?
    let isActive: Bool
    let isLoading: Bool

    @Environment(\.mainWindowScale) private var scale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.deepColorTheme) private var theme

    var body: some View {
        ZStack(alignment: .topLeading) {
            if self.segments.isEmpty {
                Capsule().fill(self.trackColor)
                    .frame(height: self.scale.scaled(PlayerBarProgressLane.trackThickness))
                UnevenRoundedRectangle(topLeadingRadius: 999, bottomLeadingRadius: 999)
                    .fill(self.fillColor)
                    .frame(width: self.width * CGFloat(self.fraction), height: self.scale.scaled(PlayerBarProgressLane.trackThickness))
            } else {
                ForEach(self.segments) { segment in
                    self.segmentView(segment)
                }
            }

            if self.isLoading {
                PlayerBarLoadingShimmer(width: self.width)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: self.isActive)
        .animation(.easeInOut(duration: 0.18), value: self.isLoading)
    }

    private var currentSegmentID: String? {
        self.segments.segment(at: self.fraction)?.id
    }

    private func segmentView(_ segment: PlayerBarProgressSegment) -> some View {
        let frame = segment.frame(trackWidth: self.width, gap: self.scale.scaled(PlayerBarProgressLane.segmentGap))
        let segmentWidth = frame.upperBound - frame.lowerBound
        let isProminent = segment.id == self.currentSegmentID || segment.id == self.prominentSegmentID
        let prominentColor: Color = self.colorScheme == .dark ? .white.opacity(0.34) : .black.opacity(0.30)
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(isProminent ? prominentColor : self.trackColor)
                .frame(width: segmentWidth)
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(self.fillColor)
                .frame(width: segmentWidth * segment.playedFraction(at: self.fraction))
        }
        .frame(width: segmentWidth, height: self.scale.scaled(PlayerBarProgressLane.trackThickness), alignment: .leading)
        .scaleEffect(y: isProminent ? 2 : 1, anchor: .center)
        .offset(x: frame.lowerBound)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isProminent)
    }

    private var trackColor: Color {
        let opacity = self.isActive ? 0.28 : 0.18
        if let theme {
            return theme.accent.color.opacity(opacity)
        }
        return self.colorScheme == .dark ? .white.opacity(opacity) : .black.opacity(opacity)
    }

    private var fillColor: Color {
        guard self.isLoading else { return self.theme?.accent.color ?? PackageResourceLookup.brandAccent }
        return self.colorScheme == .dark ? .white.opacity(0.42) : .black.opacity(0.30)
    }
}

private struct PlayerBarLoadingShimmer: View {
    let width: CGFloat

    @Environment(\.mainWindowScale) private var scale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAnimating = false

    var body: some View {
        let band = max(42, self.width * 0.34)
        let color: Color = self.colorScheme == .dark ? .white : .black
        let start = self.reduceMotion ? (self.width - band) / 2 : -band * 1.25
        let end = self.reduceMotion ? start : self.width + band * 0.25
        LinearGradient(
            colors: [.clear, color.opacity(self.reduceMotion ? 0.28 : 0.08), color.opacity(self.reduceMotion ? 0.42 : 0.40), color.opacity(self.reduceMotion ? 0.28 : 0.08), .clear],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(width: band, height: self.scale.scaled(PlayerBarProgressLane.trackThickness))
        .offset(x: self.isAnimating ? end : start)
        .frame(width: self.width, alignment: .leading)
        .clipShape(.capsule)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !self.reduceMotion else { return }
            withAnimation(.linear(duration: 1.05).repeatForever(autoreverses: false)) {
                self.isAnimating = true
            }
        }
    }
}

struct PlayerBarSegmentTooltip: View {
    let segment: PlayerBarProgressSegment
    let maxWidth: CGFloat

    @Environment(\.mainWindowScale) private var scale
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(self.segment.title)
                .windowFont(size: 12, weight: .semibold)
            if let subtitle = self.segment.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .windowFont(size: 11)
                    .foregroundStyle(.artworkSecondary)
            }
            Text(self.segment.detailText)
                .windowFont(size: 10)
                .foregroundStyle(.artworkTertiary)
                .monospacedDigit()
        }
        .lineLimit(1)
        .frame(maxWidth: self.maxWidth, alignment: .leading)
        .fixedSize()
        .padding(.horizontal, self.scale.scaled(11))
        .padding(.vertical, self.scale.scaled(7))
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(.primary.opacity(self.colorScheme == .dark ? 0.16 : 0.10), lineWidth: 0.6)
                }
                .shadow(color: .black.opacity(self.colorScheme == .dark ? 0.5 : 0.22), radius: 10, y: 4)
        }
    }
}
