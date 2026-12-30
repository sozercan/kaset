import SwiftUI

struct PlayerBar: View {
    @Environment(\.mainWindowScale) private var scale
    @Environment(PlayerService.self) private var playerService
    @Environment(NowPlayingTracklistProvider.self) private var tracklistProvider: NowPlayingTracklistProvider?
    @State private var settings = SettingsManager.shared

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            GeometryReader { proxy in
                let segments = self.segments
                let row = PlayerBarLayout.MusicRow(
                    availableWidth: proxy.size.width,
                    hiddenControls: self.settings.hiddenPlayerBarControls,
                    hasMixTracks: !segments.isEmpty,
                    scale: self.scale
                )
                let height = row.scale.scaled(52)
                HStack(spacing: row.scale.scaled(PlayerBarLayout.MusicRow.spacing)) {
                    PlayerBarNowPlaying(isCompact: row.isCompact)
                        .frame(width: row.detailsWidth, height: height)
                    PlayerBarTransport(segments: segments)
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                    self.options(row.options, scale: row.scale)
                        .frame(width: row.optionsWidth, height: height)
                }
                .environment(\.mainWindowScale, row.scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity)
            .frame(height: self.scale.scaled(52))
            .deepColorText()
            .compatGlass(interactive: true, in: .capsule)
        }
        .padding(.horizontal, self.scale.scaled(16))
        .padding(.bottom, self.scale.scaled(8))
        .background(alignment: .bottom) {
            PlayerBarUnderlay()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background {
            if self.settings.hiddenPlayerBarControls.contains(.video) {
                Button(String(localized: "Video"), action: PlayerControl.video(self.playerService).action)
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                    .disabled(!PlayerControl.video(self.playerService).isEnabled)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .zIndex(1)
    }

    private var segments: [PlayerBarProgressSegment] {
        guard !self.playerService.isCurrentItemLive else { return [] }
        return PlayerBarProgressSegment.mixTracks(self.tracklistProvider?.tracklist, duration: self.playerService.duration)
    }

    @ViewBuilder
    private func options(_ visible: [PlayerBarControl], scale: MainWindowScale) -> some View {
        if visible.isEmpty {
            Color.clear.accessibilityHidden(true)
        } else {
            HStack(spacing: scale.scaled(PlayerBarLayout.buttonSpacing)) {
                ForEach(visible, id: \.self) { control in
                    self.optionButton(control)
                }
            }
            .padding(.trailing, scale.scaled(12))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .contextMenu {
                PlayerBarCustomizationMenu(hiddenControls: self.$settings.hiddenPlayerBarControls)
            }
        }
    }

    @ViewBuilder
    private func optionButton(_ control: PlayerBarControl) -> some View {
        let player = self.playerService
        switch control {
        case .lyrics:
            PlayerControlButton(control: .lyrics(player)).accessibilityIdentifier(AccessibilityID.PlayerBar.lyricsButton)
        case .queue:
            PlayerControlButton(control: .queue(player)).accessibilityIdentifier(AccessibilityID.PlayerBar.queueButton)
        case .video:
            PlayerControlButton(control: .video(player), size: 15)
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .accessibilityIdentifier(AccessibilityID.PlayerBar.videoButton)
        default:
            PlayerControlButton(control: .miniPlayer(player), size: 15).accessibilityIdentifier(AccessibilityID.PlayerBar.miniPlayerButton)
        }
    }
}

struct PlayerBarUnderlay: View {
    private static let blurHeight: CGFloat = 88
    private static let gradientHeight: CGFloat = 112

    @Environment(\.deepColorTheme) private var theme
    @Environment(\.usesProgressiveBlur) private var usesProgressiveBlur
    @Environment(\.usesSystemBottomEdgeEffect) private var usesSystemBottomEdgeEffect

    var body: some View {
        if self.usesSystemBottomEdgeEffect {
            EmptyView()
        } else if self.usesProgressiveBlur {
            ZStack(alignment: .bottom) {
                ProgressiveBlur(edge: .bottom)
                    .frame(height: Self.blurHeight)
                LinearGradient(gradient: EdgeFalloff.gradient(self.theme?.bottomEdge.color ?? self.shade), startPoint: .bottom, endPoint: .top)
                    .frame(height: Self.gradientHeight)
            }
            .padding(.horizontal, -ProgressiveBlur.sidebarReach)
        } else {
            LinearGradient(
                colors: [self.shade.opacity(0), self.shade.opacity(self.theme == nil ? 0.22 : 0.5)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 44)
            .padding(.bottom, -8)
        }
    }

    private var shade: Color {
        self.theme?.base.color ?? Color(nsColor: .windowBackgroundColor)
    }
}

#Preview {
    PlayerBar()
        .environment(PlayerService())
        .environment(AuthService())
        .environment(FavoritesManager.shared)
        .environment(SongLikeStatusManager.shared)
        .frame(width: 810)
        .padding()
}
