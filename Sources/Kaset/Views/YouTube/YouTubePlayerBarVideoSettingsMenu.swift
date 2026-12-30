import SwiftUI

struct YouTubePlayerBarVideoSettingsMenu: View {
    @Environment(\.mainWindowScale) private var scale
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    var body: some View {
        let media = self.youtubePlayer.options.media

        PlayerBarIconMenu(
            accessibilityID: AccessibilityID.YouTubeContent.qualityButton,
            accessibilityLabel: String(localized: "Video settings")
        ) {
            if media.audioTracks.count > 1 {
                Picker(String(localized: "Audio track"), selection: self.audioTrackSelection) {
                    ForEach(media.audioTracks) { track in
                        Text(track.displayName).tag(track.id)
                    }
                }
                .pickerStyle(.menu)
                .disabled(self.youtubePlayer.isShowingAd)
                .accessibilityIdentifier(AccessibilityID.YouTubeContent.audioTrackMenu)
            }

            if !media.qualityLevels.isEmpty {
                Picker(String(localized: "Video quality"), selection: self.qualitySelection) {
                    ForEach(media.qualityLevels, id: \.self) { level in
                        Text(YouTubeQuality.displayName(for: level))
                            .tag(level)
                    }
                }
                .pickerStyle(.inline)
            }
        } icon: {
            Image(systemName: "gearshape")
                .windowFont(size: 16, weight: .regular)
                .frame(width: self.scale.scaled(16), height: self.scale.scaled(16))
                .foregroundStyle(.artworkPrimary)
        }
        .disabled(media.qualityLevels.isEmpty && media.audioTracks.count < 2)
    }

    private var audioTrackSelection: Binding<String> {
        Binding(
            get: { self.youtubePlayer.options.media.activeAudioTrackID ?? "" },
            set: { self.youtubePlayer.selectAudioTrack(id: $0) }
        )
    }

    private var qualitySelection: Binding<String> {
        Binding(
            get: { self.youtubePlayer.options.userPinnedQuality ?? "auto" },
            set: { self.youtubePlayer.options.selectQuality($0) }
        )
    }
}
