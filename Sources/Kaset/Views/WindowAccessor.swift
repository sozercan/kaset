import AppKit
import SwiftUI

struct WindowAccessor: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow) -> Void

    func makeNSView(context _: Context) -> WindowAccessorView {
        let view = WindowAccessorView()
        view.onWindow = self.onWindow
        return view
    }

    func updateNSView(_ view: WindowAccessorView, context _: Context) {
        view.onWindow = self.onWindow
    }
}

final class WindowAccessorView: NSView {
    var onWindow: (@MainActor (NSWindow) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            self.onWindow?(window)
        }
    }
}
