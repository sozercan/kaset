import AppKit
import SwiftUI

struct YouTubeKeyActivityMonitor: NSViewRepresentable {
    let onKeyDown: @MainActor (NSEvent) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onKeyDown: self.onKeyDown)
    }

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView(frame: .zero)
        view.isHidden = true
        view.windowDidChange = { [weak coordinator = context.coordinator] window in
            coordinator?.window = window
        }
        context.coordinator.window = view.window
        context.coordinator.install()
        return view
    }

    func updateNSView(_ view: MonitorView, context: Context) {
        context.coordinator.onKeyDown = self.onKeyDown
        context.coordinator.window = view.window
    }

    static func dismantleNSView(_ view: MonitorView, coordinator: Coordinator) {
        view.windowDidChange = nil
        coordinator.window = nil
        coordinator.uninstall()
    }

    @MainActor
    final class Coordinator {
        var onKeyDown: @MainActor (NSEvent) -> Void
        weak var window: NSWindow?
        private var monitor: Any?

        init(onKeyDown: @escaping @MainActor (NSEvent) -> Void) {
            self.onKeyDown = onKeyDown
        }

        func install() {
            guard self.monitor == nil else { return }
            self.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self,
                      let window = self.window,
                      event.window === window,
                      !(window.firstResponder is NSText)
                else {
                    return event
                }
                self.onKeyDown(event)
                return event
            }
        }

        func uninstall() {
            guard let monitor = self.monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    @MainActor
    final class MonitorView: NSView {
        var windowDidChange: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            self.windowDidChange?(self.window)
        }
    }
}
