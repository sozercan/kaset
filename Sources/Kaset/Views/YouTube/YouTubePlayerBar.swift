import SwiftUI

struct YouTubePlayerBar: View {
    private static let fullVideoDetailsWidth: CGFloat = 294
    private static let compactVideoDetailsWidth: CGFloat = 141
    private static let optionButtonSlotWidth: CGFloat = 28 + 6
    private static let baseHiddenVideoDetailsBreakpoint: CGFloat = 614
    private static let hiddenDetailsLeadingInset: CGFloat = 16

    @Environment(AuthService.self) private var authService
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    private let isDetachedWindow: Bool
    private let onVolumeOverlayChange: ((Bool) -> Void)?

    @Namespace private var playerNamespace

    @State private var settings = SettingsManager.shared
    @State private var showsVolumeOverlay = false
    @State private var chapterPreviewMarker: PlayerBarProgressMarker?
    @State private var chapterCache = YouTubeChapterProgressCache()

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
            .frame(height: 52)
            .compatGlass(in: .capsule)
            .compatGlassID("youtubePlayerBar", in: self.playerNamespace)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(alignment: .bottom) {
            self.playerAreaFade
        }
        .onChange(of: self.currentSeekIdentity) { _, _ in
            self.chapterPreviewMarker = nil
        }
        .onChange(of: self.canSeek) { _, _ in
            self.chapterPreviewMarker = nil
        }
        .onChange(of: self.showsVolumeOverlay) { _, isPresented in self.onVolumeOverlayChange?(isPresented) }
    }

    private func barContent(width: CGFloat) -> some View {
        let usesCompactDetails = width <= PlayerBarLayout.compactDetailsBreakpoint
        let hidesDetails = width <= self.hiddenVideoDetailsBreakpoint
        return HStack(spacing: 10) {
            if !hidesDetails {
                YouTubePlayerBarVideoDetails(
                    usesCompactDetails: usesCompactDetails,
                    chapterPreviewMarker: self.chapterPreviewMarker,
                    showsLike: self.hasPersonalAccount && self.isVisible(.like),
                    showsDislike: self.hasPersonalAccount && self.isVisible(.dislike)
                ) {
                    self.customizationMenu
                }
                .frame(width: usesCompactDetails ? Self.compactVideoDetailsWidth : Self.fullVideoDetailsWidth, height: 52)
            }

            self.progressSection
                .padding(.leading, hidesDetails ? Self.hiddenDetailsLeadingInset : 0)
                .frame(maxWidth: .infinity)
                .frame(height: 52)

            self.optionsSection
                .frame(width: PlayerBarLayout.playbackOptionsWidth(visibleCount: self.visibleOptionCount), height: 52)
        }
    }

    private var playerAreaFade: some View {
        LinearGradient(
            colors: [
                Color(nsColor: .windowBackgroundColor).opacity(0),
                Color(nsColor: .windowBackgroundColor).opacity(0.22),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .padding(.bottom, -8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var progressSection: some View {
        ZStack(alignment: .top) {
            Group {
                if self.youtubePlayer.isShowingAd {
                    PlayerBarAdIndicator()
                } else {
                    let chapterTimeline = self.canSeek
                        ? self.chapterCache.snapshot(
                            chapters: self.youtubePlayer.options.chapters,
                            duration: self.youtubePlayer.duration
                        )
                        : .empty
                    YouTubePlayerBarTimelineLane(
                        markers: chapterTimeline.markers,
                        segments: chapterTimeline.segments,
                        isLive: self.isLive,
                        canSeek: self.canSeek,
                        onMarkerPreviewChange: { self.chapterPreviewMarker = $0 }
                    )
                }
            }
            .padding(.top, 18)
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
            .padding(.top, 2)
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
        Self.hiddenVideoDetailsBreakpoint(showsFloatOnTopControl: self.showsFloatOnTopControl)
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

    static func hiddenVideoDetailsBreakpoint(showsFloatOnTopControl: Bool) -> CGFloat {
        self.baseHiddenVideoDetailsBreakpoint
            + (showsFloatOnTopControl ? self.optionButtonSlotWidth : 0)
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
