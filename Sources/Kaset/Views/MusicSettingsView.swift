import SwiftUI

struct MusicSettingsView: View {
    @State private var settings = SettingsManager.shared
    @State private var downloadManager = DownloadManager.shared
    @State private var confirmClearDownloads = false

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
            Section(String(localized: "Audio")) {
                Picker(String(localized: "Playback Audio Quality"), selection: self.$settings.playbackAudioQuality) {
                    ForEach(SettingsManager.PlaybackAudioQuality.allCases) { Text($0.displayName).tag($0) }
                }
                .help(String(localized: "Choose the preferred audio quality for YouTube Music playback"))
                Toggle(String(localized: "AutoMix"), isOn: self.$settings.autoMixEnabled)
                    .help(String(localized: "Smoothly crossfade between tracks in your queue"))
                if self.settings.autoMixEnabled {
                    LabeledContent(String(localized: "Crossfade Duration")) {
                        HStack(spacing: 8) {
                            Slider(value: self.$settings.autoMixDuration, in: 2 ... 12, step: 1)
                                .frame(width: 140)
                            Text("\(Int(self.settings.autoMixDuration))s")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .trailing)
                        }
                    }
                }
            }
            Section(String(localized: "Lyrics")) {
                Toggle("Enable Synced Lyrics", isOn: self.$settings.syncedLyricsEnabled)
                    .help(String(localized: "Fetch and display real-time synced lyrics when available"))
                Toggle("Romanize Lyrics", isOn: self.$settings.romanizationEnabled)
                    .help(String(localized: "Show romanized text (romaji, pinyin, etc.) below non-Latin lyrics"))
            }
            self.downloadsSection
        }
        .formStyle(.grouped)
        .frame(minWidth: 400, minHeight: 300)
        .localizedNavigationTitle("Music")
        .alert(String(localized: "Remove All Downloads?"), isPresented: self.$confirmClearDownloads) {
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Remove All"), role: .destructive) {
                self.downloadManager.removeAllDownloads()
            }
        } message: {
            Text(String(localized: "This will delete all downloaded audio files from your Mac. You can re-download them anytime."))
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

    private var downloadsSection: some View {
        Section(String(localized: "Offline Downloads")) {
            LabeledContent(String(localized: "Downloaded Music")) {
                let count = self.downloadManager.downloadedTracks.count
                let trackLabel = count == 1 ? String(localized: "1 song") : String(localized: "\(count) songs")
                Text("\(trackLabel) • \(self.downloadManager.formattedTotalStorage)")
                    .foregroundStyle(.secondary)
            }
            Button(String(localized: "Remove All Downloads"), role: .destructive) {
                self.confirmClearDownloads = true
            }
            .disabled(self.downloadManager.downloadedTracks.isEmpty)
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
