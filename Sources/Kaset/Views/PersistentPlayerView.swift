import AppKit
import SwiftUI

struct PersistentPlayerView: NSViewRepresentable {
    let videoId: String?
    let isExpanded: Bool

    func makeNSView(context _: Context) -> NSView {
        let container = NSView(frame: .zero)
        container.wantsLayer = true
        SingletonPlayerWebView.shared.ensureInHierarchy(container: container)
        return container
    }

    func updateNSView(_ container: NSView, context _: Context) {
        SingletonPlayerWebView.shared.ensureInHierarchy(container: container)
    }
}
