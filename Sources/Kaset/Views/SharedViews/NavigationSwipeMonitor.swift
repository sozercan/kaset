import AppKit

@MainActor
final class NavigationSwipeMonitor {
    static let shared = NavigationSwipeMonitor()

    private var targets: [WeakTarget] = []
    private var monitor: Any?
    private var consumedMouseButtons: Set<Int> = []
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
        self.monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .swipe, .otherMouseDown, .otherMouseUp]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        switch event.type {
        case .otherMouseDown:
            self.handleMouseDown(buttonNumber: event.buttonNumber, modifierFlags: event.modifierFlags, window: event.window)
        case .otherMouseUp:
            self.consumedMouseButtons.remove(event.buttonNumber) != nil
        case .swipe:
            self.handleThreeFingerSwipe(event)
        case .scrollWheel:
            self.handleScroll(event)
        default:
            false
        }
    }

    func handleMouseDown(buttonNumber: Int, modifierFlags: NSEvent.ModifierFlags, window: NSWindow?) -> Bool {
        self.consumedMouseButtons.remove(buttonNumber)
        guard let direction = NavigationMouseButton.direction(buttonNumber: buttonNumber, modifierFlags: modifierFlags),
              let window, window.attachedSheet == nil,
              let action = self.mouseTarget(in: window)?.action,
              direction == .back ? action.canGoBack() : action.canGoForward() else { return false }
        self.activeTarget?.onProgress?(nil)
        self.activeTarget = nil
        self.tracker = NavigationSwipeTracker()
        self.consumedMouseButtons.insert(buttonNumber)
        if direction == .back { action.goBack() } else { action.goForward() }
        return true
    }

    private func mouseTarget(in window: NSWindow) -> NavigationSwipeTargetView? {
        let visible = self.targets.reversed().compactMap(\.view).filter { $0.window === window && !$0.isHiddenOrHasHiddenAncestor }
        return visible.first { !$0.isStackRoot } ?? visible.first
    }

    private func handleThreeFingerSwipe(_ event: NSEvent) -> Bool {
        let followsTrackedSwipe = self.lastTrackedBack.map { ContinuousClock.now - $0 < .seconds(1) } ?? false
        guard event.deltaX < 0, !self.tracker.isTracking, !followsTrackedSwipe, let target = self.target(for: event)
        else { return false }
        target.action?.goBack()
        return true
    }

    private func handleScroll(_ event: NSEvent) -> Bool {
        if event.momentumPhase != [] {
            let swallows = self.swallowsMomentum
            if !event.momentumPhase.isDisjoint(with: [.ended, .cancelled]) {
                self.swallowsMomentum = false
            }
            return swallows
        }
        guard NSEvent.isSwipeTrackingFromScrollEventsEnabled, event.hasPreciseScrollingDeltas, let phase = Self.phase(of: event)
        else { return false }
        if phase == .began {
            (self.swallowsMomentum, self.contentSawGesture) = (false, false)
            self.activeTarget = self.target(for: event)
        }
        guard let target = self.activeTarget else { return false }
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let canGoBack = phase == .began && target.canGoBack && !Self.scrollRoomExists(under: event)
        let outcome = self.tracker.handle(phase, dx: event.scrollingDeltaX * sign, dy: event.scrollingDeltaY, canGoBack: canGoBack)
        return self.apply(outcome, to: target)
    }

    private func apply(_ outcome: NavigationSwipeTracker.Outcome, to target: NavigationSwipeTargetView) -> Bool {
        if case let .tracking(progress) = outcome {
            target.onProgress?(progress)
            return true
        }
        guard outcome != .passThrough else {
            self.contentSawGesture = true
            return false
        }
        target.onProgress?(nil)
        (self.swallowsMomentum, self.activeTarget) = (true, nil)
        guard outcome == .completed else { return !self.contentSawGesture }
        target.action?.goBack()
        self.lastTrackedBack = .now
        return true
    }

    private func target(for event: NSEvent) -> NavigationSwipeTargetView? {
        self.targets
            .compactMap(\.view)
            .filter { $0.supportsSwipe && $0.contains(event) && $0.canGoBack }
            .min { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }

    private static func phase(of event: NSEvent) -> NavigationSwipeTracker.Phase? {
        let phases: [(NSEvent.Phase, NavigationSwipeTracker.Phase)] = [(.began, .began), (.changed, .changed), (.ended, .ended), (.cancelled, .cancelled)]
        return phases.first { event.phase.contains($0.0) }?.1
    }

    private static func scrollRoomExists(under event: NSEvent) -> Bool {
        guard let contentView = event.window?.contentView else { return false }
        return Self.scrollRoomExists(in: contentView, at: event.locationInWindow, towardLeadingEdge: event.isDirectionInvertedFromDevice)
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
