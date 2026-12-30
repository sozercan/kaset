import AppKit
import SwiftUI

@MainActor
final class HomeItemShelfView: NSView {
    struct Configuration {
        var items: [HomeSectionItem] = []
        var isChart = false
        var accessibilityLabel = ""
        var actions = HomeItemShelfActions(activate: { _ = $0 }, playPlaylist: { _ in nil }, contextMenu: nil)
        var environment = EnvironmentValues()

        var isRightToLeft: Bool {
            self.environment.layoutDirection == .rightToLeft
        }

        var layoutKey: [String] {
            self.items.map { "\($0.id)@\(HomeItemCard.width(for: $0))" } + ["\(self.isChart)", "\(self.isRightToLeft)"]
        }
    }

    static let itemSpacing: CGFloat = 16
    static let pageFraction: CGFloat = 0.85

    let scrollView = NSScrollView()
    let leftArrow = HomeItemShelfArrowView(side: .left)
    let rightArrow = HomeItemShelfArrowView(side: .right)
    private let documentView = HomeItemShelfDocumentView()
    private let contentInset: CGFloat
    private(set) var cells: [HomeItemCell] = []
    private var configuration = Configuration()
    private var observers: [NSObjectProtocol] = []
    private var likeObservation: UUID?
    private var observedSongIDs: [String] = []
    private var viewportWidth: CGFloat = 0
    private var leadingOffset: CGFloat = 0
    private var isLayingOutCells = false
    private var hasReportedOverflow = false
    private var isHovering = false

    init(contentInset: CGFloat) {
        self.contentInset = contentInset
        super.init(frame: .zero)
        self.documentView.shelf = self
        self.scrollView.documentView = self.documentView
        self.scrollView.hasHorizontalScroller = false
        self.scrollView.hasVerticalScroller = false
        self.scrollView.horizontalScrollElasticity = .allowed
        self.scrollView.verticalScrollElasticity = .none
        self.scrollView.usesPredominantAxisScrolling = true
        self.scrollView.drawsBackground = false
        self.scrollView.contentView.postsBoundsChangedNotifications = true
        self.scrollView.contentView.postsFrameChangedNotifications = true
        self.addSubview(self.scrollView)
        for arrow in [self.leftArrow, self.rightArrow] {
            arrow.shelf = self
            self.addSubview(arrow)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override var isFlipped: Bool {
        true
    }

    func installObservers() {
        guard self.observers.isEmpty else { return }
        self.observers = [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: self.scrollView.contentView, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.scrollGeometryDidChange() }
            }
        }
        self.scrollGeometryDidChange()
        self.observeLikes(force: true)
    }

    func removeObservers() {
        self.observers.forEach(NotificationCenter.default.removeObserver)
        self.observers = []
        self.likeObservation = nil
        self.observedSongIDs = []
    }

    func apply(_ configuration: Configuration) {
        let scale = configuration.environment.mainWindowScale
        let previousScale = self.configuration.environment.mainWindowScale
        let structureChanged = scale != previousScale || configuration.layoutKey != self.configuration.layoutKey
        if scale != previousScale {
            self.leadingOffset *= scale.factor / previousScale.factor
            self.needsLayout = true
        }
        if configuration.isRightToLeft != self.configuration.isRightToLeft { self.leadingOffset = 0 }
        self.configuration = configuration
        for arrow in [self.leftArrow, self.rightArrow] {
            arrow.configure(shelfLabel: configuration.accessibilityLabel, usesLegacyMaterial: configuration.environment.usesLegacyMacOS15UI)
        }
        if structureChanged {
            self.rebuildCells()
        } else {
            self.configureCells()
        }
    }

    func activate(_ index: Int) {
        guard self.configuration.items.indices.contains(index) else { return }
        self.configuration.actions.activate(self.configuration.items[index])
    }

    func page(_ direction: CarouselShelfDirection) {
        let clipView = self.scrollView.contentView
        let visible = clipView.bounds
        let maxX = max(0, self.documentView.frame.width - visible.width)
        let offset = self.configuration.isRightToLeft ? maxX - visible.minX : visible.minX
        let step = max(1, visible.width * Self.pageFraction) * (direction == .leading ? -1 : 1)
        let clamped = min(max(offset + step, 0), maxX)
        let target = NSPoint(x: self.configuration.isRightToLeft ? maxX - clamped : clamped, y: visible.minY)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            clipView.animator().setBoundsOrigin(target)
            self.scrollView.reflectScrolledClipView(clipView)
        }
    }

    func page(fromArrowAt side: HomeItemShelfArrowView.Side) {
        self.page(CarouselShelfDirection(isLeft: side == .left, in: self.configuration.environment.layoutDirection))
    }

    func setHovering(_ hovering: Bool) {
        guard hovering != self.isHovering else { return }
        self.isHovering = hovering
        self.updateArrowProminence()
    }

    func updateArrowProminence() {
        let prominent = self.isHovering || self.leftArrow.isFocused || self.rightArrow.isFocused
        self.leftArrow.setShelfProminent(prominent)
        self.rightArrow.setShelfProminent(prominent)
    }

    override func layout() {
        super.layout()
        self.scrollView.frame = self.bounds
        let size = HomeItemShelfArrowView.size
        let y = (min(self.bounds.height, self.configuration.environment.mainWindowScale.scaled(HomeItemCell.artworkHeight)) - size) / 2
        self.leftArrow.frame = NSRect(x: self.contentInset + 4, y: y, width: size, height: size)
        self.rightArrow.frame = NSRect(x: self.bounds.width - self.contentInset - 4 - size, y: y, width: size, height: size)
    }

    override func scrollWheel(with event: NSEvent) {
        self.documentView.scrollWheel(with: event)
    }

    private func rebuildCells() {
        while self.cells.count > self.configuration.items.count {
            self.cells.removeLast().removeFromSuperview()
        }
        while self.cells.count < self.configuration.items.count {
            let cell = HomeItemCell(frame: .zero)
            self.documentView.addSubview(cell)
            self.cells.append(cell)
        }
        self.documentView.clearHover()
        self.configureCells()
        self.layoutCells()
        self.updateOverflow()
        self.documentView.refreshHoverFromMouseLocation()
    }

    private func configureCells() {
        let configuration = self.configuration
        let allowsLikeActions = configuration.environment[AuthService.self]?.hasPersonalAccount == true
        for (index, item) in configuration.items.enumerated() {
            let cell = self.cells[index]
            cell.configure(HomeItemCard(
                item: item,
                rank: configuration.isChart ? index + 1 : nil,
                allowsLikeActions: allowsLikeActions,
                playlistPlayAction: configuration.actions.playPlaylist(item),
                environment: configuration.environment
            ))
            cell.activateAction = { [weak self] in self?.activate(index) }
            cell.menuProvider = configuration.actions.contextMenu.map { menu in
                { NSHostingMenu(rootView: menu(item).environment(\.self, configuration.environment)) }
            }
        }
        self.observeLikes(force: false)
    }

    private func layoutCells() {
        self.isLayingOutCells = true
        defer { self.isLayingOutCells = false }
        let clipView = self.scrollView.contentView
        self.viewportWidth = clipView.bounds.width
        let scale = self.configuration.environment.mainWindowScale
        let height = scale.scaled(HomeItemCell.height)
        let spacing = scale.scaled(Self.itemSpacing).rounded()
        let widths = self.cells.map { $0.card?.width ?? 0 }
        let contentWidth = widths.reduce(0, +) + CGFloat(max(widths.count - 1, 0)) * spacing + 2 * self.contentInset
        let documentWidth = max(widths.isEmpty ? 0 : contentWidth, self.viewportWidth)
        var position = self.contentInset
        for (cell, width) in zip(self.cells, widths) {
            let x = self.configuration.isRightToLeft ? documentWidth - position - width : position
            cell.frame = NSRect(x: x, y: 0, width: width, height: height)
            position += width + spacing
        }
        self.documentView.frame = NSRect(x: 0, y: 0, width: documentWidth, height: height)
        let maxX = max(0, documentWidth - self.viewportWidth)
        self.leadingOffset = min(max(self.leadingOffset, 0), maxX)
        let x = self.configuration.isRightToLeft ? maxX - self.leadingOffset : self.leadingOffset
        clipView.scroll(to: NSPoint(x: x, y: clipView.bounds.minY))
        self.scrollView.reflectScrolledClipView(clipView)
    }

    private func scrollGeometryDidChange() {
        guard !self.isLayingOutCells else { return }
        let visible = self.scrollView.contentView.bounds
        if visible.width != self.viewportWidth {
            self.layoutCells()
        } else {
            let maxX = max(0, self.documentView.frame.width - visible.width)
            let offset = self.configuration.isRightToLeft ? maxX - visible.minX : visible.minX
            self.leadingOffset = min(max(offset, 0), maxX)
        }
        self.updateOverflow()
        self.documentView.refreshHoverFromMouseLocation()
    }

    private func updateOverflow() {
        let visible = self.scrollView.contentView.bounds
        guard visible.width > 0 else { return }
        let showsLeft = visible.minX > 1
        let showsRight = self.documentView.frame.width - visible.maxX > 1
        self.leftArrow.setVisible(showsLeft, animated: self.hasReportedOverflow)
        self.rightArrow.setVisible(showsRight, animated: self.hasReportedOverflow)
        self.hasReportedOverflow = true
        if self.leftArrow.isFocused, !showsLeft, showsRight {
            self.window?.makeFirstResponder(self.rightArrow)
        } else if self.rightArrow.isFocused, !showsRight, showsLeft {
            self.window?.makeFirstResponder(self.leftArrow)
        }
    }

    private func observeLikes(force: Bool) {
        let songs = self.configuration.items.compactMap { item -> Song? in
            if case let .song(song) = item {
                song
            } else {
                nil
            }
        }
        self.pushLikedState()
        guard force || songs.map(\.id) != self.observedSongIDs else { return }
        self.observedSongIDs = songs.map(\.id)
        let token = UUID()
        self.likeObservation = token
        guard !songs.isEmpty else { return }
        withObservationTracking {
            songs.forEach { _ = SongLikeStatusManager.shared.isLiked($0) }
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.likeObservation == token else { return }
                self.observeLikes(force: true)
            }
        }
    }

    private func pushLikedState() {
        for (cell, item) in zip(self.cells, self.configuration.items) {
            if case let .song(song) = item {
                cell.setLiked(SongLikeStatusManager.shared.isLiked(song))
            }
        }
    }
}
