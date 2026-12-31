import SwiftUI

struct PlayerBarVolumeButton: View {
    @Environment(PlayerService.self) private var playerService
    @Environment(\.colorScheme) private var colorScheme
    @State private var isPresented = false

    var body: some View {
        let volume = self.playerService.volume
        PlayerControlButton(
            control: PlayerControl(
                symbol: PlayerControl.volumeSymbol(volume),
                label: String(localized: "Volume"),
                value: "\(Int((volume * 100).rounded()))%"
            ) {
                HapticService.toggle()
                withAnimation(AppAnimation.quick) {
                    self.isPresented.toggle()
                }
            },
            size: 15
        )
        .playerBarVolumeOverlay(isPresented: self.$isPresented) {
            self.overlay
        }
    }

    private var overlay: some View {
        let isDark = self.colorScheme == .dark
        return CompatGlassContainer(spacing: 0) {
            VStack(spacing: 10) {
                Image(systemName: PlayerControl.volumeSymbol(self.playerService.volume))
                    .font(.system(size: 15))
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.artworkPrimary)
                PlayerBarVerticalSlider(
                    value: Binding(
                        get: { self.playerService.volume },
                        set: { self.playerService.setVolumeImmediately($0) }
                    ),
                    accessibilityIdentifier: AccessibilityID.PlayerBar.volumeSlider,
                    accessibilityLabel: String(localized: "Volume"),
                    onValueChanged: { oldValue, newValue in
                        if (oldValue > 0 && newValue == 0) || (oldValue < 1 && newValue == 1) {
                            HapticService.sliderBoundary()
                        }
                    }
                )
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 16)
            .frame(width: 46, height: 168)
            .background(isDark ? .black.opacity(0.22) : .white.opacity(0.72), in: .capsule)
            .compatGlass(interactive: true, tint: isDark ? .white.opacity(0.10) : .black.opacity(0.06), in: .capsule)
            .shadow(color: .black.opacity(isDark ? 0.36 : 0.18), radius: 14, y: 5)
        }
    }
}
