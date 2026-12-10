import SwiftUI

struct AirPlayButton: View {
    var size: CGFloat = 16

    @Environment(PlayerService.self) private var playerService
    @State private var anchor = AirPlayPickerAnchor()

    var body: some View {
        PlayerControlButton(control: .airPlay(self.playerService, anchor: self.anchor), size: self.size)
            .background {
                AirPlayPickerAnchorView(anchor: self.anchor)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}
