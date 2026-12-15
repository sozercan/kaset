import AppKit

@MainActor
final class HomeItemShelfDocumentView: NSView {
    private enum PressTarget: Equatable {
        case card(Int)
        case like(Int)
    }

    private enum ScrollTarget {
        case shelf
        case page
    }

    private enum ScrollRoute {
        case undecided([NSEvent])
        case decided(ScrollTarget)
    }

    weak var shelf: HomeItemShelfView?
    private var trackingArea: NSTrackingArea?
    private var hoveredIndex: Int?
    private var pressTarget: PressTarget?
    private var scrollRoute = ScrollRoute.undecided([])

    override var isFlipped: Bool {
        true
    }

    private var cells: [HomeItemCell] {
        self.shelf?.cells ?? []
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if self.window == nil {
            self.updateHover(at: nil)
        } else {
            self.refreshHoverFromMouseLocation()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        self.trackingArea.map(self.removeTrackingArea)
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        self.addTrackingArea(area)
        self.trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        self.updateHover(at: self.convert(event.locationInWindow, from: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        self.updateHover(at: self.convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with _: NSEvent) {
        self.updateHover(at: nil)
    }

    func clearHover() {
        if let hoveredIndex, self.cells.indices.contains(hoveredIndex) {
            self.cells[hoveredIndex].setHovered(false, animated: false)
        }
        self.hoveredIndex = nil
    }

    func refreshHoverFromMouseLocation() {
        guard let window else { return }
        let point = self.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        self.updateHover(at: window.isKeyWindow && self.visibleRect.contains(point) ? point : nil)
    }

    private func updateHover(at point: NSPoint?) {
        self.shelf?.setHovering(point != nil)
        let next = point.flatMap(self.cellIndex(at:))
        guard next != self.hoveredIndex else { return }
        if let hoveredIndex, self.cells.indices.contains(hoveredIndex) {
            self.cells[hoveredIndex].setHovered(false, animated: true)
        }
        self.hoveredIndex = next
        next.map { self.cells[$0].setHovered(true, animated: true) }
    }

    private func cellIndex(at point: NSPoint) -> Int? {
        self.cells.firstIndex { $0.frame.contains(point) }
    }

    private func target(at point: NSPoint) -> PressTarget? {
        guard let index = self.cellIndex(at: point) else { return nil }
        let cell = self.cells[index]
        if let likeFrame = cell.likeButtonFrame, likeFrame.contains(self.convert(point, to: cell)) {
            return .like(index)
        }
        return .card(index)
    }

    override func mouseDown(with event: NSEvent) {
        self.pressTarget = self.target(at: self.convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        defer { self.pressTarget = nil }
        let point = self.convert(event.locationInWindow, from: nil)
        guard event.clickCount == 1, let pressed = self.pressTarget, self.target(at: point) == pressed else { return }
        switch pressed {
        case let .card(index): self.shelf?.activate(index)
        case let .like(index): self.cells[index].toggleLike()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard self.enclosingScrollView?.enclosingScrollView != nil else {
            self.scrollRoute = .undecided([])
            super.scrollWheel(with: event)
            return
        }
        if event.phase.isEmpty, event.momentumPhase.isEmpty {
            self.scrollRoute = .undecided([])
            self.route(event, to: Self.isVertical(event) ? .page : .shelf)
            return
        }
        guard let target = self.decideRoute(for: event) else { return }
        self.route(event, to: target)
        if event.phase.contains(.cancelled) || !event.momentumPhase.isDisjoint(with: [.ended, .cancelled]) {
            self.scrollRoute = .undecided([])
        }
    }

    private func decideRoute(for event: NSEvent) -> ScrollTarget? {
        if event.phase.contains(.mayBegin) {
            self.scrollRoute = .undecided([event])
            return nil
        }
        if event.phase.contains(.began) {
            let pending = if case let .undecided(pending) = self.scrollRoute {
                pending
            } else {
                [NSEvent]()
            }
            self.scrollRoute = .undecided(pending.filter { $0.phase.contains(.mayBegin) })
        }
        switch self.scrollRoute {
        case let .decided(target): return target
        case let .undecided(pending): return self.decide(event, pending: pending)
        }
    }

    private func decide(_ event: NSEvent, pending: [NSEvent]) -> ScrollTarget? {
        let hasDelta = event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0
        let isEnding = !event.phase.isDisjoint(with: [.ended, .cancelled]) || !event.momentumPhase.isDisjoint(with: [.ended, .cancelled])
        guard hasDelta || isEnding else {
            let starts = event.phase.contains(.began) || event.momentumPhase.contains(.began)
            self.scrollRoute = .undecided(starts ? pending + [event] : pending)
            return nil
        }
        let target: ScrollTarget = hasDelta && Self.isVertical(event) ? .page : .shelf
        self.scrollRoute = .decided(target)
        pending.forEach { self.route($0, to: target) }
        return target
    }

    private static func isVertical(_ event: NSEvent) -> Bool {
        abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX)
    }

    private func route(_ event: NSEvent, to target: ScrollTarget) {
        if target == .page, let page = self.enclosingScrollView?.enclosingScrollView {
            page.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}
