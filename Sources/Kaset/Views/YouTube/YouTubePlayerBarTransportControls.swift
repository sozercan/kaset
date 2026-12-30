import SwiftUI

struct YouTubePlayerBarTransportControls: View {
    let hiddenControls: Set<YouTubePlayerBarControl>
    let isLive: Bool
    let canSeek: Bool
    let playerNamespace: Namespace.ID
    @Binding var showsVolumeOverlay: Bool

    @Environment(\.mainWindowScale) private var scale
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    var body: some View {
        HStack(spacing: self.scale.scaled(6)) {
            if !self.isLive, !self.hiddenControls.contains(.seekBackward) {
                self.seekButton(isForward: false)
            }

            PlayerBarIconButton(
                action: {
                    HapticService.playback()
                    self.youtubePlayer.playPause()
                },
                accessibilityID: AccessibilityID.YouTubeContent.watchPlayPause,
                accessibilityLabel: self.youtubePlayer.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                icon: {
                    Image(systemName: self.youtubePlayer.isPlaying ? "pause.fill" : "play.fill")
                        .windowFont(size: 20, weight: .regular)
                        .frame(width: self.scale.scaled(12), height: self.scale.scaled(20))
                        .foregroundStyle(.artworkPrimary)
                        .contentTransition(.symbolEffect(.replace))
                }
            )
            .compatGlassID("youtubePlayPause", in: self.playerNamespace)
            .disabled(self.youtubePlayer.currentVideo == nil)

            if !self.isLive, !self.hiddenControls.contains(.seekForward) {
                self.seekButton(isForward: true)
            }

            if !self.hiddenControls.contains(.volume) {
                YouTubePlayerBarVolumeButton(showsOverlay: self.$showsVolumeOverlay)
            }
        }
    }

    private func seekButton(isForward: Bool) -> some View {
        PlayerBarIconButton(
            action: {
                HapticService.playback()
                if isForward {
                    self.youtubePlayer.seekForward()
                } else {
                    self.youtubePlayer.seekBackward()
                }
            },
            accessibilityLabel: isForward ? String(localized: "Forward 30 seconds") : String(localized: "Back 30 seconds"),
            icon: {
                Image(systemName: isForward ? "goforward.30" : "gobackward.30")
                    .windowFont(size: 16, weight: .regular)
                    .frame(width: self.scale.scaled(16), height: self.scale.scaled(16))
                    .foregroundStyle(.artworkPrimary)
            }
        )
        .disabled(!self.canSeek)
    }
}
