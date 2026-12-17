import AppKit
import SwiftUI

extension View {
    func playerBarVolumeOverlay(
        isPresented: Binding<Bool>,
        @ViewBuilder overlay: @escaping () -> some View
    ) -> some View {
        self.modifier(PlayerBarVolumeOverlayModifier(isPresented: isPresented, overlay: overlay))
    }
}

private struct PlayerBarVolumeOverlayModifier<Overlay: View>: ViewModifier {
    @Binding var isPresented: Bool
    let overlay: () -> Overlay

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.deepColorTheme) private var theme
    @Environment(\.usesLegacyMacOS15UI) private var usesLegacyMacOS15UI

    func body(content: Content) -> some View {
        content.background {
            PlayerBarVolumeOverlayAnchor(
                isPresented: self.$isPresented,
                overlay: AnyView(
                    self.overlay()
                        .padding(EdgeInsets(top: 22, leading: 22, bottom: 8, trailing: 22))
                        .environment(\.colorScheme, self.colorScheme)
                        .environment(\.deepColorTheme, self.theme)
                        .environment(\.usesLegacyMacOS15UI, self.usesLegacyMacOS15UI)
                )
            )
            .allowsHitTesting(false)
        }
    }
}

private struct PlayerBarVolumeOverlayAnchor: NSViewRepresentable {
    @Binding var isPresented: Bool
    let overlay: AnyView

    func makeNSView(context _: Context) -> VolumeOverlayAnchorView {
        VolumeOverlayAnchorView()
    }

    func updateNSView(_ view: VolumeOverlayAnchorView, context _: Context) {
        view.onDismiss = { self.isPresented = false }
        view.present(self.isPresented ? self.overlay : nil)
    }

    static func dismantleNSView(_ view: VolumeOverlayAnchorView, coordinator _: ()) {
        view.onDismiss = nil
        view.present(nil)
    }
}

private final class VolumeOverlayAnchorView: NSView {
    private static let hostSize = CGSize(width: 90, height: 198)

    var onDismiss: (() -> Void)?
    private var panel: NSPanel?
    private var hostingView: FirstMouseHostingView?
    private var mouseMonitor: Any?
    private var resignObserver: NSObjectProtocol?

    override func layout() {
        super.layout()
        self.reposition()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        self.reposition()
    }

    func present(_ overlay: AnyView?) {
        guard let overlay else {
            self.hide()
            return
        }
        if let hostingView = self.hostingView {
            hostingView.rootView = overlay
        } else {
            let panel = Self.makePanel()
            let hostingView = FirstMouseHostingView(rootView: overlay)
            panel.contentView = hostingView
            self.panel = panel
            self.hostingView = hostingView
        }
        self.reposition()
        guard let panel, panel.parent != nil, self.mouseMonitor == nil else { return }
        panel.orderFront(nil)
        self.startMonitoring()
    }

    private func reposition() {
        guard let panel, self.hostingView != nil else { return }
        guard let window = self.window else {
            self.dismiss()
            return
        }
        let top = NSPoint(x: self.bounds.midX, y: self.isFlipped ? self.bounds.minY : self.bounds.maxY)
        let anchor = window.convertPoint(toScreen: self.convert(top, to: nil))
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        panel.setFrame(NSRect(origin: NSPoint(x: anchor.x - Self.hostSize.width / 2, y: anchor.y), size: Self.hostSize), display: true)
    }

    private func hide() {
        self.mouseMonitor.map(NSEvent.removeMonitor)
        self.resignObserver.map(NotificationCenter.default.removeObserver)
        self.mouseMonitor = nil
        self.resignObserver = nil
        if let panel {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
            panel.contentView = nil
        }
        self.panel = nil
        self.hostingView = nil
    }

    private func dismiss() {
        self.hide()
        self.onDismiss?()
    }

    private func startMonitoring() {
        self.mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.dismissIfOutside(event) }
            return event
        }
        self.resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: NSApp, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
    }

    private func dismissIfOutside(_ event: NSEvent) {
        let location = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
        let anchorFrame = self.window.map { $0.convertToScreen(self.convert(self.bounds, to: nil)) } ?? .zero
        guard self.panel?.frame.contains(location) != true, !anchorFrame.contains(location) else { return }
        self.dismiss()
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.hostSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = true
        panel.isMovable = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.fullScreenAuxiliary, .transient]
        return panel
    }
}

private final class FirstMouseHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }
}
