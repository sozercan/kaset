import AppKit
import SwiftUI

extension View {
    func playerBarVolumeOverlay(
        isPresented: Binding<Bool>,
        @ViewBuilder overlay: @escaping () -> some View
    ) -> some View {
        self.modifier(
            PlayerBarVolumeOverlayModifier(
                isPresented: isPresented,
                overlay: overlay
            )
        )
    }
}

private struct PlayerBarVolumeOverlayModifier<Overlay: View>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.usesLegacyMacOS15UI) private var usesLegacyMacOS15UI

    @Binding var isPresented: Bool
    @ViewBuilder let overlay: () -> Overlay

    func body(content: Content) -> some View {
        content.background {
            PlayerBarVolumeOverlayAnchor(
                isPresented: self.$isPresented,
                overlay: AnyView(
                    self.overlay()
                        .environment(\.colorScheme, self.colorScheme)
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

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PlayerBarVolumeOverlayAnchorView {
        let anchorView = PlayerBarVolumeOverlayAnchorView()
        anchorView.setAccessibilityElement(false)
        anchorView.onGeometryChange = { [weak coordinator = context.coordinator] anchorView in
            coordinator?.positionOverlay(relativeTo: anchorView)
        }
        return anchorView
    }

    func updateNSView(_ anchorView: PlayerBarVolumeOverlayAnchorView, context: Context) {
        context.coordinator.update(
            anchorView: anchorView,
            isPresented: self.isPresented,
            overlay: self.overlay,
            onDismiss: {
                self.isPresented = false
            }
        )
    }

    static func dismantleNSView(
        _ anchorView: PlayerBarVolumeOverlayAnchorView,
        coordinator: Coordinator
    ) {
        anchorView.onGeometryChange = nil
        coordinator.removeOverlay()
    }

    @MainActor
    final class Coordinator {
        private var isPresented = false
        private var panel: NSPanel?
        private var hostingView: PlayerBarVolumeOverlayHostingView?
        private var overlay: AnyView?
        private var placement = PlayerBarVolumeOverlayPlacement.above
        private weak var anchorView: PlayerBarVolumeOverlayAnchorView?
        private weak var observedParentWindow: NSWindow?
        private var parentWindowObservers: [NSObjectProtocol] = []
        private var mouseDownMonitor: Any?
        private var keyDownMonitor: Any?
        private var applicationDidResignActiveObserver: NSObjectProtocol?
        private var onDismiss: (() -> Void)?

        func update(
            anchorView: PlayerBarVolumeOverlayAnchorView,
            isPresented: Bool,
            overlay: AnyView,
            onDismiss: @escaping () -> Void
        ) {
            self.anchorView = anchorView
            self.onDismiss = onDismiss
            self.isPresented = isPresented
            guard isPresented else {
                self.hideOverlay()
                return
            }

            self.overlay = overlay
            let panel = self.overlayPanel(overlay: overlay)
            self.positionOverlay(relativeTo: anchorView)
            self.hostingView?.rootView = PlayerBarVolumeOverlayRoot(
                overlay: overlay,
                placement: self.placement
            )
            guard self.isPresented, panel.parent != nil else { return }
            panel.orderFront(nil)
            self.startMonitoringDismissal()
        }

        func positionOverlay(relativeTo anchorView: PlayerBarVolumeOverlayAnchorView) {
            guard self.isPresented,
                  let panel = self.panel
            else { return }
            guard let parentWindow = anchorView.window else {
                self.dismissOverlay()
                return
            }

            let anchorFrame = parentWindow.convertToScreen(
                anchorView.convert(anchorView.bounds, to: nil)
            )
            let layout = PlayerBarVolumeOverlayMetrics.layout(
                anchorFrame: anchorFrame,
                visibleFrame: PlayerBarVolumeOverlayMetrics.visibleFrame(
                    containing: NSPoint(x: anchorFrame.midX, y: anchorFrame.midY),
                    screens: NSScreen.screens.map { (frame: $0.frame, visibleFrame: $0.visibleFrame) },
                    fallback: parentWindow.screen?.visibleFrame
                )
            )

            PlayerBarVolumeOverlayWindowPolicy.match(parentWindow, on: panel)
            if panel.parent !== parentWindow {
                panel.parent?.removeChildWindow(panel)
                parentWindow.addChildWindow(panel, ordered: .above)
            }
            self.observeParentWindow(parentWindow)
            self.applyPlacement(layout.placement)
            panel.setFrame(layout.frame, display: true)
        }

        func removeOverlay() {
            self.isPresented = false
            self.hideOverlay()
            self.panel?.contentView = nil
            self.panel?.close()
            self.panel = nil
            self.hostingView = nil
            self.overlay = nil
            self.anchorView = nil
            self.onDismiss = nil
        }

        private func applyPlacement(_ placement: PlayerBarVolumeOverlayPlacement) {
            guard self.placement != placement else { return }
            self.placement = placement
            guard let overlay = self.overlay else { return }
            self.hostingView?.rootView = PlayerBarVolumeOverlayRoot(
                overlay: overlay,
                placement: placement
            )
        }

        private func overlayPanel(overlay: AnyView) -> NSPanel {
            if let panel = self.panel {
                return panel
            }

            let rootView = PlayerBarVolumeOverlayRoot(overlay: overlay, placement: self.placement)
            let hostingView = PlayerBarVolumeOverlayHostingView(rootView: rootView)
            hostingView.frame = NSRect(origin: .zero, size: PlayerBarVolumeOverlayMetrics.hostSize)
            hostingView.autoresizingMask = [.width, .height]

            let panel = NSPanel(
                contentRect: hostingView.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.contentView = hostingView
            panel.isReleasedWhenClosed = false
            panel.isExcludedFromWindowsMenu = true
            panel.isMovable = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.becomesKeyOnlyIfNeeded = true
            panel.animationBehavior = .none
            panel.collectionBehavior = PlayerBarVolumeOverlayWindowPolicy.collectionBehavior(parent: nil)

            self.hostingView = hostingView
            self.panel = panel
            return panel
        }

        private func hideOverlay() {
            self.stopMonitoringDismissal()
            self.stopObservingParentWindow()
            guard let panel = self.panel else { return }
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }

        private func dismissOverlay() {
            guard self.isPresented else { return }
            self.isPresented = false
            self.hideOverlay()
            self.onDismiss?()
        }

        private func observeParentWindow(_ parentWindow: NSWindow) {
            guard self.observedParentWindow !== parentWindow else { return }
            self.stopObservingParentWindow()
            self.observedParentWindow = parentWindow
            self.parentWindowObservers = [
                NSWindow.didResizeNotification,
                NSWindow.didMoveNotification,
                NSWindow.didChangeScreenNotification,
            ].map { name in
                NotificationCenter.default.addObserver(
                    forName: name,
                    object: parentWindow,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.repositionOverlay()
                    }
                }
            } + [
                NSWindow.willCloseNotification,
                NSWindow.didMiniaturizeNotification,
            ].map { name in
                NotificationCenter.default.addObserver(
                    forName: name,
                    object: parentWindow,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.dismissOverlay()
                    }
                }
            }
        }

        private func stopObservingParentWindow() {
            for observer in self.parentWindowObservers {
                NotificationCenter.default.removeObserver(observer)
            }
            self.parentWindowObservers = []
            self.observedParentWindow = nil
        }

        private func repositionOverlay() {
            guard let anchorView = self.anchorView else { return }
            self.positionOverlay(relativeTo: anchorView)
        }

        private func startMonitoringDismissal() {
            self.startMonitoringMouseDown()
            self.startMonitoringKeyDown()
            guard self.applicationDidResignActiveObserver == nil else { return }
            self.applicationDidResignActiveObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: NSApp,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dismissOverlay()
                }
            }
        }

        private func stopMonitoringDismissal() {
            self.stopMonitoringMouseDown()
            self.stopMonitoringKeyDown()
            guard let observer = self.applicationDidResignActiveObserver else { return }
            NotificationCenter.default.removeObserver(observer)
            self.applicationDidResignActiveObserver = nil
        }

        private func startMonitoringMouseDown() {
            guard self.mouseDownMonitor == nil else { return }
            self.mouseDownMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            ) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.dismissOverlayIfNeeded(for: event)
                }
                return event
            }
        }

        private func stopMonitoringMouseDown() {
            guard let mouseDownMonitor = self.mouseDownMonitor else { return }
            NSEvent.removeMonitor(mouseDownMonitor)
            self.mouseDownMonitor = nil
        }

        private func startMonitoringKeyDown() {
            guard self.keyDownMonitor == nil else { return }
            self.keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let keyCode = event.keyCode
                let modifierFlags = event.modifierFlags
                let isDismissed = MainActor.assumeIsolated {
                    self?.dismissOverlayIfNeeded(keyCode: keyCode, modifierFlags: modifierFlags) ?? false
                }
                return isDismissed ? nil : event
            }
        }

        private func stopMonitoringKeyDown() {
            guard let keyDownMonitor = self.keyDownMonitor else { return }
            NSEvent.removeMonitor(keyDownMonitor)
            self.keyDownMonitor = nil
        }

        private func dismissOverlayIfNeeded(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> Bool {
            guard self.isPresented,
                  PlayerBarVolumeOverlayWindowPolicy.isDismissKey(
                      keyCode: keyCode,
                      modifierFlags: modifierFlags
                  )
            else { return false }
            self.dismissOverlay()
            return true
        }

        private func dismissOverlayIfNeeded(for event: NSEvent) {
            guard let panel = self.panel else { return }
            let locationOnScreen = event.window?.convertPoint(
                toScreen: event.locationInWindow
            ) ?? NSEvent.mouseLocation
            if panel.frame.contains(locationOnScreen) {
                return
            }
            if let anchorView = self.anchorView,
               let anchorWindow = anchorView.window
            {
                let locationInWindow = anchorWindow.convertPoint(fromScreen: locationOnScreen)
                let locationInAnchor = anchorView.convert(locationInWindow, from: nil)
                if anchorView.bounds.contains(locationInAnchor) {
                    return
                }
            }
            self.dismissOverlay()
        }
    }
}

private struct PlayerBarVolumeOverlayRoot: View {
    let overlay: AnyView
    let placement: PlayerBarVolumeOverlayPlacement

    var body: some View {
        self.overlay
            .padding(.horizontal, PlayerBarVolumeOverlayMetrics.horizontalOutset)
            .padding(.top, PlayerBarVolumeOverlayMetrics.topOutset(for: self.placement))
            .padding(.bottom, PlayerBarVolumeOverlayMetrics.bottomOutset(for: self.placement))
            .frame(
                width: PlayerBarVolumeOverlayMetrics.hostSize.width,
                height: PlayerBarVolumeOverlayMetrics.hostSize.height
            )
    }
}

@MainActor
private final class PlayerBarVolumeOverlayHostingView: NSHostingView<PlayerBarVolumeOverlayRoot> {
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }
}

@MainActor
private final class PlayerBarVolumeOverlayAnchorView: NSView {
    var onGeometryChange: ((PlayerBarVolumeOverlayAnchorView) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.frameDidChange),
            name: NSView.frameDidChangeNotification,
            object: self
        )
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.onGeometryChange?(self)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        self.onGeometryChange?(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        self.onGeometryChange?(self)
    }

    @objc private func frameDidChange(_: Notification) {
        self.onGeometryChange?(self)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}

enum PlayerBarVolumeOverlayPlacement: Equatable {
    case above
    case below
}

struct PlayerBarVolumeOverlayLayout: Equatable {
    let frame: NSRect
    let placement: PlayerBarVolumeOverlayPlacement
}

enum PlayerBarVolumeOverlayMetrics {
    static let contentSize = CGSize(width: 46, height: 168)
    static let horizontalOutset: CGFloat = 22
    static let shadowOutset: CGFloat = 22
    static let anchorGap: CGFloat = 8
    static let screenEdgeInset: CGFloat = 4
    static let hostSize = CGSize(
        width: Self.contentSize.width + Self.horizontalOutset * 2,
        height: Self.contentSize.height + Self.shadowOutset + Self.anchorGap
    )

    static func topOutset(for placement: PlayerBarVolumeOverlayPlacement) -> CGFloat {
        placement == .above ? self.shadowOutset : self.anchorGap
    }

    static func bottomOutset(for placement: PlayerBarVolumeOverlayPlacement) -> CGFloat {
        placement == .above ? self.anchorGap : self.shadowOutset
    }

    static func contentFrame(in layout: PlayerBarVolumeOverlayLayout) -> NSRect {
        NSRect(
            x: layout.frame.minX + self.horizontalOutset,
            y: layout.frame.minY + self.bottomOutset(for: layout.placement),
            width: self.contentSize.width,
            height: self.contentSize.height
        )
    }

    static func visibleFrame(
        containing point: NSPoint,
        screens: [(frame: NSRect, visibleFrame: NSRect)],
        fallback: NSRect?
    ) -> NSRect? {
        screens.first { $0.frame.contains(point) }?.visibleFrame ?? fallback
    }

    static func placement(
        anchorFrame: NSRect,
        visibleFrame: NSRect?
    ) -> PlayerBarVolumeOverlayPlacement {
        guard let visibleFrame else { return .above }
        let requiredRoom = Self.contentSize.height + Self.anchorGap + Self.screenEdgeInset
        let roomAbove = visibleFrame.maxY - anchorFrame.maxY
        let roomBelow = anchorFrame.minY - visibleFrame.minY
        if roomAbove >= requiredRoom {
            return .above
        }
        if roomBelow >= requiredRoom {
            return .below
        }
        return roomAbove >= roomBelow ? .above : .below
    }

    static func layout(
        anchorFrame: NSRect,
        visibleFrame: NSRect?
    ) -> PlayerBarVolumeOverlayLayout {
        let placement = Self.placement(anchorFrame: anchorFrame, visibleFrame: visibleFrame)
        var origin = NSPoint(
            x: anchorFrame.midX - Self.hostSize.width / 2,
            y: placement == .above ? anchorFrame.maxY : anchorFrame.minY - Self.hostSize.height
        )
        if let visibleFrame {
            let bottomOutset = Self.bottomOutset(for: placement)
            origin.x = Self.clamped(
                origin.x,
                lower: visibleFrame.minX + Self.screenEdgeInset - Self.horizontalOutset,
                upper: visibleFrame.maxX - Self.screenEdgeInset - Self.horizontalOutset - Self.contentSize.width
            )
            origin.y = Self.clamped(
                origin.y,
                lower: visibleFrame.minY + Self.screenEdgeInset - bottomOutset,
                upper: visibleFrame.maxY - Self.screenEdgeInset - bottomOutset - Self.contentSize.height
            )
        }
        return PlayerBarVolumeOverlayLayout(
            frame: NSRect(origin: origin, size: Self.hostSize),
            placement: placement
        )
    }

    private static func clamped(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        max(lower, min(value, upper))
    }
}

@MainActor
enum PlayerBarVolumeOverlayWindowPolicy {
    static let escapeKeyCode: UInt16 = 53

    static func collectionBehavior(
        parent: NSWindow.CollectionBehavior?
    ) -> NSWindow.CollectionBehavior {
        var behavior: NSWindow.CollectionBehavior = [.fullScreenAuxiliary, .transient]
        if parent?.contains(.canJoinAllSpaces) == true {
            behavior.insert(.canJoinAllSpaces)
        }
        return behavior
    }

    static func match(_ parentWindow: NSWindow, on panel: NSWindow) {
        if panel.level != parentWindow.level {
            panel.level = parentWindow.level
        }
        let collectionBehavior = Self.collectionBehavior(parent: parentWindow.collectionBehavior)
        if panel.collectionBehavior != collectionBehavior {
            panel.collectionBehavior = collectionBehavior
        }
    }

    static func isDismissKey(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> Bool {
        keyCode == self.escapeKeyCode
            && modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
    }
}
