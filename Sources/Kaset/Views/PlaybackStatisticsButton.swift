import SwiftUI

struct PlaybackStatisticsButton: View {
    var compact = false

    @Environment(PlayerService.self) private var player
    @State private var isPresented = false

    var body: some View {
        if SettingsManager.shared.nativeAudioEnabled, self.player.binding.load != nil {
            let audio = self.player.nativeAudio
            let label = audio?.statistics.stream?.format ?? (audio == nil ? "WebKit" : "AVFoundation")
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
                        .background(.quaternary, in: .capsule)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Playback Details"))
            .accessibilityValue(Text(verbatim: label))
            .help(String(localized: "Playback Details") + " · \(label)")
            .popover(isPresented: self.$isPresented) {
                PlaybackDetails()
            }
        }
    }
}

struct PlaybackDetails: View {
    @Environment(PlayerService.self) private var player

    var body: some View {
        let statistics = self.player.nativeAudio?.statistics
        VStack(alignment: .leading, spacing: 10) {
            Text("Playback Details", bundle: AppLocalization.bundle).font(.headline)
            LabeledContent(String(localized: "Playback engine")) {
                Text(verbatim: statistics == nil ? "WebKit" : "AVFoundation")
            }
            if let statistics {
                if let stream = statistics.stream {
                    LabeledContent(String(localized: "Audio")) { Text(verbatim: stream.format) }
                    LabeledContent(String(localized: "Source")) {
                        if stream.source == .guest {
                            Text("Guest request", bundle: AppLocalization.bundle)
                        } else {
                            Text("Account request", bundle: AppLocalization.bundle)
                        }
                    }
                } else {
                    LabeledContent(String(localized: "Audio")) { Text("Loading…", bundle: AppLocalization.bundle) }
                }
                LabeledContent(String(localized: "Playback Audio Quality")) { Text(SettingsManager.shared.playbackAudioQuality.displayName) }
                self.nextTrack(statistics)
            } else {
                LabeledContent(String(localized: "Why WebKit?")) { Text(self.reason, bundle: AppLocalization.bundle) }
            }
        }
        .multilineTextAlignment(.trailing)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 320)
    }

    @ViewBuilder
    private func nextTrack(_ statistics: NativePlaybackStatistics) -> some View {
        if let next = statistics.next, let transition = statistics.transition {
            Divider()
            LabeledContent(String(localized: "Next track")) {
                switch next {
                case .loading: Text("Loading…", bundle: AppLocalization.bundle)
                case .queued: Text("Queued", bundle: AppLocalization.bundle)
                case .ready: Text("Ready", bundle: AppLocalization.bundle)
                case .unavailable: Text("Unavailable", bundle: AppLocalization.bundle)
                }
            }
            if next != .unavailable {
                LabeledContent(String(localized: "Track Transitions")) {
                    switch transition.style {
                    case .gapless: Text("Gapless", bundle: AppLocalization.bundle)
                    case .linear: Text("Linear Crossfade", bundle: AppLocalization.bundle)
                    case .smooth: Text("Smooth Crossfade", bundle: AppLocalization.bundle)
                    }
                }
            }
        }
    }

    private var reason: LocalizedStringKey {
        switch self.player.binding.load?.webReason ?? self.player.requiredWebPlayback {
        case .video: "Video"
        case .podcast: "Podcast"
        case .airPlay: "AirPlay"
        case .ad: "Advertisement"
        case .live: "Live stream"
        case .preferences, nil: EqualizerService.shared.settings.isEnabled ? "Equalizer" : "Playback settings"
        case .recovery: "Playback recovery"
        case .signInRequired: "Sign-in required"
        case .denied: "Stream request denied"
        case .noAAC: "No compatible AAC stream"
        case .playerScript: "Player script failed"
        case .unavailable: "Stream unavailable"
        case .network: "Network error"
        case .stalled: "Playback stalled"
        case .seek: "Seek failed"
        case .playback: "Engine error"
        }
    }
}

extension NativeAudioStream.Info {
    var format: String {
        let kbps = (Double(self.bitrate) / 1000).rounded().formatted()
        return "AAC · \(kbps) kbps"
    }
}
