import AppKit
import SwiftUI

extension View {
    func playerBarVolumeOverlay(
        isPresented: Binding<Bool>,
        symbol: String,
        @ViewBuilder slider: () -> some View
    ) -> some View {
        self.modifier(PlayerBarVolumeOverlayModifier(isPresented: isPresented, symbol: symbol, slider: slider()))
    }
}

struct PlayerBarVolumeLayout {
    let scale: MainWindowScale

    var capsuleSize: CGSize {
        self.scale.scaled(CGSize(width: 46, height: 168))
    }

    var insets: EdgeInsets {
        let margin = self.scale.scaled(22)
        return EdgeInsets(top: margin, leading: margin, bottom: self.scale.scaled(8), trailing: margin)
    }

    var panelSize: CGSize {
        CGSize(
            width: self.capsuleSize.width + self.insets.leading + self.insets.trailing,
            height: self.capsuleSize.height + self.insets.top + self.insets.bottom
        )
    }

    func frame(above anchor: CGPoint) -> CGRect {
        CGRect(origin: CGPoint(x: anchor.x - self.panelSize.width / 2, y: anchor.y), size: self.panelSize)
    }
}

private struct PlayerBarVolumeOverlayModifier<Slider: View>: ViewModifier {
    @Binding var isPresented: Bool
    let symbol: String
    let slider: Slider

    @Environment(\.mainWindowScale) private var scale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.deepColorTheme) private var theme
    @Environment(\.usesLegacyMacOS15UI) private var usesLegacyMacOS15UI

    func body(content: Content) -> some View {
        let layout = PlayerBarVolumeLayout(scale: self.scale)
        content.background {
            PlayerBarVolumeOverlayAnchor(
                isPresented: self.$isPresented,
                layout: layout,
                overlay: AnyView(
                    self.overlay(size: layout.capsuleSize)
                        .padding(layout.insets)
                        .environment(\.mainWindowScale, self.scale)
                        .environment(\.colorScheme, self.colorScheme)
                        .environment(\.deepColorTheme, self.theme)
                        .environment(\.usesLegacyMacOS15UI, self.usesLegacyMacOS15UI)
                )
            )
            .allowsHitTesting(false)
        }
    }

    private func overlay(size: CGSize) -> some View {
        let isDark = self.colorScheme == .dark
        return CompatGlassContainer(spacing: 0) {
            VStack(spacing: self.scale.scaled(10)) {
                Image(systemName: self.symbol)
                    .windowFont(size: 15)
                    .frame(width: self.scale.scaled(16), height: self.scale.scaled(16))
                    .foregroundStyle(.artworkPrimary)
                self.slider
            }
            .frame(width: size.width, height: size.height)
            .background(isDark ? .black.opacity(0.22) : .white.opacity(0.72), in: .capsule)
            .compatGlass(interactive: true, tint: isDark ? .white.opacity(0.10) : .black.opacity(0.06), in: .capsule)
            .shadow(color: .black.opacity(isDark ? 0.36 : 0.18), radius: self.scale.scaled(14), y: self.scale.scaled(5))
        }
    }
}

private struct PlayerBarVolumeOverlayAnchor: NSViewRepresentable {
    @Binding var isPresented: Bool
    let layout: PlayerBarVolumeLayout
    let overlay: AnyView

    func makeNSView(context _: Context) -> VolumeOverlayAnchorView {
        VolumeOverlayAnchorView()
    }

    func updateNSView(_ view: VolumeOverlayAnchorView, context _: Context) {
        view.geometry = self.layout
        view.onDismiss = { self.isPresented = false }
        view.present(self.isPresented ? self.overlay : nil)
    }

    static func dismantleNSView(_ view: VolumeOverlayAnchorView, coordinator _: ()) {
        view.onDismiss = nil
        view.present(nil)
    }
}

private final class VolumeOverlayAnchorView: NSView {
    var geometry = PlayerBarVolumeLayout(scale: .standard)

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
            let panel = Self.makePanel(size: self.geometry.panelSize)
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
        panel.setFrame(self.geometry.frame(above: anchor), display: true)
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

    private static func makePanel(size: CGSize) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
