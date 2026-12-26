import SwiftUI

struct YouTubePlayerBarPlaybackRateMenu: View {
    @Environment(\.mainWindowScale) private var scale
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    var body: some View {
        PlayerBarIconMenu(
            isSelected: self.youtubePlayer.playbackRate != 1,
            accessibilityID: AccessibilityID.YouTubeContent.playbackSpeedButton,
            accessibilityLabel: String(localized: "Playback speed")
        ) {
            Picker(String(localized: "Playback speed"), selection: self.selection) {
                ForEach(YouTubeVideoOptions.playbackRateOptions, id: \.self) { rate in
                    Text(verbatim: YouTubeVideoOptions.playbackRateDisplayName(rate))
                        .tag(rate)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } icon: {
            Image(systemName: "gauge.with.needle")
                .windowFont(size: 16, weight: .regular)
                .frame(width: self.scale.scaled(16), height: self.scale.scaled(16))
                .foregroundStyle(self.youtubePlayer.playbackRate == 1 ? .artwork(.primary, else: .primary) : .artworkAccent)
        }
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var selection: Binding<Double> {
        Binding(
            get: { self.youtubePlayer.playbackRate },
            set: { self.youtubePlayer.selectPlaybackRate($0) }
        )
    }
}
