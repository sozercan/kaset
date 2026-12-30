import CoreGraphics

enum PlayerBarLayout {
    private static let sidebarWidth: CGFloat = 220
    private static let contentHorizontalPadding: CGFloat = 32
    private static let compactBreakpointTolerance: CGFloat = 8
    static let iconButtonSize: CGFloat = 28
    private static let playbackOptionsTrailingPadding: CGFloat = 12
    private static let emptyPlaybackOptionsWidth: CGFloat = 2

    static let buttonSpacing: CGFloat = 6
    static let compactDetailsBreakpoint: CGFloat = MainWindowLayout.minimumWidth
        - sidebarWidth
        - contentHorizontalPadding
        + compactBreakpointTolerance

    static func playbackOptionsWidth(visibleCount: Int) -> CGFloat {
        guard visibleCount > 0 else { return self.emptyPlaybackOptionsWidth }
        return self.buttonGroupWidth(visibleCount) + self.playbackOptionsTrailingPadding
    }

    static func buttonGroupWidth(_ count: Int) -> CGFloat {
        CGFloat(count) * self.iconButtonSize + CGFloat(count - 1) * self.buttonSpacing
    }

    static func fittedScale(_ scale: MainWindowScale, minimumWidth: CGFloat, availableWidth: CGFloat) -> MainWindowScale {
        var fitted = scale
        while fitted.scaled(minimumWidth) > availableWidth, let smaller = fitted.smaller {
            fitted = smaller
        }
        return fitted
    }

    struct MusicRow {
        static let spacing: CGFloat = 10
        private static let transportOptions: [PlayerBarControl] = [.mixTracks, .airPlay, .shuffle, .repeat, .volume, .playbackDetails]

        let isCompact: Bool
        let detailsWidth: CGFloat
        let options: [PlayerBarControl]
        let optionsWidth: CGFloat
        let scale: MainWindowScale

        init(availableWidth: CGFloat, hiddenControls: Set<PlayerBarControl>, hasMixTracks: Bool, scale: MainWindowScale = .standard) {
            self.isCompact = availableWidth <= scale.scaled(PlayerBarLayout.compactDetailsBreakpoint)
            let detailsWidth: CGFloat = self.isCompact ? 152 : 234
            self.options = PlayerBarControl.playbackOptions.filter { !hiddenControls.contains($0) }
            let optionsWidth = PlayerBarLayout.playbackOptionsWidth(visibleCount: self.options.count)
            let transportCount = 3 + Self.transportOptions.count { control in
                !hiddenControls.contains(control) && (control != .mixTracks || hasMixTracks)
            }
            let transportWidth = PlayerBarLayout.buttonGroupWidth(transportCount)
            let minimumWidth = detailsWidth + transportWidth + optionsWidth + 2 * Self.spacing
            self.scale = PlayerBarLayout.fittedScale(scale, minimumWidth: minimumWidth, availableWidth: availableWidth)
            self.detailsWidth = self.scale.scaled(detailsWidth)
            self.optionsWidth = self.scale.scaled(optionsWidth)
        }
    }
}
