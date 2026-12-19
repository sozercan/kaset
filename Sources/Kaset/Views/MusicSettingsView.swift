import SwiftUI

struct MusicSettingsView: View {
    @Environment(PlayerService.self) private var player
    @State private var settings = SettingsManager.shared

    var body: some View {
        Form {
            Section(String(localized: "Now Playing")) {
                Toggle("Show Now Playing Notifications", isOn: self.$settings.showNowPlayingNotifications)
                    .help(String(localized: "Show a notification when a new track starts playing"))
                Picker(String(localized: "Now Playing Controls"), selection: self.$settings.mediaControlStyle) {
                    ForEach(SettingsManager.MediaControlStyle.allCases) { Text($0.displayName).tag($0) }
                }
                .help(String(localized: "Choose which buttons appear in the Now Playing widget in Control Center"))
                Toggle(String(localized: "Keep Mini Player on Top"), isOn: self.$settings.keepMiniPlayerOnTop)
                    .help(String(localized: "Keep the mini player visible above other windows"))
                Toggle("Remember Shuffle & Repeat", isOn: self.$settings.rememberPlaybackSettings)
                    .help(String(localized: "Save shuffle and repeat settings across app restarts"))
            }
            self.smartShuffleSection
            self.audioSection
            Section(String(localized: "Lyrics")) {
                Toggle("Enable Synced Lyrics", isOn: self.$settings.syncedLyricsEnabled)
                    .help(String(localized: "Fetch and display real-time synced lyrics when available"))
                Toggle("Romanize Lyrics", isOn: self.$settings.romanizationEnabled)
                    .help(String(localized: "Show romanized text (romaji, pinyin, etc.) below non-Latin lyrics"))
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 400, minHeight: 300)
        .localizedNavigationTitle("Music")
    }

    private var audioSection: some View {
        Section(String(localized: "Audio")) {
            self.nativeAudio
            if self.settings.nativeAudioEnabled {
                if self.player.binding.load != nil {
                    LabeledContent(String(localized: "Playback Details")) { PlaybackStatisticsButton() }
                }
                self.trackTransitions
            }
            Picker(String(localized: "Playback Audio Quality"), selection: self.$settings.playbackAudioQuality) {
                ForEach(SettingsManager.PlaybackAudioQuality.allCases) { Text($0.displayName).tag($0) }
            }
            .help(String(localized: "Choose the preferred audio quality for YouTube Music playback"))
        }
    }

    private var nativeAudio: some View {
        Toggle(isOn: self.$settings.nativeAudioEnabled) {
            Text("Native Audio (Experimental)", bundle: AppLocalization.bundle)
            Text("Uses your account when YouTube requires sign-in for AAC playback. The equalizer and unsupported tracks use WebKit.", bundle: AppLocalization.bundle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var trackTransitions: some View {
        Picker(String(localized: "Track Transitions"), selection: self.$settings.transitionStyle) {
            Text("Gapless", bundle: AppLocalization.bundle).tag(NativeTrackTransition.Style.gapless)
            Text("Linear Crossfade", bundle: AppLocalization.bundle).tag(NativeTrackTransition.Style.linear)
            Text("Smooth Crossfade", bundle: AppLocalization.bundle).tag(NativeTrackTransition.Style.smooth)
        }
        if self.settings.transitionStyle != .gapless {
            let seconds = Binding<Double>(
                get: { Double(self.settings.crossfadeSeconds) },
                set: { self.settings.crossfadeSeconds = Int($0.rounded()) }
            )
            let range = NativeTrackTransition.secondsRange
            let duration = Duration.seconds(self.settings.crossfadeSeconds).formatted(.units(allowed: [.seconds], width: .abbreviated))
            HStack {
                Slider(value: seconds, in: Double(range.lowerBound) ... Double(range.upperBound), step: 1) {
                    Text("Crossfade Duration", bundle: AppLocalization.bundle)
                }
                .accessibilityValue(duration)
                Text(verbatim: duration)
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
        }
    }

    private var smartShuffleSection: some View {
        Section(String(localized: "Smart Shuffle")) {
            Toggle("Enable Smart Shuffle", isOn: self.$settings.smartShuffleEnabled)
                .help(String(localized: "Adds a third 'smart' state to the shuffle button that interleaves recommended tracks into your queue"))
            if self.settings.smartShuffleEnabled {
                self.numberField("Insert a suggestion every", unit: "songs", value: self.$settings.smartShuffleSuggestEveryN)
                    .help(String(localized: "How far apart suggestions are placed (every N of your playlist's songs)"))
                self.numberField("Suggestions per insertion", unit: nil, value: self.$settings.smartShuffleBurst)
                    .help(String(localized: "How many recommended tracks to drop in at each insertion point"))
                self.numberField("Keep suggestions queued ahead", unit: "tracks", value: self.$settings.smartShuffleSuggestionsAhead)
                    .help(String(localized: "How many recommendations to keep ready ahead of the current track"))
            }
        }
    }

    private func numberField(_ label: LocalizedStringKey, unit: LocalizedStringKey?, value: Binding<Int>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("", value: value, format: .number)
                .labelsHidden()
                .frame(width: 48)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(Text(label))
            if let unit {
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }
}
