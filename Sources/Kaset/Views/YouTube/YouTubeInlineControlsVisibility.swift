import CoreGraphics

enum YouTubeInlineControlsVisibility {
    static let idleDelay: Duration = .seconds(3)

    static let barHeight: CGFloat = 52
    static let bottomPadding: CGFloat = 8
    static let controlsRegionHeight = barHeight + bottomPadding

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
        bottomInset: CGFloat = 0,
        scale: MainWindowScale = .standard
    ) -> Bool {
        guard let visibleBounds else { return true }
        return visibleBounds.minY <= videoSize.height - scale.scaled(self.controlsRegionHeight) + 1
            && visibleBounds.maxY + bottomInset >= videoSize.height - 1
    }
}
