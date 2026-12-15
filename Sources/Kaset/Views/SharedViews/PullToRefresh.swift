import SwiftUI

struct PullToRefreshState: Equatable {
    enum Phase: Equatable {
        case idle
        case pulling
        case armed
        case refreshing
        case settling
    }

    static let threshold: CGFloat = 64
    static let disarmThreshold: CGFloat = 48
    private static let restTolerance: CGFloat = 0.5

    private(set) var pullDistance: CGFloat = 0
    private(set) var phase = Phase.idle

    var progress: CGFloat {
        self.isArmed ? 1 : min(self.pullDistance / Self.threshold, 1)
    }

    var isArmed: Bool {
        self.phase == .armed
    }

    var isRefreshing: Bool {
        self.phase == .refreshing || self.phase == .settling
    }

    var showsIndicator: Bool {
        self.phase != .idle
    }

    private var isAtRest: Bool {
        self.pullDistance <= Self.restTolerance
    }

    static func normalizedPullDistance(contentOffsetY: CGFloat, topInset: CGFloat) -> CGFloat {
        max(0, -(contentOffsetY + topInset))
    }

    mutating func update(pullDistance: CGFloat, isInteracting: Bool) {
        self.pullDistance = max(0, pullDistance)
        if self.isAtRest, self.phase != .refreshing {
            self.phase = .idle
            return
        }
        switch self.phase {
        case .idle, .pulling:
            if isInteracting {
                self.phase = self.pullDistance >= Self.threshold ? .armed : .pulling
            }
        case .armed:
            if isInteracting, self.pullDistance < Self.disarmThreshold {
                self.phase = .pulling
            }
        case .refreshing, .settling:
            break
        }
    }

    mutating func release(pullDistance: CGFloat) -> Bool {
        guard !self.isRefreshing else { return false }
        self.update(pullDistance: pullDistance, isInteracting: true)
        guard self.isArmed else { return false }
        self.phase = .refreshing
        return true
    }

    mutating func beginRefreshing() -> Bool {
        guard !self.isRefreshing else { return false }
        self.pullDistance = 0
        self.phase = .refreshing
        return true
    }

    mutating func finishRefreshing() {
        guard self.isRefreshing else { return }
        self.phase = self.isAtRest ? .idle : .settling
    }
}

private struct PullToRefreshModifier: ViewModifier {
    let action: @MainActor () async -> Void
    @State private var state = PullToRefreshState()
    @State private var isInteracting = false

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.always, axes: .vertical)
            .onScrollGeometryChange(for: CGFloat.self, of: Self.pullDistance) { _, pullDistance in
                self.state.update(pullDistance: pullDistance, isInteracting: self.isInteracting)
            }
            .onScrollPhaseChange { oldPhase, newPhase, context in
                self.phaseChanged(from: oldPhase, to: newPhase, pullDistance: Self.pullDistance(context.geometry))
            }
            .accessibilityAction(named: Text("Refresh")) {
                if self.state.beginRefreshing() {
                    self.startRefresh()
                }
            }
            .overlay(alignment: .top) {
                if self.state.showsIndicator {
                    self.indicator
                }
            }
    }

    private var indicator: some View {
        Group {
            if self.state.isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(self.state.isArmed ? .primary : .secondary)
                    .rotationEffect(.degrees(self.state.progress * 180))
            }
        }
        .frame(width: 28, height: 28)
        .compatGlass(in: .circle)
        .padding(.top, 8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func pullDistance(_ geometry: ScrollGeometry) -> CGFloat {
        PullToRefreshState.normalizedPullDistance(contentOffsetY: geometry.contentOffset.y, topInset: geometry.contentInsets.top)
    }

    private static func isUserInteracting(_ phase: ScrollPhase) -> Bool {
        phase == .tracking || phase == .interacting
    }

    private func phaseChanged(from oldPhase: ScrollPhase, to newPhase: ScrollPhase, pullDistance: CGFloat) {
        let isInteracting = Self.isUserInteracting(newPhase)
        defer { self.isInteracting = isInteracting }
        guard Self.isUserInteracting(oldPhase), !isInteracting else {
            self.state.update(pullDistance: pullDistance, isInteracting: isInteracting)
            return
        }
        if self.state.release(pullDistance: pullDistance) {
            self.startRefresh()
        }
    }

    private func startRefresh() {
        Task { @MainActor in
            await self.action()
            self.state.finishRefreshing()
        }
    }
}

extension View {
    func pullToRefresh(action: @escaping @MainActor () async -> Void) -> some View {
        self.modifier(PullToRefreshModifier(action: action))
    }
}
