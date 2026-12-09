import AppKit
import SwiftUI

@MainActor
enum YouTubeVideoWindowLevelPolicy {
    static let requiredCollectionBehavior: NSWindow.CollectionBehavior = [
        .managed,
        .participatesInCycle,
        .fullScreenPrimary,
    ]

    static func windowedLevel(isPinned: Bool) -> NSWindow.Level {
        isPinned ? .floating : .normal
    }

    static func canApplyLiveChange(isFullscreenOrTransitioning: Bool) -> Bool {
        !isFullscreenOrTransitioning
    }

    static func canToggleFloatOnTop(
        isFloating: Bool,
        isFullscreenOrTransitioning: Bool
    ) -> Bool {
        isFloating && !isFullscreenOrTransitioning
    }

    static func shouldShowChrome(
        isWindowHovered: Bool,
        isVolumeOverlayPresented: Bool
    ) -> Bool {
        isWindowHovered || isVolumeOverlayPresented
    }

    static func collectionBehavior(
        preserving current: NSWindow.CollectionBehavior
    ) -> NSWindow.CollectionBehavior {
        var behavior = current
        behavior.remove(.transient)
        behavior.remove(.stationary)
        behavior.remove(.ignoresCycle)
        behavior.formUnion(self.requiredCollectionBehavior)
        return behavior
    }

    static func configureCollectionBehavior(of window: NSWindow) {
        window.collectionBehavior = self.collectionBehavior(preserving: window.collectionBehavior)
    }

    static func applyWindowedLevel(isPinned: Bool, to window: NSWindow) {
        window.level = self.windowedLevel(isPinned: isPinned)
    }
}
