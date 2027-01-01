import AppKit
import SwiftUI

extension View {
    func volumeScroll(_ onScroll: @escaping (Double) -> Void) -> some View {
        self.background {
            PlayerBarVolumeOverlayAnchor(onScroll: onScroll)
                .allowsHitTesting(false)
        }
    }

    func playerBarVolumeOverlay(
        isPresented: Binding<Bool>,
        size: CGSize = PlayerBarVolumeOverlayMetrics.contentSize,
        onScroll: @escaping (Double) -> Void,
        @ViewBuilder overlay: @escaping () -> some View
    ) -> some View {
        self.modifier(PlayerBarVolumeOverlayModifier(isPresented: isPresented, size: size, onScroll: onScroll, overlay: overlay))
    }
}

private struct PlayerBarVolumeOverlayModifier<Overlay: View>: ViewModifier {
    @Binding var isPresented: Bool
    let size: CGSize
    let onScroll: (Double) -> Void
    let overlay: () -> Overlay

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.deepColorTheme) private var theme
    @Environment(\.usesLegacyMacOS15UI) private var usesLegacyMacOS15UI

    func body(content: Content) -> some View {
        content.background {
            PlayerBarVolumeOverlayAnchor(
                onScroll: self.onScroll,
                size: self.size,
                onDismiss: { self.isPresented = false },
                overlay: self.isPresented ? AnyView(
                    self.overlay()
                        .environment(\.colorScheme, self.colorScheme)
                        .environment(\.deepColorTheme, self.theme)
                        .environment(\.usesLegacyMacOS15UI, self.usesLegacyMacOS15UI)
                ) : nil
            )
            .allowsHitTesting(false)
        }
    }
}

private struct PlayerBarVolumeOverlayAnchor: NSViewRepresentable {
    let onScroll: (Double) -> Void
    var size = PlayerBarVolumeOverlayMetrics.contentSize
    var onDismiss: (() -> Void)?
    var overlay: AnyView?

    func makeNSView(context _: Context) -> VolumeOverlayAnchorView {
        VolumeOverlayAnchorView()
    }

    func updateNSView(_ view: VolumeOverlayAnchorView, context _: Context) {
        view.onDismiss = self.onDismiss
        view.overlaySize = self.size
        view.onScroll = self.onScroll
        view.present(self.overlay)
    }

    static func dismantleNSView(_ view: VolumeOverlayAnchorView, coordinator _: ()) {
        view.onDismiss = nil
        view.onScroll = nil
        view.present(nil)
    }
}

private final class VolumeOverlayAnchorView: NSView {
    private typealias Metrics = PlayerBarVolumeOverlayMetrics
    private var overlay: AnyView?
    private var placement = PlayerBarVolumeOverlayPlacement.above
    private var observers: [NSObjectProtocol] = []

    var onDismiss: (() -> Void)?
    var overlaySize = Metrics.contentSize
    var onScroll: ((Double) -> Void)? {
        didSet { self.updateScrollMonitor() }
    }

    private var scrollMonitor: Any?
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
        self.updateScrollMonitor()
        self.reposition()
    }

    private func updateScrollMonitor() {
        guard self.window != nil, self.onScroll != nil else {
            self.scrollMonitor.map(NSEvent.removeMonitor)
            self.scrollMonitor = nil
            return
        }
        guard self.scrollMonitor == nil else { return }
        self.scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let window = self.window, event.window === window, window.attachedSheet == nil,
                  !self.isHiddenOrHasHiddenAncestor, self.visibleRect.contains(self.convert(event.locationInWindow, from: nil)),
                  let delta = VolumeScroll.delta(for: event)
            else { return event }
            self.onScroll?(delta)
            return nil
        }
    }

    func present(_ overlay: AnyView?) {
        guard let overlay else {
            self.hide()
            return
        }
        self.overlay = overlay
        if self.hostingView == nil {
            let panel = Self.makePanel()
            let hostingView = FirstMouseHostingView(rootView: self.padded(overlay))
            panel.contentView = hostingView
            self.panel = panel
            self.hostingView = hostingView
        }
        self.hostingView?.rootView = self.padded(overlay)
        self.reposition()
        guard let panel, panel.parent != nil, self.mouseMonitor == nil else { return }
        panel.orderFront(nil)
        self.startMonitoring()
    }

    private func padded(_ view: AnyView) -> AnyView {
        AnyView(view.padding(.horizontal, Metrics.horizontalOutset)
            .padding(.top, Metrics.topOutset(for: self.placement))
            .padding(.bottom, Metrics.bottomOutset(for: self.placement)))
    }

    private func reposition() {
        guard let panel, self.hostingView != nil else { return }
        guard let window = self.window else {
            self.dismiss()
            return
        }
        let anchor = window.convertToScreen(self.convert(self.bounds, to: nil))
        let screen = Metrics.visibleFrame(containing: NSPoint(x: anchor.midX, y: anchor.midY), screens: NSScreen.screens.map { ($0.frame, $0.visibleFrame) }, fallback: window.screen?.visibleFrame)
        let layout = Metrics.layout(anchorFrame: anchor, visibleFrame: screen, size: self.overlaySize)
        if self.placement != layout.placement, let overlay {
            self.placement = layout.placement
            self.hostingView?.rootView = self.padded(overlay)
        }
        PlayerBarVolumeOverlayWindowPolicy.match(window, on: panel)
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
            self.observe(window)
        }
        if panel.frame != layout.frame { panel.setFrame(layout.frame, display: true) }
    }

    private func observe(_ window: NSWindow) {
        self.observers.forEach(NotificationCenter.default.removeObserver)
        let dismiss = [NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification]
        self.observers = (dismiss + [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification]).map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if dismiss.contains(name) { self?.dismiss() } else { self?.reposition() }
                }
            }
        }
    }

    private func hide() {
        self.overlay = nil
        self.observers.forEach(NotificationCenter.default.removeObserver)
        self.observers = []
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
        self.mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                guard let source = event.window, source === self.window || source === self.panel,
                      PlayerBarVolumeOverlayWindowPolicy.isDismissKey(keyCode: event.keyCode, modifierFlags: event.modifierFlags) else { return event }
                self.dismiss()
                return nil
            }
            self.dismissIfOutside(event)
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
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Metrics.hostSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
