import AVKit
import SwiftUI

struct AirPlayButton: View {
    var size: CGFloat = 16

    @Environment(PlayerService.self) private var playerService
    @State private var anchor = AirPlayPickerAnchor()

    var body: some View {
        if let native = self.playerService.nativeAudio {
            NativeRoutePicker(player: native.engine)
                .frame(width: self.size + 8, height: self.size + 8)
        } else {
            PlayerControlButton(control: .airPlay(self.playerService, anchor: self.anchor), size: self.size)
                .background {
                    AirPlayPickerAnchorView(anchor: self.anchor)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        }
    }
}

private struct NativeRoutePicker: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context _: Context) -> AVRoutePickerView {
        AVRoutePickerView()
    }

    func updateNSView(_ view: AVRoutePickerView, context _: Context) {
        view.player = self.player
    }
}
