import CoreGraphics

enum PlayerBarLayout {
    private static let sidebarWidth: CGFloat = 220
    private static let contentHorizontalPadding: CGFloat = 32
    private static let compactBreakpointTolerance: CGFloat = 8
    private static let iconButtonSize: CGFloat = 28
    private static let playbackOptionsSpacing: CGFloat = 6
    private static let playbackOptionsTrailingPadding: CGFloat = 12
    private static let emptyPlaybackOptionsWidth: CGFloat = 2

    static let compactDetailsBreakpoint: CGFloat = MainWindowLayout.minimumWidth
        - sidebarWidth
        - contentHorizontalPadding
        + compactBreakpointTolerance

    static func playbackOptionsWidth(visibleCount: Int) -> CGFloat {
        guard visibleCount > 0 else { return self.emptyPlaybackOptionsWidth }
        let count = CGFloat(visibleCount)
        return count * Self.iconButtonSize
            + (count - 1) * Self.playbackOptionsSpacing
            + Self.playbackOptionsTrailingPadding
    }
}
