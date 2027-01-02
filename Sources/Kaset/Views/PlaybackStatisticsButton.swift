import MusicStream
import SwiftUI

struct PlaybackStatisticsButton: View {
    var compact = false

    @Environment(PlayerService.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.deepColorTheme) private var theme
    @State private var isPresented = false

    var body: some View {
        if self.player.binding.load != nil {
            let audio = self.player.nativeAudio
            let label = audio?.stream?.format ?? (audio == nil ? "WebKit" : "AVFoundation")
            Button {
                self.isPresented.toggle()
            } label: {
                if self.compact {
                    Image(systemName: audio == nil ? "globe" : "waveform")
                        .font(.system(size: 13))
                        .playerBarIconChrome(isSelected: self.isPresented)
                } else {
                    Text(verbatim: label)
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .deepColorText()
                        .background(self.theme == nil ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.artwork(.surface, else: .clear)), in: .capsule)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Playback Details"))
            .accessibilityValue(Text(verbatim: label))
            .help(String(localized: "Playback Details") + " · \(label)")
            .popover(isPresented: self.$isPresented) {
                PlaybackDetails()
                    .withoutDeepColor()
                    .preferredColorScheme(self.colorScheme)
            }
        }
    }
}

struct PlaybackDetails: View {
    @Environment(PlayerService.self) private var player

    var body: some View {
        let audio = self.player.nativeAudio
        VStack(alignment: .leading, spacing: 10) {
            Text("Playback Details", bundle: AppLocalization.bundle).font(.headline)
            self.row("Playback engine", audio == nil ? "WebKit" : "AVFoundation")
            if let audio {
                self.row("Audio", audio.stream?.format ?? String(localized: "Loading…"))
                self.row("Playback Audio Quality", SettingsManager.shared.playbackAudioQuality.displayName)
                if let next = audio.next {
                    Divider()
                    self.row("Next track", String(localized: .init(next.status.rawValue)))
                    if next.status != .unavailable {
                        self.row("Track Transitions", String(localized: next.transition.style.label))
                    }
                }
            } else {
                self.row("Why WebKit?", String(localized: .init(self.reason)))
            }
        }
        .multilineTextAlignment(.trailing)
        .foregroundStyle(
            Color(nsColor: .labelColor),
            Color(nsColor: .secondaryLabelColor),
            Color(nsColor: .tertiaryLabelColor)
        )
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 320)
    }

    private var reason: String {
        let reason = self.player.binding.load?.webReason ?? self.player.requiredWebPlayback ?? .preferences
        return reason == .preferences && EqualizerService.shared.settings.isEnabled ? "Equalizer" : reason.rawValue
    }

    private func row(_ title: String.LocalizationValue, _ value: String) -> some View {
        LabeledContent(String(localized: title)) { Text(verbatim: value) }
    }
}

extension NativeAudioStream {
    var format: String {
        "AAC · \((Double(self.bitrate) / 1000).rounded().formatted()) kbps"
    }
}
