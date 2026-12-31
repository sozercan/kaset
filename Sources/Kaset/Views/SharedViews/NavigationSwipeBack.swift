import AppKit
import SwiftUI

struct NavigationSwipeTracker: Equatable {
    static let completionDistance: CGFloat = 140
    static let decisionSlop: CGFloat = 8

    enum Phase {
        case began, changed, ended, cancelled
    }

    enum Outcome: Equatable {
        case passThrough, completed, cancelled
        case tracking(progress: CGFloat)
    }

    private enum State: Equatable {
        case idle, rejected
        case deciding(dx: CGFloat, dy: CGFloat)
        case tracking(offset: CGFloat)
    }

    private var state: State = .idle

    var isTracking: Bool {
        if case .tracking = self.state {
            true
        } else {
            false
        }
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

struct NavigationSwipeBackAction: Sendable {
    let canGoBack: @MainActor @Sendable () -> Bool
    let goBack: @MainActor @Sendable () -> Void
    let canGoForward: @MainActor @Sendable () -> Bool
    let goForward: @MainActor @Sendable () -> Void
    var discardCurrent: (@MainActor @Sendable () -> Void)?
}

extension EnvironmentValues {
    @Entry var navigationSwipeBackAction: NavigationSwipeBackAction?
    @Entry var navigationSwipeBackSuspended = false
}

extension View {
    func navigationSwipeBack(path: Binding<NavigationPath>, resetID: AnyHashable? = nil) -> some View {
        self.modifier(NavigationHistoryModifier(path: path, resetID: resetID))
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
                if let action = self.action, !self.isSuspended {
                    NavigationSwipeTarget(action: action, supportsSwipe: self.settings.swipeToGoBackEnabled) { self.progress = $0 }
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

    @Environment(\.deepColorTheme) private var theme

    private var isArmed: Bool {
        self.progress >= 1
    }

    var body: some View {
        Image(systemName: "chevron.backward")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(self.isArmed ? AnyShapeStyle(.artworkOnAccent) : AnyShapeStyle(.primary))
            .frame(width: Self.diameter, height: Self.diameter)
            .compatGlass(tint: self.isArmed ? self.theme?.accent.color ?? .accentColor : nil, in: .circle)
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

struct NavigationSwipeTarget: NSViewRepresentable {
    let action: NavigationSwipeBackAction
    var isStackRoot = false
    var supportsSwipe = true
    let onProgress: (@MainActor (CGFloat?) -> Void)?

    func makeNSView(context: Context) -> NavigationSwipeTargetView {
        let view = NavigationSwipeTargetView(frame: .zero)
        self.updateNSView(view, context: context)
        NavigationSwipeMonitor.shared.register(view)
        return view
    }

    func updateNSView(_ view: NavigationSwipeTargetView, context _: Context) {
        view.isStackRoot = self.isStackRoot
        view.supportsSwipe = self.supportsSwipe && !self.isStackRoot
        (view.action, view.onProgress) = (self.action, self.onProgress)
    }

    static func dismantleNSView(_ view: NavigationSwipeTargetView, coordinator _: ()) {
        view.onProgress?(nil)
        NavigationSwipeMonitor.shared.unregister(view)
    }
}

final class NavigationSwipeTargetView: NSView {
    var isStackRoot = false
    var supportsSwipe = true
    var action: NavigationSwipeBackAction?
    var onProgress: (@MainActor (CGFloat?) -> Void)?

    var canGoBack: Bool {
        self.action?.canGoBack() ?? false
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    func contains(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, !self.isHiddenOrHasHiddenAncestor else { return false }
        return self.bounds.contains(self.convert(event.locationInWindow, from: nil))
    }
}
