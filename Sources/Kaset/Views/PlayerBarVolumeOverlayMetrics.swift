import AppKit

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
    static let receiverSize = CGSize(width: 224, height: 100)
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
            width: layout.frame.width - self.horizontalOutset * 2,
            height: layout.frame.height - self.shadowOutset - self.anchorGap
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
        visibleFrame: NSRect?,
        size: CGSize = contentSize
    ) -> PlayerBarVolumeOverlayPlacement {
        guard let visibleFrame else { return .above }
        let requiredRoom = size.height + Self.anchorGap + Self.screenEdgeInset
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
        visibleFrame: NSRect?,
        size: CGSize = contentSize
    ) -> PlayerBarVolumeOverlayLayout {
        let placement = Self.placement(anchorFrame: anchorFrame, visibleFrame: visibleFrame, size: size)
        let host = CGSize(width: size.width + Self.horizontalOutset * 2, height: size.height + Self.shadowOutset + Self.anchorGap)
        var origin = NSPoint(
            x: anchorFrame.midX - host.width / 2,
            y: placement == .above ? anchorFrame.maxY : anchorFrame.minY - host.height
        )
        if let visibleFrame {
            let bottomOutset = Self.bottomOutset(for: placement)
            origin.x = Self.clamped(
                origin.x,
                lower: visibleFrame.minX + Self.screenEdgeInset - Self.horizontalOutset,
                upper: visibleFrame.maxX - Self.screenEdgeInset - Self.horizontalOutset - size.width
            )
            origin.y = Self.clamped(
                origin.y,
                lower: visibleFrame.minY + Self.screenEdgeInset - bottomOutset,
                upper: visibleFrame.maxY - Self.screenEdgeInset - bottomOutset - size.height
            )
        }
        return PlayerBarVolumeOverlayLayout(
            frame: NSRect(origin: origin, size: host),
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
