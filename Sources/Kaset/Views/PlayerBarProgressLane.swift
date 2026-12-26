import SwiftUI

struct PlayerBarProgressLane: View {
    @Binding var scrub: SeekScrub
    let progress: TimeInterval
    let duration: TimeInterval
    let identity: String
    var markers: [PlayerBarProgressMarker] = []
    var segments: [PlayerBarProgressSegment] = []
    let isLive: Bool
    let canSeek: Bool
    let isLoading: Bool
    let controlsWidth: CGFloat
    var onMarkerPreviewChange: ((PlayerBarProgressMarker?) -> Void)?
    let onSeek: (TimeInterval) -> Void

    @Environment(\.mainWindowScale) private var scale
    @Environment(\.colorScheme) private var colorScheme
    @State private var hoverFraction: Double?
    @State private var tooltipSize: CGSize = .zero

    static let segmentGap: CGFloat = 3
    static let trackThickness: CGFloat = 4
    private static let hitOutset: CGFloat = 8

    var body: some View {
        if self.isLive {
            self.liveIndicator
        } else {
            ViewThatFits(in: .horizontal) {
                VStack(spacing: self.scale.scaled(6)) {
                    self.timestamps
                    self.seekTrack.frame(height: self.scale.scaled(12))
                }

                HStack(spacing: self.scale.scaled(8)) {
                    Text(self.duration.playbackClock).hidden().overlay(alignment: .leading) { Text(self.elapsedText) }
                    self.seekTrack.frame(height: self.scale.scaled(Self.trackThickness))
                    Text("-\(self.duration.playbackClock)").hidden().overlay(alignment: .trailing) { Text(self.remainingText) }
                }
                .frame(height: self.scale.scaled(12))
                .padding(.top, self.scale.scaled(10))
            }
            .windowFont(size: 11)
            .monospacedDigit()
            .foregroundStyle(.artworkSecondary)
            .lineLimit(1)
            .frame(height: self.scale.scaled(30))
            .accessibilityElement()
            .accessibilityLabel(String(localized: "Playback position"))
            .accessibilityValue(self.accessibilityValue)
            .accessibilityAdjustableAction { direction in
                self.nudge(by: direction == .increment ? 0.02 : -0.02)
            }
            .seekScrubbing(self.$scrub, progress: self.progress, identity: self.identity, canSeek: self.canSeek)
        }
    }

    private var timestamps: some View {
        HStack(spacing: self.scale.scaled(8)) {
            Text(self.elapsedText)
            Spacer(minLength: self.controlsWidth)
            Text(self.remainingText)
        }
        .frame(height: self.scale.scaled(12))
        .allowsHitTesting(false)
    }

    private var seekTrack: some View {
        GeometryReader { proxy in
            self.track(width: proxy.size.width)
        }
    }

    private var liveIndicator: some View {
        VStack(alignment: .leading, spacing: self.scale.scaled(6)) {
            HStack(spacing: self.scale.scaled(4)) {
                Circle().fill(.red).frame(width: self.scale.scaled(5), height: self.scale.scaled(5))
                Text("LIVE").windowFont(size: 11).lineLimit(1)
            }
            .frame(height: self.scale.scaled(12))

            Capsule()
                .fill(.artworkAccent)
                .frame(height: self.scale.scaled(Self.trackThickness))
                .frame(height: self.scale.scaled(12), alignment: .top)
        }
        .frame(height: self.scale.scaled(30))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Live stream"))
    }

    private var fraction: Double {
        self.scrub.fraction(progress: self.progress, duration: self.duration)
    }

    private var elapsedText: String {
        self.scrub.time(progress: self.progress, duration: self.duration).playbackClock
    }

    private var remainingText: String {
        "-\((self.duration - self.scrub.time(progress: self.progress, duration: self.duration)).playbackClock)"
    }

    private var isScrubbing: Bool {
        if case .scrubbing = self.scrub {
            return true
        }
        return false
    }

    private var pointerFraction: Double? {
        if case let .scrubbing(fraction) = self.scrub {
            return fraction
        }
        return self.hoverFraction
    }

    private func previewMarker(width: CGFloat) -> PlayerBarProgressMarker? {
        guard let fraction = self.pointerFraction, width > 0 else { return nil }
        let threshold = max(0.006, min(0.025, 14 / Double(width)))
        return self.markers
            .min { abs($0.fraction - fraction) < abs($1.fraction - fraction) }
            .flatMap { abs($0.fraction - fraction) <= threshold ? $0 : nil }
    }

    private var hoveredSegment: PlayerBarProgressSegment? {
        self.isLoading ? nil : self.pointerFraction.flatMap(self.segments.segment(at:))
    }

    private var accessibilityValue: String {
        let value = "\(self.elapsedText), \(self.remainingText)"
        guard let segment = self.segments.segment(at: self.fraction) else { return value }
        return "\(value). \(String(localized: "Now Playing")): \(segment.accessibilityDescription)"
    }

    private func track(width: CGFloat) -> some View {
        let isActive = self.hoverFraction != nil || self.isScrubbing
        let thumb = self.scale.scaled(self.isScrubbing ? 14 : (self.hoverFraction != nil ? 12 : 10))
        let fillWidth = width * CGFloat(self.fraction)
        return ZStack(alignment: .topLeading) {
            PlayerBarProgressTrack(
                width: width,
                fraction: self.fraction,
                segments: self.segments,
                prominentSegmentID: self.hoveredSegment?.id,
                isActive: isActive && !self.isLoading,
                isLoading: self.isLoading
            )

            Circle()
                .fill(self.isLoading ? AnyShapeStyle(Color(.sRGB, white: self.colorScheme == .dark ? 0.70 : 0.55)) : AnyShapeStyle(.artworkAccent))
                .frame(width: thumb, height: thumb)
                .offset(x: min(max(0, fillWidth - thumb / 2), max(0, width - thumb)), y: self.scale.scaled(Self.trackThickness) / 2 - thumb / 2)
                .opacity(self.canSeek ? 1 : 0)

            if let segment = self.hoveredSegment {
                self.tooltip(segment, width: width)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: thumb)
        .animation(.easeOut(duration: 0.14), value: self.hoveredSegment)
        .padding(Self.hitOutset)
        .contentShape(.rect)
        .gesture(self.dragGesture(width: width))
        .onContinuousHover { phase in
            guard case let .active(location) = phase, width > 0 else {
                self.hoverFraction = nil
                return
            }
            self.hoverFraction = min(max(0, (location.x - Self.hitOutset) / width), 1)
        }
        .padding(-Self.hitOutset)
        .onChange(of: self.previewMarker(width: width)) { _, marker in
            self.onMarkerPreviewChange?(marker)
        }
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard self.canSeek, width > 0 else { return }
                self.scrub = .scrubbing(to: (value.location.x - Self.hitOutset) / width)
            }
            .onEnded { _ in
                guard self.canSeek else { return }
                if let marker = self.previewMarker(width: width) {
                    self.scrub = .scrubbing(to: marker.fraction)
                }
                self.commit()
            }
    }

    private func tooltip(_ segment: PlayerBarProgressSegment, width: CGFloat) -> some View {
        let center = CGFloat((segment.start + segment.end) / 2) * width
        return PlayerBarSegmentTooltip(segment: segment, maxWidth: max(0, width - self.scale.scaled(22)))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { self.tooltipSize = $0 }
            .offset(
                x: min(max(0, center - self.tooltipSize.width / 2), max(0, width - self.tooltipSize.width)),
                y: -(self.tooltipSize.height + 10)
            )
            .allowsHitTesting(false)
            .transition(.opacity.combined(with: .offset(y: 4)))
    }

    private func nudge(by delta: Double) {
        guard self.canSeek else { return }
        self.scrub = .scrubbing(to: self.fraction + delta)
        self.commit()
    }

    private func commit() {
        if let target = self.scrub.commit(duration: self.duration) {
            self.onSeek(target)
        }
    }
}
