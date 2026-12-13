import CoreGraphics

enum YouTubeInlineControlsVisibility {
    static let idleDelay: Duration = .seconds(3)

    static let controlsRegionHeight: CGFloat = 60

    static func shouldShow(
        isPlaying: Bool,
        isRecentlyActive: Bool,
        isPointerOverControls: Bool,
        isControlPopupOpen: Bool,
        isAssistiveNavigationActive: Bool
    ) -> Bool {
        !isPlaying
            || isRecentlyActive
            || isPointerOverControls
            || isControlPopupOpen
            || isAssistiveNavigationActive
    }

    static func isControlsRegionVisible(
        videoSize: CGSize,
        visibleBounds: CGRect?,
        bottomInset: CGFloat = 0
    ) -> Bool {
        guard let visibleBounds else { return true }
        return visibleBounds.minY <= videoSize.height - self.controlsRegionHeight + 1
            && visibleBounds.maxY + bottomInset >= videoSize.height - 1
    }
}
