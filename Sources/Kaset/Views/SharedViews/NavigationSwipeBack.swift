import AppKit
import SwiftUI

struct NavigationSwipeTracker: Equatable {
    static let completionDistance: CGFloat = 140

    static let decisionSlop: CGFloat = 8

    enum Phase {
        case began
        case changed
        case ended
        case cancelled
    }

    enum Outcome: Equatable {
        case passThrough
        case tracking(progress: CGFloat)
        case completed
        case cancelled
    }

    private enum State: Equatable {
        case idle
        case deciding(dx: CGFloat, dy: CGFloat)
        case tracking(offset: CGFloat)
        case rejected
    }

    private var state: State = .idle

    var isTracking: Bool {
        if case .tracking = self.state {
            return true
        }
        return false
    }

    mutating func handle(_ phase: Phase, dx: CGFloat, dy: CGFloat, canGoBack: Bool) -> Outcome {
        switch phase {
        case .began:
            guard canGoBack else {
                self.state = .rejected
                return .passThrough
            }
            self.state = .deciding(dx: 0, dy: 0)
            return self.accumulate(dx: dx, dy: dy)
        case .changed:
            return self.accumulate(dx: dx, dy: dy)
        case .ended:
            defer { self.state = .idle }
            if case let .tracking(offset) = self.state {
                return offset >= Self.completionDistance ? .completed : .cancelled
            }
            return .passThrough
        case .cancelled:
            defer { self.state = .idle }
            return self.isTracking ? .cancelled : .passThrough
        }
    }

    static func progress(forOffset offset: CGFloat) -> CGFloat {
        min(max(offset / self.completionDistance, 0), 1)
    }

    static func hasHorizontalScrollRoom(
        visible: CGRect,
        document: CGRect,
        clipInsets: NSEdgeInsets,
        towardLeadingEdge: Bool
    ) -> Bool {
        let minOriginX = document.minX - clipInsets.left
        let maxOriginX = max(minOriginX, document.maxX + clipInsets.right - visible.width)
        guard maxOriginX - minOriginX > 1 else { return false }
        return towardLeadingEdge
            ? visible.minX > minOriginX + 1
            : visible.minX < maxOriginX - 1
    }

    private mutating func accumulate(dx: CGFloat, dy: CGFloat) -> Outcome {
        switch self.state {
        case .idle, .rejected:
            return .passThrough
        case let .deciding(totalX, totalY):
            let x = totalX + dx
            let y = totalY + dy
            guard abs(x) + abs(y) >= Self.decisionSlop else {
                self.state = .deciding(dx: x, dy: y)
                return .passThrough
            }
            guard x > 0, x > abs(y) * 2 else {
                self.state = .rejected
                return .passThrough
            }
            self.state = .tracking(offset: x)
            return .tracking(progress: Self.progress(forOffset: x))
        case let .tracking(offset):
            let newOffset = max(offset + dx, 0)
            self.state = .tracking(offset: newOffset)
            return .tracking(progress: Self.progress(forOffset: newOffset))
        }
    }
}

struct NavigationSwipeBackAction: @unchecked Sendable {
    let canGoBack: @MainActor () -> Bool
    let goBack: @MainActor () -> Void
}

extension EnvironmentValues {
    @Entry var navigationSwipeBackAction: NavigationSwipeBackAction?
    @Entry var navigationSwipeBackSuspended = false
}

extension View {
    func navigationSwipeBack(path: Binding<NavigationPath>) -> some View {
        self.environment(
            \.navigationSwipeBackAction,
            NavigationSwipeBackAction(
                canGoBack: { !path.wrappedValue.isEmpty },
                goBack: {
                    guard !path.wrappedValue.isEmpty else { return }
                    path.wrappedValue.removeLast()
                }
            )
        )
    }

    func navigationSwipeBackTarget(_ action: NavigationSwipeBackAction?) -> some View {
        self.modifier(NavigationSwipeBackTargetModifier(action: action))
    }

    func swipeBackNavigationDestination<D: Hashable>(
        for _: D.Type,
        @ViewBuilder destination: @escaping (D) -> some View
    ) -> some View {
        self.modifier(SwipeBackNavigationDestinationModifier(destination: destination))
    }
}

private struct SwipeBackNavigationDestinationModifier<D: Hashable, Destination: View>: ViewModifier {
    let destination: (D) -> Destination

    @Environment(\.navigationSwipeBackAction) private var swipeBackAction
    @Environment(\.playerBarNavigationAction) private var playerBarNavigationAction

    func body(content: Content) -> some View {
        content.navigationDestination(for: D.self) { value in
            self.destination(value)
                .navigationSwipeBackTarget(self.swipeBackAction)
                .environment(\.playerBarNavigationAction, self.playerBarNavigationAction)
        }
    }
}

private struct NavigationSwipeBackTargetModifier: ViewModifier {
    let action: NavigationSwipeBackAction?

    @Environment(\.navigationSwipeBackSuspended) private var isSuspended
    @State private var settings = SettingsManager.shared
    @State private var progress: CGFloat?

    func body(content: Content) -> some View {
        content
            .environment(\.navigationSwipeBackAction, self.action)
            .background {
                if let action = self.action, self.settings.swipeToGoBackEnabled, !self.isSuspended {
                    NavigationSwipeTarget(
                        canGoBack: action.canGoBack,
                        onProgress: { self.progress = $0 },
                        onGoBack: action.goBack
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .overlay {
                ZStack(alignment: .leading) {
                    if let progress = self.progress {
                        NavigationSwipeIndicator(progress: progress)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
                .animation(AppAnimation.quick, value: self.progress == nil)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onChange(of: self.settings.swipeToGoBackEnabled) { _, isEnabled in
                if !isEnabled {
                    self.progress = nil
                }
            }
    }
}

private struct NavigationSwipeIndicator: View {
    let progress: CGFloat

    private static let diameter: CGFloat = 40
    private static let travel: CGFloat = 56

    private var isArmed: Bool {
        self.progress >= 1
    }

    var body: some View {
        Image(systemName: "chevron.backward")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(self.isArmed ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(width: Self.diameter, height: Self.diameter)
            .compatGlass(tint: self.isArmed ? .accentColor : nil, in: .circle)
            .scaleEffect(self.isArmed ? 1.08 : 0.9)
            .opacity(min(1, 0.25 + self.progress))
            .offset(x: -Self.diameter + self.progress * Self.travel)
            .animation(AppAnimation.quick, value: self.isArmed)
            .onChange(of: self.isArmed) { _, isArmed in
                if isArmed {
                    HapticService.navigation()
                }
            }
    }
}

private struct NavigationSwipeTarget: NSViewRepresentable {
    let canGoBack: @MainActor () -> Bool
    let onProgress: @MainActor (CGFloat?) -> Void
    let onGoBack: @MainActor () -> Void

    func makeNSView(context _: Context) -> NavigationSwipeTargetView {
        let view = NavigationSwipeTargetView(frame: .zero)
        self.update(view)
        NavigationSwipeMonitor.shared.register(view)
        return view
    }

    func updateNSView(_ view: NavigationSwipeTargetView, context _: Context) {
        self.update(view)
    }

    static func dismantleNSView(_ view: NavigationSwipeTargetView, coordinator _: ()) {
        view.onProgress?(nil)
        NavigationSwipeMonitor.shared.unregister(view)
    }

    private func update(_ view: NavigationSwipeTargetView) {
        view.canGoBack = self.canGoBack
        view.onProgress = self.onProgress
        view.onGoBack = self.onGoBack
    }
}

@MainActor
final class NavigationSwipeTargetView: NSView {
    var canGoBack: (@MainActor () -> Bool)?
    var onProgress: (@MainActor (CGFloat?) -> Void)?
    var onGoBack: (@MainActor () -> Void)?

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    func contains(_ event: NSEvent) -> Bool {
        guard let window = self.window,
              event.window === window,
              !self.isHiddenOrHasHiddenAncestor
        else {
            return false
        }
        return self.bounds.contains(self.convert(event.locationInWindow, from: nil))
    }
}

@MainActor
final class NavigationSwipeMonitor {
    static let shared = NavigationSwipeMonitor()

    private var targets: [WeakTarget] = []
    private var monitor: Any?
    private var tracker = NavigationSwipeTracker()
    private weak var activeTarget: NavigationSwipeTargetView?
    private var swallowsMomentum = false
    private var contentSawGesture = false
    private var lastTrackedBack: ContinuousClock.Instant?

    private struct WeakTarget {
        weak var view: NavigationSwipeTargetView?
    }

    func register(_ view: NavigationSwipeTargetView) {
        self.targets.removeAll { $0.view == nil || $0.view === view }
        self.targets.append(WeakTarget(view: view))
        self.installIfNeeded()
    }

    func unregister(_ view: NavigationSwipeTargetView) {
        self.targets.removeAll { $0.view == nil || $0.view === view }
        if self.activeTarget === view {
            self.activeTarget = nil
            self.tracker = NavigationSwipeTracker()
        }
    }

    private func installIfNeeded() {
        guard self.monitor == nil else { return }
        self.monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .swipe]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        switch event.type {
        case .swipe:
            self.handleThreeFingerSwipe(event)
        case .scrollWheel:
            self.handleScroll(event)
        default:
            false
        }
    }

    private func handleThreeFingerSwipe(_ event: NSEvent) -> Bool {
        let followsTrackedSwipe = self.lastTrackedBack.map { ContinuousClock.now - $0 < .seconds(1) } ?? false
        guard event.deltaX < 0,
              !self.tracker.isTracking,
              !followsTrackedSwipe,
              let target = self.target(for: event, needsBack: true)
        else {
            return false
        }
        target.onGoBack?()
        return true
    }

    private func handleScroll(_ event: NSEvent) -> Bool {
        if event.momentumPhase != [] {
            let swallows = self.swallowsMomentum
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                self.swallowsMomentum = false
            }
            return swallows
        }
        guard NSEvent.isSwipeTrackingFromScrollEventsEnabled,
              event.hasPreciseScrollingDeltas,
              let phase = Self.phase(of: event)
        else {
            return false
        }

        if phase == .began {
            self.swallowsMomentum = false
            self.contentSawGesture = false
            self.activeTarget = self.target(for: event, needsBack: true)
        }
        guard let target = self.activeTarget else { return false }

        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let canGoBack = phase == .began
            && (target.canGoBack?() ?? false)
            && !Self.scrollRoomExists(under: event)
        let outcome = self.tracker.handle(
            phase,
            dx: event.scrollingDeltaX * sign,
            dy: event.scrollingDeltaY,
            canGoBack: canGoBack
        )

        switch outcome {
        case .passThrough:
            self.contentSawGesture = true
            return false
        case let .tracking(progress):
            target.onProgress?(progress)
            return true
        case .completed:
            target.onProgress?(nil)
            target.onGoBack?()
            self.lastTrackedBack = .now
            self.swallowsMomentum = true
            self.activeTarget = nil
            return true
        case .cancelled:
            target.onProgress?(nil)
            self.swallowsMomentum = true
            self.activeTarget = nil
            return !self.contentSawGesture
        }
    }

    private func target(for event: NSEvent, needsBack: Bool) -> NavigationSwipeTargetView? {
        self.targets
            .compactMap(\.view)
            .filter { $0.contains(event) && (!needsBack || ($0.canGoBack?() ?? false)) }
            .min { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }

    private static func phase(of event: NSEvent) -> NavigationSwipeTracker.Phase? {
        if event.phase.contains(.began) {
            return .began
        }
        if event.phase.contains(.changed) {
            return .changed
        }
        if event.phase.contains(.ended) {
            return .ended
        }
        if event.phase.contains(.cancelled) {
            return .cancelled
        }
        return nil
    }

    private static func scrollRoomExists(under event: NSEvent) -> Bool {
        guard let contentView = event.window?.contentView else { return false }
        return Self.scrollRoomExists(
            in: contentView,
            at: event.locationInWindow,
            towardLeadingEdge: event.isDirectionInvertedFromDevice
        )
    }

    private static func scrollRoomExists(
        in view: NSView,
        at pointInWindow: NSPoint,
        towardLeadingEdge: Bool
    ) -> Bool {
        guard !view.isHidden, view.convert(view.bounds, to: nil).contains(pointInWindow) else {
            return false
        }
        if let scrollView = view as? NSScrollView,
           let documentView = scrollView.documentView,
           NavigationSwipeTracker.hasHorizontalScrollRoom(
               visible: scrollView.contentView.bounds,
               document: documentView.frame,
               clipInsets: scrollView.contentView.contentInsets,
               towardLeadingEdge: towardLeadingEdge
           )
        {
            return true
        }
        return view.subviews.contains {
            Self.scrollRoomExists(in: $0, at: pointInWindow, towardLeadingEdge: towardLeadingEdge)
        }
    }
}
