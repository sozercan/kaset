import SwiftUI

struct VideoPlayerWindow: View {
    @Environment(PlayerService.self) private var playerService

    var body: some View {
        VideoWebViewContainer(videoId: self.playerService.pendingPlayVideoId)
            .background(.black)
            .accessibilityIdentifier(AccessibilityID.VideoWindow.container)
    }
}

#Preview {
    VideoPlayerWindow()
        .environment(PlayerService())
        .environment(WebKitManager.shared)
        .environment(AuthService())
        .frame(width: 480, height: 270)
}
