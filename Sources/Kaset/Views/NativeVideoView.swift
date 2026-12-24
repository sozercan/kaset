import AVFoundation
import SwiftUI

struct NativeVideoView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context _: Context) -> NativeVideoLayerView {
        NativeVideoLayerView()
    }

    func updateNSView(_ view: NativeVideoLayerView, context _: Context) {
        guard view.playerLayer.player !== self.player else { return }
        view.playerLayer.player = self.player
    }

    static func dismantleNSView(_ view: NativeVideoLayerView, coordinator _: Void) {
        view.playerLayer.player = nil
    }
}

final class NativeVideoLayerView: NSView {
    let playerLayer = AVPlayerLayer()

    init() {
        super.init(frame: .zero)
        self.playerLayer.backgroundColor = NSColor.black.cgColor
        self.playerLayer.videoGravity = .resizeAspect
        self.wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func makeBackingLayer() -> CALayer {
        self.playerLayer
    }
}
