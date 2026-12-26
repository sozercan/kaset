import SwiftUI

struct YouTubePlayerBar: View {
    private static let fullVideoDetailsWidth: CGFloat = 294
    private static let compactVideoDetailsWidth: CGFloat = 141
    private static let optionButtonSlotWidth = PlayerBarLayout.iconButtonSize + PlayerBarLayout.buttonSpacing
    private static let baseHiddenVideoDetailsBreakpoint: CGFloat = 614
    private static let hiddenDetailsLeadingInset: CGFloat = 16

    @Environment(\.mainWindowScale) private var scale
    @Environment(AuthService.self) private var authService
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    private let isDetachedWindow: Bool
    private let onVolumeOverlayChange: ((Bool) -> Void)?

    @Namespace private var playerNamespace

    @State private var settings = SettingsManager.shared
    @State private var showsVolumeOverlay = false
    @State private var chapterPreviewMarker: PlayerBarProgressMarker?

    init(isDetachedWindow: Bool, onVolumeOverlayChange: ((Bool) -> Void)? = nil) {
        self.isDetachedWindow = isDetachedWindow
        self.onVolumeOverlayChange = onVolumeOverlayChange
    }

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            GeometryReader { proxy in
                self.barContent(width: proxy.size.width)
            }
            .frame(maxWidth: .infinity)
            .frame(height: self.barHeight)
            .deepColorText()
            .compatGlass(in: .capsule)
            .compatGlassID("youtubePlayerBar", in: self.playerNamespace)
        }
        .padding(.horizontal, self.scale.scaled(16))
        .padding(.bottom, self.scale.scaled(YouTubeInlineControlsVisibility.bottomPadding))
        .background(alignment: .bottom) {
            PlayerBarUnderlay()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onChange(of: self.currentSeekIdentity) { _, _ in
            self.chapterPreviewMarker = nil
        }
        .onChange(of: self.canSeek) { _, _ in
            self.chapterPreviewMarker = nil
        }
        .onChange(of: self.showsVolumeOverlay) { _, isPresented in self.onVolumeOverlayChange?(isPresented) }
    }

    private var barHeight: CGFloat {
        self.scale.scaled(YouTubeInlineControlsVisibility.barHeight)
    }

    private func barContent(width: CGFloat) -> some View {
        let usesCompactDetails = width <= self.scale.scaled(PlayerBarLayout.compactDetailsBreakpoint)
        let hidesDetails = width <= self.hiddenVideoDetailsBreakpoint
        let spacing = self.scale.scaled(10)
        let optionsWidth = self.scale.scaled(PlayerBarLayout.playbackOptionsWidth(visibleCount: self.visibleOptionCount))
        let spareWidth = max(0, width - optionsWidth - spacing - self.transportWidth)
        return HStack(spacing: spacing) {
            if !hidesDetails {
                YouTubePlayerBarVideoDetails(
                    usesCompactDetails: usesCompactDetails,
                    chapterPreviewMarker: self.chapterPreviewMarker,
                    showsLike: self.hasPersonalAccount && self.isVisible(.like),
                    showsDislike: self.hasPersonalAccount && self.isVisible(.dislike)
                ) {
                    self.customizationMenu
                }
                .frame(width: self.scale.scaled(usesCompactDetails ? Self.compactVideoDetailsWidth : Self.fullVideoDetailsWidth), height: self.barHeight)
            }

            self.progressSection
                .padding(.leading, hidesDetails ? min(spareWidth, self.scale.scaled(Self.hiddenDetailsLeadingInset)) : 0)
                .frame(maxWidth: .infinity)
                .frame(height: self.barHeight)

            self.optionsSection
                .frame(width: optionsWidth, height: self.barHeight)
        }
    }

    private var progressSection: some View {
        ZStack(alignment: .top) {
            Group {
                if self.youtubePlayer.isShowingAd {
                    PlayerBarAdIndicator()
                } else {
                    YouTubePlayerBarTimelineLane(
                        markers: self.canSeek ? YouTubeChapterProgress.markers(chapters: self.youtubePlayer.options.chapters, duration: self.youtubePlayer.duration) : [],
                        segments: self.canSeek ? YouTubeChapterProgress.segments(chapters: self.youtubePlayer.options.chapters, duration: self.youtubePlayer.duration) : [],
                        isLive: self.isLive,
                        canSeek: self.canSeek,
                        controlsWidth: self.transportWidth,
                        onMarkerPreviewChange: { self.chapterPreviewMarker = $0 }
                    )
                }
            }
            .padding(.top, self.scale.scaled(18))
            .zIndex(1)

            YouTubePlayerBarTransportControls(
                hiddenControls: self.settings.hiddenYouTubePlayerBarControls,
                isLive: self.isLive,
                canSeek: self.canSeek,
                playerNamespace: self.playerNamespace,
                showsVolumeOverlay: self.$showsVolumeOverlay
            )
            .contextMenu {
                self.customizationMenu
            }
            .padding(.top, self.scale.scaled(2))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var optionsSection: some View {
        if self.visibleOptionCount > 0 {
            YouTubePlayerBarOptionButtons(
                showsWatchLater: self.hasPersonalAccount && self.isVisible(.watchLater),
                showsFloatOnTop: self.showsFloatOnTopControl
            )
            .contextMenu {
                self.customizationMenu
            }
        } else {
            Color.clear
                .accessibilityHidden(true)
        }
    }

    private var customizationMenu: some View {
        PlayerBarCustomizationMenu(hiddenControls: self.$settings.hiddenYouTubePlayerBarControls) { control in
            if control == .volume {
                self.showsVolumeOverlay = false
            }
        }
    }

    private var currentSeekIdentity: String {
        self.youtubePlayer.currentVideo?.videoId ?? "none"
    }

    private var isLive: Bool {
        self.youtubePlayer.currentVideo?.isLive == true
    }

    private var canSeek: Bool {
        self.youtubePlayer.duration > 0 && !self.youtubePlayer.isShowingAd && !self.isLive
    }

    private var hasPersonalAccount: Bool {
        self.authService.hasPersonalAccount
    }

    private func isVisible(_ control: YouTubePlayerBarControl) -> Bool {
        !self.settings.hiddenYouTubePlayerBarControls.contains(control)
    }

    private var visibleOptionCount: Int {
        Self.visibleOptionCount(
            hiddenControls: self.settings.hiddenYouTubePlayerBarControls,
            showsFloatOnTopControl: self.showsFloatOnTopControl,
            showsWatchLaterControl: self.hasPersonalAccount
        )
    }

    private var showsFloatOnTopControl: Bool {
        Self.shouldShowFloatOnTopControl(
            isDetachedWindow: self.isDetachedWindow,
            surfaceLocation: self.youtubePlayer.surfaceLocation,
            isFullscreenOrTransitioning: self.youtubePlayer.isWindowFullscreen
        )
    }

    private var hiddenVideoDetailsBreakpoint: CGFloat {
        Self.hiddenVideoDetailsBreakpoint(showsFloatOnTopControl: self.showsFloatOnTopControl, scale: self.scale)
    }

    private var transportWidth: CGFloat {
        Self.transportWidth(hiddenControls: self.settings.hiddenYouTubePlayerBarControls, isLive: self.isLive, scale: self.scale)
    }
}

extension YouTubePlayerBar {
    static func shouldShowFloatOnTopControl(
        isDetachedWindow: Bool,
        surfaceLocation: YouTubePlayerService.SurfaceLocation,
        isFullscreenOrTransitioning: Bool
    ) -> Bool {
        isDetachedWindow && YouTubeVideoWindowLevelPolicy.canToggleFloatOnTop(
            isFloating: surfaceLocation == .floating,
            isFullscreenOrTransitioning: isFullscreenOrTransitioning
        )
    }

    static func hiddenVideoDetailsBreakpoint(showsFloatOnTopControl: Bool, scale: MainWindowScale = .standard) -> CGFloat {
        scale.scaled(self.baseHiddenVideoDetailsBreakpoint + (showsFloatOnTopControl ? self.optionButtonSlotWidth : 0))
    }

    static func transportWidth(hiddenControls: Set<YouTubePlayerBarControl>, isLive: Bool, scale: MainWindowScale) -> CGFloat {
        let controls: [YouTubePlayerBarControl] = isLive ? [.volume] : [.seekBackward, .seekForward, .volume]
        let count = 1 + controls.count { !hiddenControls.contains($0) }
        return scale.scaled(PlayerBarLayout.buttonGroupWidth(count))
    }

    static func visibleOptionCount(
        hiddenControls: Set<YouTubePlayerBarControl>,
        showsFloatOnTopControl: Bool,
        showsWatchLaterControl: Bool
    ) -> Int {
        let visibleOptions = YouTubePlayerBarControl.options.count { control in
            !hiddenControls.contains(control) && (control != .watchLater || showsWatchLaterControl)
        }
        return visibleOptions + (showsFloatOnTopControl ? 1 : 0)
    }
}

extension AccessibilityID.YouTubeContent {
    static let watchPlayPause = "youtubeContent.watchPlayPause"
    static let watchLikeButton = "youtubeContent.watchLikeButton"
    static let watchDislikeButton = "youtubeContent.watchDislikeButton"
    static let watchLaterButton = "youtubeContent.watchLaterButton"
    static let watchPictureInPicture = "youtubeContent.watchPictureInPicture"
    static let watchFullView = "youtubeContent.watchFullView"
    static let captionsButton = "youtubeContent.captionsButton"
    static let qualityButton = "youtubeContent.qualityButton"
    static let audioTrackMenu = "youtubeContent.audioTrackMenu"
    static let playbackSpeedButton = "youtubeContent.playbackSpeedButton"
}
