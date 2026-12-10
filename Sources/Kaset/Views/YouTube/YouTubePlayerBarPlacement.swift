import SwiftUI

extension View {
    func youtubePlayerBarInset(isHidden: Bool = false) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if !isHidden {
                YouTubePlayerBar(isDetachedWindow: false)
            }
        }
    }

    func youtubePagePlayerBarInset(keepsBar: Bool = false) -> some View {
        self.modifier(YouTubePagePlayerBarInsetModifier(keepsBar: keepsBar))
    }

    func youtubeInlineVideoControls(isEnabled: Bool) -> some View {
        self.modifier(YouTubeInlineVideoControlsModifier(isEnabled: isEnabled))
    }
}

private struct YouTubePagePlayerBarInsetModifier: ViewModifier {
    let keepsBar: Bool

    @State private var settings = SettingsManager.shared

    func body(content: Content) -> some View {
        content.youtubePlayerBarInset(
            isHidden: !self.keepsBar && self.settings.showYouTubeControlsOnVideo
        )
    }
}
