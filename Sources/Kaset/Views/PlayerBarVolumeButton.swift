import SwiftUI

struct PlayerBarVolumeButton: View {
    @Environment(PlayerService.self) private var playerService
    @State private var isPresented = false

    var body: some View {
        let volume = self.playerService.volume
        PlayerControlButton(
            control: PlayerControl(
                symbol: PlayerControl.volumeSymbol(volume),
                label: String(localized: "Volume"),
                value: "\(Int(volume * 100))%"
            ) {
                HapticService.toggle()
                withAnimation(AppAnimation.quick) {
                    self.isPresented.toggle()
                }
            },
            size: 15
        )
        .playerBarVolumeOverlay(isPresented: self.$isPresented, symbol: PlayerControl.volumeSymbol(volume)) {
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
    }
}
