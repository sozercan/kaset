import SwiftUI

struct YouTubePlayerBarCaptionsMenu: View {
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    var body: some View {
        let isActive = self.youtubePlayer.options.media.activeCaptionLanguageCode != nil

        PlayerBarIconMenu(
            isSelected: isActive,
            accessibilityID: AccessibilityID.YouTubeContent.captionsButton,
            accessibilityLabel: String(localized: "Closed captions")
        ) {
            Picker(String(localized: "Closed captions"), selection: self.selection) {
                Text("Off", comment: "Captions off menu item")
                    .tag(String?.none)
                ForEach(self.youtubePlayer.options.media.captionTracks) { track in
                    Text(track.displayName)
                        .tag(String?.some(track.languageCode))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } icon: {
            Image(systemName: isActive ? "captions.bubble.fill" : "captions.bubble")
                .font(.system(size: 16, weight: .regular))
                .frame(width: 16, height: 16)
                .foregroundStyle(isActive ? .artworkAccent : .artwork(.primary, else: .primary))
        }
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var selection: Binding<String?> {
        Binding(
            get: { self.youtubePlayer.options.media.activeCaptionLanguageCode },
            set: { self.youtubePlayer.options.selectCaptionTrack(languageCode: $0) }
        )
    }
}
