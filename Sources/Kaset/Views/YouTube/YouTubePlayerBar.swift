import SwiftUI

struct YouTubePlayerBar: View {
    private static let brandAccent = PackageResourceLookup.brandAccent
    private static let fullVideoDetailsWidth: CGFloat = 294
    private static let compactVideoDetailsWidth: CGFloat = 141
    private static let optionButtonSlotWidth: CGFloat = 28 + 6

    private static let baseHiddenVideoDetailsBreakpoint: CGFloat = 614

    private static let hiddenDetailsLeadingInset: CGFloat = 16

    @Environment(AuthService.self) private var authService
    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @Environment(YouTubeViewModelStore.self) private var youtubeStore: YouTubeViewModelStore?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private let isDetachedWindow: Bool
    private let onVolumeOverlayChange: (Bool) -> Void

    @Namespace private var playerNamespace

    @State private var settings = SettingsManager.shared
    @State private var volumeValue: Double = 1.0
    @State private var isAdjustingVolume = false
    @State private var showsVolumeOverlay = false
    @State private var chapterPreviewMarker: PlayerBarProgressMarker?
    @State private var airPlayAnchor = AirPlayPickerAnchor()

    init(isDetachedWindow: Bool, onVolumeOverlayChange: @escaping (Bool) -> Void = { _ in }) {
        self.isDetachedWindow = isDetachedWindow
        self.onVolumeOverlayChange = onVolumeOverlayChange
    }

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            GeometryReader { proxy in
                let usesCompactDetails = proxy.size.width <= PlayerBarLayout.compactDetailsBreakpoint
                let hidesDetails = proxy.size.width <= self.hiddenVideoDetailsBreakpoint

                HStack(spacing: 10) {
                    if !hidesDetails {
                        self.videoDetailsSection(usesCompactDetails: usesCompactDetails)
                            .frame(
                                width: usesCompactDetails
                                    ? Self.compactVideoDetailsWidth
                                    : Self.fullVideoDetailsWidth,
                                height: 52
                            )
                    }

                    self.youtubeProgressSection
                        .padding(.leading, hidesDetails ? Self.hiddenDetailsLeadingInset : 0)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)

                    self.youtubeOptionsSection
                        .frame(width: self.youtubeOptionsWidth, height: 52)
                }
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
        .onChange(of: self.youtubePlayer.volume) { _, newValue in
            if !self.isAdjustingVolume {
                self.volumeValue = newValue
            }
        }
        .onChange(of: self.showsVolumeOverlay) { _, isPresented in self.onVolumeOverlayChange(isPresented) }
        .onAppear {
            self.volumeValue = self.youtubePlayer.volume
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

    private func videoDetailsSection(usesCompactDetails: Bool) -> some View {
        HStack(spacing: 8) {
            PlayerBarArtworkView(
                width: 57,
                height: 32,
                cornerRadius: 6,
                glowSources: self.currentVideoGlowSources,
                glowIdentity: self.currentVideoGlowIdentity,
                glowTargetSize: CGSize(width: 64, height: 36),
                showsHoverOverlay: false
            ) {
                CachedAsyncImage(
                    url: self.youtubePlayer.currentVideo?.thumbnailURL,
                    targetSize: CGSize(width: 64, height: 36)
                ) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.quaternary)
                        .overlay {
                            Image(systemName: "play.rectangle")
                                .font(.system(size: 16))
                                .foregroundStyle(.secondary)
                        }
                }
                .frame(width: 57, height: 32)
                .clipShape(.rect(cornerRadius: 6, style: .continuous))
            }
            .accessibilityHidden(self.youtubePlayer.currentVideo == nil)

            if !usesCompactDetails {
                VStack(alignment: .leading, spacing: 4) {
                    PlayerBarMarqueeText(
                        text: self.videoDetailsTitle,
                        font: .systemFont(ofSize: 13),
                        color: .labelColor,
                        height: 13,
                        reduceMotion: self.reduceMotion
                    )
                    .id(self.currentTitleIdentity)

                    if self.isShowingChapterPreview {
                        Spacer()
                            .frame(height: 11)
                    } else {
                        PlayerBarMetadataButton(
                            text: self.youtubePlayer.currentVideo?.channelName ?? String(localized: "YouTube"),
                            isEnabled: self.canNavigateToCurrentChannel,
                            action: self.openCurrentChannel
                        )
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 29, maxHeight: 29, alignment: .leading)
            }

            if self.hasPersonalAccount, self.isVisible(.like) || self.isVisible(.dislike) {
                HStack(spacing: 6) {
                    if self.isVisible(.like) {
                        self.likeButton
                    }
                    if self.isVisible(.dislike) {
                        self.dislikeButton
                    }
                }
                .contextMenu {
                    self.playerBarCustomizationMenu
                }
            }
        }
        .padding(.leading, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var likeButton: some View {
        PlayerBarIconButton(
            action: {
                Task {
                    await self.youtubePlayer.options.toggleLike()
                }
            },
            isSelected: self.youtubePlayer.options.rating == .like,
            accessibilityID: AccessibilityID.YouTubeContent.watchLikeButton,
            accessibilityLabel: String(localized: "Like"),
            icon: {
                Image(systemName: self.youtubePlayer.options.rating == .like ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.system(size: 16, weight: .regular))
                    .frame(width: 10, height: 16)
                    .foregroundStyle(self.youtubePlayer.options.rating == .like ? Self.brandAccent : .primary)
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .symbolEffect(.bounce, value: self.youtubePlayer.options.rating == .like)
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var dislikeButton: some View {
        PlayerBarIconButton(
            action: {
                Task {
                    await self.youtubePlayer.options.toggleDislike()
                }
            },
            isSelected: self.youtubePlayer.options.rating == .dislike,
            accessibilityID: AccessibilityID.YouTubeContent.watchDislikeButton,
            accessibilityLabel: String(localized: "Dislike"),
            icon: {
                Image(systemName: self.youtubePlayer.options.rating == .dislike ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                    .font(.system(size: 16, weight: .regular))
                    .frame(width: 10, height: 16)
                    .foregroundStyle(self.youtubePlayer.options.rating == .dislike ? Self.brandAccent : .primary)
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .symbolEffect(.bounce, value: self.youtubePlayer.options.rating == .dislike)
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var currentVideoGlowSources: [URL] {
        guard let video = self.youtubePlayer.currentVideo else { return [] }
        return self.uniqueURLs([
            self.fallbackThumbnailURL(for: video.videoId),
            video.thumbnailURL,
        ])
    }

    private var currentVideoGlowIdentity: String? {
        guard let video = self.youtubePlayer.currentVideo else { return nil }
        return video.videoId
    }

    private func fallbackThumbnailURL(for videoId: String) -> URL? {
        URL(string: "https://i.ytimg.com/vi/\(videoId)/mqdefault.jpg")
    }

    private var currentTitleIdentity: String {
        [
            self.youtubePlayer.currentVideo?.id ?? "none",
            self.youtubePlayer.currentVideo?.title ?? "none",
            self.chapterPreviewMarker?.id ?? "none",
        ].joined(separator: "|")
    }

    private var videoDetailsTitle: String {
        guard let chapterPreviewMarker, let title = chapterPreviewMarker.title else {
            return self.youtubePlayer.currentVideo?.title ?? String(localized: "Not Playing")
        }
        if let subtitle = chapterPreviewMarker.subtitle {
            return "\(subtitle) · \(title)"
        }
        return title
    }

    private var isShowingChapterPreview: Bool {
        self.chapterPreviewMarker?.title != nil
    }

    private var youtubeProgressSection: some View {
        ZStack(alignment: .top) {
            Group {
                if self.youtubePlayer.isShowingAd {
                    PlayerBarAdIndicator()
                } else {
                    YouTubePlayerBarTimelineLane(
                        accent: Self.brandAccent,
                        markers: self.chapterProgressMarkers,
                        segments: self.chapterProgressSegments,
                        isLive: self.isLive,
                        canSeek: self.canSeek,
                        onMarkerPreviewChange: { self.chapterPreviewMarker = $0 }
                    )
                }
            }
            .padding(.top, 18)
            .zIndex(1)

            self.youtubeTransportControls
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var youtubeTransportControls: some View {
        HStack(spacing: 6) {
            if !self.isLive, self.isVisible(.seekBackward) {
                self.youtubeSeekButton(isForward: false)
            }

            PlayerBarIconButton(
                action: {
                    HapticService.playback()
                    self.youtubePlayer.playPause()
                },
                accessibilityID: AccessibilityID.YouTubeContent.watchPlayPause,
                accessibilityLabel: self.youtubePlayer.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                icon: {
                    Image(systemName: self.youtubePlayer.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .regular))
                        .frame(width: 12, height: 20)
                        .foregroundStyle(.primary)
                        .contentTransition(.symbolEffect(.replace))
                }
            )
            .compatGlassID("youtubePlayPause", in: self.playerNamespace)
            .disabled(self.youtubePlayer.currentVideo == nil)

            if !self.isLive, self.isVisible(.seekForward) {
                self.youtubeSeekButton(isForward: true)
            }

            if self.isVisible(.volume) {
                self.volumeButton
            }
        }
        .contextMenu {
            self.playerBarCustomizationMenu
        }
    }

    private var volumeButton: some View {
        PlayerBarIconButton(
            action: self.toggleYouTubeVolumeOverlay,
            accessibilityLabel: String(localized: "Volume"),
            accessibilityValue: "\(Int(self.displayedVolume * 100))%",
            icon: {
                Image(systemName: self.volumeIcon)
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 10, height: 15)
                    .foregroundStyle(.primary)
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .playerBarVolumeOverlay(isPresented: self.$showsVolumeOverlay) {
            self.youtubeVolumeOverlay
        }
    }

    private func youtubeSeekButton(isForward: Bool) -> some View {
        PlayerBarIconButton(
            action: {
                HapticService.playback()
                if isForward {
                    self.youtubePlayer.seekForward()
                } else {
                    self.youtubePlayer.seekBackward()
                }
            },
            accessibilityLabel: isForward ? String(localized: "Forward 30 seconds") : String(localized: "Back 30 seconds"),
            icon: {
                Image(systemName: isForward ? "goforward.30" : "gobackward.30")
                    .font(.system(size: 16, weight: .regular))
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.primary)
            }
        )
        .disabled(!self.canSeek)
    }

    @ViewBuilder
    private var youtubeOptionsSection: some View {
        if self.visibleOptionCount > 0 {
            self.youtubeOptionButtons
        } else {
            Color.clear
                .accessibilityHidden(true)
        }
    }

    private var youtubeOptionButtons: some View {
        HStack(spacing: 6) {
            if self.isVisible(.fullView) {
                self.fullViewButton
            }

            if self.showsWatchLaterControl {
                self.watchLaterButton
            }

            if self.isVisible(.airPlay) {
                self.airPlayButton
            }

            if self.isVisible(.captions) {
                self.compactCaptionsMenu
            }

            if self.isVisible(.playbackSpeed) {
                self.compactPlaybackRateMenu
            }

            if self.isVisible(.videoSettings) {
                self.compactSettingsMenu
            }

            if self.showsFloatOnTopControl {
                self.youtubeFloatOnTopButton
            }

            if self.isVisible(.pictureInPicture) {
                self.pictureInPictureButton
            }
        }
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .contextMenu {
            self.playerBarCustomizationMenu
        }
    }

    private var fullViewButton: some View {
        PlayerBarIconButton(
            action: self.openYouTubeFullView,
            accessibilityID: AccessibilityID.YouTubeContent.watchFullView,
            accessibilityLabel: self.youtubePlayer.isWindowFullscreen
                ? String(localized: "Exit full view")
                : String(localized: "Full view"),
            icon: {
                Image(
                    systemName: self.youtubePlayer.isWindowFullscreen
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right"
                )
                .font(.system(size: 15, weight: .regular))
                .frame(width: 16, height: 16)
                .foregroundStyle(.primary)
            }
        )
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var watchLaterButton: some View {
        PlayerBarIconButton(
            action: {
                Task {
                    await self.youtubePlayer.options.toggleWatchLater()
                }
            },
            isSelected: self.youtubePlayer.options.isInWatchLater,
            accessibilityID: AccessibilityID.YouTubeContent.watchLaterButton,
            accessibilityLabel: String(localized: "Add to Watch Later"),
            icon: {
                Image(systemName: self.youtubePlayer.options.isInWatchLater ? "clock.fill" : "clock")
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 16, height: 16)
                    .foregroundStyle(self.youtubePlayer.options.isInWatchLater ? Self.brandAccent : .primary)
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .symbolEffect(.bounce, value: self.youtubePlayer.options.isInWatchLater)
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var airPlayButton: some View {
        PlayerBarIconButton(
            action: {
                HapticService.toggle()
                self.youtubePlayer.showAirPlayPicker(at: self.airPlayAnchor.screenPoint)
            },
            accessibilityLabel: String(localized: "AirPlay"),
            icon: {
                Image(systemName: "airplayvideo")
                    .font(.system(size: 16, weight: .regular))
                    .frame(width: 10, height: 16)
                    .foregroundStyle(.primary)
            }
        )
        .background {
            AirPlayPickerAnchorView(anchor: self.airPlayAnchor)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var pictureInPictureButton: some View {
        PlayerBarIconButton(
            action: self.toggleYouTubePictureInPicture,
            isSelected: self.youtubePlayer.surfaceLocation == .floating,
            accessibilityID: AccessibilityID.YouTubeContent.watchPictureInPicture,
            accessibilityLabel: self.youtubePlayer.surfaceLocation == .floating
                ? String(localized: "Pop video back into Kaset")
                : String(localized: "Picture in Picture")
        ) {
            Image(systemName: self.youtubePlayer.surfaceLocation == .floating ? "pip.exit" : "pip.enter")
                .font(.system(size: 15, weight: .regular))
                .frame(width: 13, height: 14)
                .foregroundStyle(self.youtubePlayer.surfaceLocation == .floating ? Self.brandAccent : .primary)
                .contentTransition(.symbolEffect(.replace))
        }
        .disabled(self.youtubePlayer.currentVideo == nil || self.youtubePlayer.isWindowFullscreen)
    }

    private var compactCaptionsMenu: some View {
        PlayerBarIconMenu(
            isSelected: self.youtubePlayer.options.media.activeCaptionLanguageCode != nil,
            accessibilityID: AccessibilityID.YouTubeContent.captionsButton,
            accessibilityLabel: String(localized: "Closed captions")
        ) {
            Picker(String(localized: "Closed captions"), selection: self.captionSelection) {
                Text("Off", comment: "Captions off menu item")
                    .tag(String?.none)
                ForEach(self.youtubePlayer.options.media.captionTracks) { track in
                    Text(track.displayName)
                        .tag(String?.some(track.languageCode))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } icon: {
            Image(systemName: self.youtubePlayer.options.media.activeCaptionLanguageCode == nil ? "captions.bubble" : "captions.bubble.fill")
                .font(.system(size: 16, weight: .regular))
                .frame(width: 16, height: 16)
                .foregroundStyle(self.youtubePlayer.options.media.activeCaptionLanguageCode == nil ? .primary : Self.brandAccent)
        }
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var compactPlaybackRateMenu: some View {
        PlayerBarIconMenu(
            isSelected: self.youtubePlayer.playbackRate != 1,
            accessibilityID: AccessibilityID.YouTubeContent.playbackSpeedButton,
            accessibilityLabel: String(localized: "Playback speed")
        ) {
            Picker(String(localized: "Playback speed"), selection: self.playbackRateSelection) {
                ForEach(YouTubeVideoOptions.playbackRateOptions, id: \.self) { rate in
                    Text(verbatim: YouTubeVideoOptions.playbackRateDisplayName(rate))
                        .tag(rate)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } icon: {
            Image(systemName: "gauge.with.needle")
                .font(.system(size: 16, weight: .regular))
                .frame(width: 16, height: 16)
                .foregroundStyle(self.youtubePlayer.playbackRate == 1 ? .primary : Self.brandAccent)
        }
        .disabled(self.youtubePlayer.currentVideo == nil)
    }

    private var compactSettingsMenu: some View {
        PlayerBarIconMenu(
            accessibilityID: AccessibilityID.YouTubeContent.qualityButton,
            accessibilityLabel: String(localized: "Video settings")
        ) {
            if self.youtubePlayer.options.media.audioTracks.count > 1 {
                Picker(String(localized: "Audio track"), selection: self.audioTrackSelection) {
                    ForEach(self.youtubePlayer.options.media.audioTracks) { track in
                        Text(track.displayName).tag(track.id)
                    }
                }
                .pickerStyle(.menu)
                .disabled(self.youtubePlayer.isShowingAd)
                .accessibilityIdentifier(AccessibilityID.YouTubeContent.audioTrackMenu)
            }

            if !self.youtubePlayer.options.media.qualityLevels.isEmpty {
                Picker(String(localized: "Video quality"), selection: self.qualitySelection) {
                    ForEach(self.youtubePlayer.options.media.qualityLevels, id: \.self) { level in
                        Text(YouTubeQuality.displayName(for: level))
                            .tag(level)
                    }
                }
                .pickerStyle(.inline)
            }
        } icon: {
            Image(systemName: "gearshape")
                .font(.system(size: 16, weight: .regular))
                .frame(width: 16, height: 16)
                .foregroundStyle(.primary)
        }
        .disabled(self.youtubePlayer.options.media.qualityLevels.isEmpty && self.youtubePlayer.options.media.audioTracks.count < 2)
    }

    private var audioTrackSelection: Binding<String> {
        Binding(
            get: { self.youtubePlayer.options.media.activeAudioTrackID ?? "" },
            set: { self.youtubePlayer.selectAudioTrack(id: $0) }
        )
    }

    private var captionSelection: Binding<String?> {
        Binding(
            get: { self.youtubePlayer.options.media.activeCaptionLanguageCode },
            set: { self.youtubePlayer.options.selectCaptionTrack(languageCode: $0) }
        )
    }

    private var playbackRateSelection: Binding<Double> {
        Binding(
            get: { self.youtubePlayer.playbackRate },
            set: { self.youtubePlayer.selectPlaybackRate($0) }
        )
    }

    private var qualitySelection: Binding<String> {
        Binding(
            get: { self.youtubePlayer.options.userPinnedQuality ?? "auto" },
            set: { self.youtubePlayer.options.selectQuality($0) }
        )
    }

    private var youtubeVolumeOverlay: some View {
        CompatGlassContainer(spacing: 0) {
            VStack(spacing: 10) {
                Image(systemName: self.volumeIcon)
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.primary)

                PlayerBarVerticalSlider(
                    value: self.$volumeValue,
                    accent: Self.brandAccent,
                    accessibilityIdentifier: nil,
                    accessibilityLabel: String(localized: "Volume"),
                    onEditingChanged: { editing in
                        self.isAdjustingVolume = editing
                        if !editing {
                            self.youtubePlayer.volume = self.volumeValue
                        }
                    },
                    onValueChanged: { oldValue, newValue in
                        if self.isAdjustingVolume {
                            if (oldValue > 0 && newValue == 0) || (oldValue < 1 && newValue == 1) {
                                HapticService.sliderBoundary()
                            }
                            self.youtubePlayer.volume = newValue
                        }
                    }
                )
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 16)
            .frame(width: 46, height: 168)
            .background {
                Capsule()
                    .fill(self.volumeOverlayFill)
            }
            .compatGlass(interactive: true, tint: self.volumeOverlayTint, in: .capsule)
            .shadow(color: self.volumeOverlayShadow, radius: 14, y: 5)
        }
    }

    private var volumeOverlayFill: Color {
        self.colorScheme == .dark ? .black.opacity(0.22) : .white.opacity(0.72)
    }

    private var volumeOverlayTint: Color {
        self.colorScheme == .dark ? .white.opacity(0.10) : .black.opacity(0.06)
    }

    private var volumeOverlayShadow: Color {
        self.colorScheme == .dark ? .black.opacity(0.36) : .black.opacity(0.18)
    }

    private var currentSeekIdentity: String {
        self.youtubePlayer.currentVideo?.videoId ?? "none"
    }

    private var chapterProgressMarkers: [PlayerBarProgressMarker] {
        guard self.canSeek else { return [] }
        return self.youtubePlayer.options.chapters.compactMap { chapter in
            guard chapter.startTime > 0, chapter.startTime < self.youtubePlayer.duration else { return nil }
            return PlayerBarProgressMarker(
                id: chapter.id,
                fraction: chapter.startTime / self.youtubePlayer.duration,
                title: chapter.title,
                subtitle: chapter.timeText ?? Self.formatTime(chapter.startTime)
            )
        }
    }

    private var chapterProgressSegments: [PlayerBarProgressSegment] {
        guard self.canSeek else { return [] }
        return Self.chapterProgressSegments(
            chapters: self.youtubePlayer.options.chapters,
            duration: self.youtubePlayer.duration
        )
    }

    private var isLive: Bool {
        self.youtubePlayer.currentVideo?.isLive == true
    }

    private var canSeek: Bool {
        self.youtubePlayer.duration > 0 && !self.youtubePlayer.isShowingAd && !self.isLive
    }

    private var canNavigateToCurrentChannel: Bool {
        self.youtubeStore != nil && self.currentChannelId != nil
    }

    private var currentChannelId: String? {
        guard let channelId = self.youtubePlayer.currentVideo?.channelId, !channelId.isEmpty else {
            return nil
        }
        return channelId
    }

    private func openCurrentChannel() {
        guard let channelId = self.currentChannelId else { return }
        self.youtubeStore?.navigationPath.append(YouTubeRoute.channel(channelId: channelId))
    }

    private var volumeIcon: String {
        if self.displayedVolume == 0 {
            "speaker.slash.fill"
        } else if self.displayedVolume < 0.5 {
            "speaker.wave.1.fill"
        } else {
            "speaker.wave.2.fill"
        }
    }

    private var displayedVolume: Double {
        self.isAdjustingVolume ? self.volumeValue : self.youtubePlayer.volume
    }

    private func toggleYouTubeVolumeOverlay() {
        HapticService.toggle()
        let isPresented = !self.showsVolumeOverlay
        withAnimation(AppAnimation.quick) {
            self.showsVolumeOverlay = isPresented
        }
    }

    private func openYouTubeFullView() {
        HapticService.toggle()
        YouTubeVideoWindowController.shared.toggleFullView(for: self.youtubePlayer)
    }

    private func toggleYouTubePictureInPicture() {
        guard !self.youtubePlayer.isWindowFullscreen else { return }
        HapticService.toggle()
        if self.youtubePlayer.surfaceLocation == .floating {
            self.youtubePlayer.requestPopIn()
        } else {
            self.youtubePlayer.popOutToWindow()
        }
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

private extension YouTubePlayerBar {
    func uniqueURLs(_ urls: [URL?]) -> [URL] {
        var seen = Set<URL>()
        return urls.compactMap { url in
            guard let url, seen.insert(url).inserted else { return nil }
            return url
        }
    }

    var hasPersonalAccount: Bool {
        self.authService.hasPersonalAccount
    }

    var youtubeFloatOnTopButton: some View {
        let help = String(localized: "Keep the video above standard windows on this Space.")

        return PlayerBarIconButton(
            action: self.toggleYouTubeFloatOnTop,
            isSelected: self.settings.keepYouTubeVideoOnTop,
            accessibilityID: AccessibilityID.YouTubeContent.videoWindowFloatOnTop,
            accessibilityLabel: String(localized: "Float on Top"),
            accessibilityValue: self.settings.keepYouTubeVideoOnTop
                ? String(localized: "On")
                : String(localized: "Off")
        ) {
            Image(systemName: self.settings.keepYouTubeVideoOnTop ? "pin.fill" : "pin")
                .font(.system(size: 15, weight: .regular))
                .frame(width: 14, height: 16)
                .foregroundStyle(self.settings.keepYouTubeVideoOnTop ? Self.brandAccent : .primary)
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityHint(Text(help))
        .help(help)
    }

    var youtubeOptionsWidth: CGFloat {
        PlayerBarLayout.playbackOptionsWidth(visibleCount: self.visibleOptionCount)
    }

    var visibleOptionCount: Int {
        Self.visibleOptionCount(
            hiddenControls: self.settings.hiddenYouTubePlayerBarControls,
            showsFloatOnTopControl: self.showsFloatOnTopControl,
            showsWatchLaterControl: self.hasPersonalAccount
        )
    }

    var showsWatchLaterControl: Bool {
        self.hasPersonalAccount && self.isVisible(.watchLater)
    }

    func isVisible(_ control: YouTubePlayerBarControl) -> Bool {
        !self.settings.hiddenYouTubePlayerBarControls.contains(control)
    }

    var playerBarCustomizationMenu: some View {
        PlayerBarCustomizationMenu(hiddenControls: self.$settings.hiddenYouTubePlayerBarControls) { control in
            if control == .volume {
                self.showsVolumeOverlay = false
            }
        }
    }

    var showsFloatOnTopControl: Bool {
        Self.shouldShowFloatOnTopControl(
            isDetachedWindow: self.isDetachedWindow,
            surfaceLocation: self.youtubePlayer.surfaceLocation,
            isFullscreenOrTransitioning: self.youtubePlayer.isWindowFullscreen
        )
    }

    var hiddenVideoDetailsBreakpoint: CGFloat {
        Self.hiddenVideoDetailsBreakpoint(showsFloatOnTopControl: self.showsFloatOnTopControl)
    }

    func toggleYouTubeFloatOnTop() {
        HapticService.toggle()
        self.settings.keepYouTubeVideoOnTop.toggle()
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
