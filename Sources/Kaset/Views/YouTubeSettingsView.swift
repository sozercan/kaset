import SwiftUI

struct YouTubeSettingsView: View {
    @State private var settings = SettingsManager.shared

    var body: some View {
        Form {
            self.ambientBackdropSection
            self.playerControlsSection

            Section {
                Toggle(String(localized: "Auto-Advance Shorts"), isOn: self.$settings.autoAdvanceShorts)
                    .help(String(localized: "Move to the next Short when the current one ends."))
            } header: {
                Text(String(localized: "Shorts"))
            }

            self.videoWindowSection
        }
        .formStyle(.grouped)
    }

    private var ambientBackdropSection: some View {
        Section {
            Toggle(String(localized: "Ambient Color Backdrop"), isOn: self.$settings.ambientBackdropEnabled)
                .help(String(localized: "Show a soft color glow, drawn from the video, behind the player"))

            if self.settings.ambientBackdropEnabled {
                Picker(String(localized: "Style"), selection: self.$settings.ambientBackdropStyle) {
                    ForEach(AmbientBackdropStyle.userSelectableCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .help(String(localized: "\"Live\" shifts the colors as the video plays; the others stay constant"))
            }
        } header: {
            Text(String(localized: "Ambient Backdrop"))
        } footer: {
            Text(String(localized: "A soft color glow drawn from the video plays behind the player. Applies to YouTube videos, not Music."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var playerControlsSection: some View {
        Section {
            Toggle(String(localized: "Show Controls on Video"), isOn: self.$settings.showYouTubeControlsOnVideo)
                .help(String(localized: "Place the playback controls on the video instead of in the bar at the bottom of the window"))
        } header: {
            Text(String(localized: "Player Controls"))
        } footer: {
            Text(String(localized: "Controls appear when you move the pointer over the video and fade out while it plays."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var videoWindowSection: some View {
        Section {
            Toggle(String(localized: "Float on Top"), isOn: self.$settings.keepYouTubeVideoOnTop)
                .help(String(localized: "Keep the video above standard windows on this Space."))

            Toggle(String(localized: "Pop Out Video When Navigating Away"), isOn: self.$settings.popOutVideoOnNavigateAway)
                .help(String(localized: "Keep a playing video in a floating window when you leave the page. When off, the video stops instead."))
        } header: {
            Text(String(localized: "Video Window"))
        } footer: {
            Text(String(localized: "When off, navigating back from a playing video stops it instead of opening the floating player. The pop-out and full-view buttons still work."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
