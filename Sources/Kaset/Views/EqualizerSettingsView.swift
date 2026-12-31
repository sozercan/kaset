import SwiftUI

struct EqualizerSettingsView: View {
    @Environment(EqualizerService.self) private var service

    private static let range = EQSettings.minGainDB ... EQSettings.maxGainDB
    private static let screenRecordingPaneURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")

    private var settings: EQSettings {
        self.service.settings
    }

    var body: some View {
        Form {
            self.outputSection
            self.bandsSection
            Section {
                LabeledContent(String(localized: "Preamp")) {
                    Text(Self.format(self.settings.preampDB)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Slider(value: Binding(get: { self.settings.preampDB }, set: { self.service.setPreamp($0) }), in: Self.range, step: 0.5)
                    .accessibilityLabel(String(localized: "Preamp"))
                    .accessibilityValue(Self.format(self.settings.preampDB))
                    .disabled(!self.settings.isEnabled)
            } header: {
                Text(String(localized: "Preamp"))
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 420)
        .localizedNavigationTitle("Equalizer")
    }

    private var outputSection: some View {
        Section {
            Toggle("Enable Equalizer", isOn: Binding(get: { self.settings.isEnabled }, set: { self.service.setEnabled($0) }))
                .help(String(localized: "Processes Kaset's audio output through a 6-band equalizer."))
            self.statusRow
            HStack {
                Spacer()
                Button(String(localized: "Reset")) { self.service.reset() }.disabled(!self.settings.isEnabled)
            }
        } header: {
            Text(String(localized: "Output"))
        }
    }

    private var bandsSection: some View {
        Section {
            Picker(String(localized: "Preset"), selection: Binding(get: { self.settings.preset }, set: { self.service.apply(preset: $0) })) {
                ForEach(EQPreset.allCases.filter { $0 != .custom || self.settings.preset == .custom }) { Text($0.displayName).tag($0) }
            }
            .disabled(!self.settings.isEnabled)
            self.bands
                .frame(height: 220)
                .padding(.vertical, 8)
                .disabled(!self.settings.isEnabled)
                .opacity(self.settings.isEnabled ? 1 : 0.45)
                .animation(.easeInOut(duration: 0.2), value: self.settings.isEnabled)
        } header: {
            Text(String(localized: "Bands"))
        }
    }

    private var statusRow: some View {
        let style = StatusStyle(self.service.status)
        return HStack(spacing: 10) {
            Image(systemName: style.icon).foregroundStyle(style.color).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(style.title).font(.subheadline.weight(.medium))
                if let subtitle = style.subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if self.service.status == .permissionNeeded, let url = Self.screenRecordingPaneURL {
                Link(String(localized: "Open Settings"), destination: url).controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }

    private var bands: some View {
        ZStack {
            EQCurveShape(gains: self.settings.bandGainsDB)
                .stroke(
                    LinearGradient(colors: [.accentColor.opacity(0.8), .accentColor.opacity(0.4)], startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                )
                .shadow(color: .accentColor.opacity(0.35), radius: 4, y: 1)
                .drawingGroup()
            HStack(spacing: 0) {
                ForEach(Array(EQBand.defaultBands.enumerated()), id: \.element.id) { index, band in
                    self.slider(for: band, at: index).frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func slider(for band: EQBand, at index: Int) -> some View {
        let gain = self.settings.bandGainsDB[safe: index] ?? 0
        return VStack(spacing: 6) {
            Text(Self.format(gain)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            Slider(value: Binding(get: { gain }, set: { self.service.setGain(forBandAt: index, to: $0) }), in: Self.range, step: 0.5)
                .accessibilityLabel(Text(verbatim: "\(band.displayLabel) \(String(localized: "Hz"))"))
                .accessibilityValue(Self.format(gain))
                .rotationEffect(.degrees(-90))
                .frame(width: 140)
                .fixedSize()
                .frame(width: 36)
            Text(band.displayLabel).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            Text(String(localized: "Hz")).font(.system(size: 9)).foregroundStyle(.tertiary)
        }
    }

    private static func format(_ value: Float) -> String {
        "\(value > 0 ? "+" : "")\(String(format: "%.1f", value)) dB"
    }
}

private struct StatusStyle {
    let icon: String
    let color: Color
    let title: String
    let subtitle: String?

    init(_ status: EqualizerService.Status) {
        switch status {
        case .off:
            (self.icon, self.color, self.title, self.subtitle) = ("power.circle", .secondary, String(localized: "Off"), nil)
        case .active:
            (self.icon, self.color, self.title) = ("checkmark.circle.fill", .green, String(localized: "Active"))
            self.subtitle = String(localized: "Equalizer is processing Kaset's audio output.")
        case .standby:
            (self.icon, self.color, self.title) = ("pause.circle", .accentColor, String(localized: "Waiting for playback"))
            self.subtitle = String(localized: "The equalizer activates as soon as you press play.")
        case .permissionNeeded:
            (self.icon, self.color, self.title) = ("lock.shield", .orange, String(localized: "Permission needed"))
            self.subtitle = String(localized: "Open System Settings → Privacy & Security → Screen & System Audio Recording and enable Kaset, then toggle the equalizer on again.")
        case let .error(message):
            (self.icon, self.color, self.title, self.subtitle) = ("exclamationmark.triangle.fill", .red, String(localized: "Engine error"), message)
        }
    }
}

private struct EQCurveShape: Shape {
    let gains: [Float]

    func path(in rect: CGRect) -> Path {
        let stepX = rect.width / CGFloat(self.gains.count)
        let scaleY = rect.height * 0.85 / CGFloat(EQSettings.maxGainDB - EQSettings.minGainDB)
        let points = self.gains.enumerated().map { CGPoint(x: stepX * (CGFloat($0.offset) + 0.5), y: rect.midY - CGFloat($0.element) * scaleY) }
        var path = Path()
        guard let first = points.first, points.count >= 2 else { return path }
        path.move(to: first)
        for index in 1 ..< points.count {
            let (p0, p1, p2) = (points[max(index - 2, 0)], points[index - 1], points[index])
            let p3 = points[min(index + 1, points.count - 1)]
            path.addCurve(
                to: p2,
                control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            )
        }
        return path
    }
}
