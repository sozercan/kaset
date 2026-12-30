import SwiftUI

struct YouTubeVideoWindowContent: View {
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    @State private var settings = SettingsManager.shared
    @State private var isHovering = false
    @State private var isVolumeOverlayPresented = false

    private static let dragStripHeight: CGFloat = 36

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .bottom) {
                YouTubeWatchSurfaceView(attachment: .floating)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if self.showsWindowChrome {
                    YouTubePlayerBar(
                        isDetachedWindow: true,
                        onVolumeOverlayChange: { isPresented in
                            self.isVolumeOverlayPresented = isPresented
                        }
                    )
                    .transition(.opacity)
                }
            }

            WindowDragHandle()
                .frame(maxWidth: .infinity)
                .frame(height: Self.dragStripHeight)
                .overlay(alignment: .top) {
                    if self.showsWindowChrome {
                        Capsule()
                            .fill(.white.opacity(0.35))
                            .frame(width: 36, height: 5)
                            .padding(.top, 7)
                            .transition(.opacity)
                            .allowsHitTesting(false)
                    }
                }
        }
        .background(.black)
        .ignoresSafeArea()
        .environment(\.usesLegacyMacOS15UI, self.settings.useLegacyMacOS15UI)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.18)) {
                self.isHovering = hovering
            }
            YouTubeVideoWindowController.shared.setWindowChromeVisible(
                hovering || self.isVolumeOverlayPresented
            )
        }
        .onChange(of: self.isVolumeOverlayPresented) { _, isPresented in
            YouTubeVideoWindowController.shared.setWindowChromeVisible(
                self.isHovering || isPresented
            )
        }
    }

    private var showsWindowChrome: Bool {
        YouTubeVideoWindowLevelPolicy.shouldShowChrome(
            isWindowHovered: self.isHovering,
            isVolumeOverlayPresented: self.isVolumeOverlayPresented
        )
    }
}
