import SwiftUI

struct MiniPlayerWindow: View {
    private static let headerTopInset: CGFloat = 45

    let client: any YTMusicClientProtocol

    @Environment(AuthService.self) private var authService
    @Environment(PlayerService.self) private var playerService

    @State private var settings = SettingsManager.shared
    @State private var detailPane = MiniPlayerDetailPane.lyrics
    @State private var isHovering = false
    @State private var showsVolume = false

    var body: some View {
        ZStack(alignment: .top) {
            MiniPlayerSurface(isExpanded: self.panel == .expanded).overlay { WindowDragHandle() }
            self.panelBody
            self.hoverChrome
        }
        .background(alignment: .bottomTrailing) {
            if self.playerService.shouldHostPlaybackInMiniPlayer {
                PersistentPlayerView(videoId: self.playerService.pendingPlayVideoId, isExpanded: false)
                    .frame(width: 1, height: 1)
                    .opacity(0)
                    .allowsHitTesting(false)
            }
        }
        .deepColorScope(.nowPlaying)
        .environment(\.usesLegacyMacOS15UI, self.settings.useLegacyMacOS15UI)
        .contentShape(.rect)
        .onHover { self.isHovering = $0 }
        .clipShape(MiniPlayerSurface.shape)
        .accessibilityIdentifier(AccessibilityID.MiniPlayer.container)
    }

    private var panel: PlayerService.MiniPlayerPanel {
        self.playerService.miniPlayerPanel
    }

    private var panelBody: some View {
        let panel = self.panel
        let size = MiniPlayerWindowController.size(for: panel)
        return Color.clear
            .overlay(alignment: .top) {
                self.panelContent(for: panel)
                    .frame(width: size.width, height: size.height)
            }
    }

    @ViewBuilder
    private func panelContent(for panel: PlayerService.MiniPlayerPanel) -> some View {
        switch panel {
        case .compact:
            self.header
        case .expanded:
            self.artworkBody
        case .lyrics:
            VStack(spacing: 0) {
                self.header
                    .frame(height: MiniPlayerWindowController.size(for: .compact).height)
                Group {
                    switch self.detailPane {
                    case .queue:
                        NowPlayingQueueView(style: .compact)
                    case .lyrics:
                        self.lyrics.accessibilityIdentifier(AccessibilityID.MiniPlayer.lyricsView)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding([.horizontal, .bottom], 14)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                self.artwork(size: 42)
                    .overlay { WindowDragHandle() }
                self.titles(titleWeight: .semibold, artistOpacity: 0.8, titleRole: .primary, artistRole: .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                self.trackActions
            }
            SeekSlider()
            self.transport(playSize: 25, sideSize: 16)
        }
        .padding(.top, Self.headerTopInset)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private var artworkBody: some View {
        ZStack(alignment: .bottom) {
            self.artwork(size: 320, cornerRadius: 0)
                .scaleEffect(1.04)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .overlay { WindowDragHandle() }
            LinearGradient(colors: [.black.opacity(0.58), .black.opacity(0.34), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 104)
                .frame(maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
            MiniPlayerArtworkShade()
                .allowsHitTesting(false)
                .opacity(self.isHovering ? 1 : 0)
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    self.titles(titleWeight: .bold, artistOpacity: 0.76, titleRole: .onArtwork, artistRole: .onArtworkSecondary)
                    Spacer()
                    self.trackActions
                }
                SeekSlider()
                self.transport(playSize: 27, sideSize: 17)
            }
            .padding([.horizontal, .bottom], 16)
            .shadow(color: .black.opacity(0.82), radius: 3, y: 1)
            .opacity(self.isHovering ? 1 : 0)
        }
        .animation(AppAnimation.quick, value: self.isHovering)
    }

    private var hoverChrome: some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                self.trafficLight(.red, String(localized: "Close"), AccessibilityID.MiniPlayer.closeButton) {
                    MiniPlayerWindowController.shared.closeFromUserAction()
                }
                self.trafficLight(.yellow, String(localized: "Minimize"), AccessibilityID.MiniPlayer.minimizeButton) {
                    MiniPlayerWindowController.shared.miniaturizeFromUserAction()
                }
                self.trafficLight(.green, self.panelToggle.label, AccessibilityID.MiniPlayer.expandButton) {
                    self.playerService.presentation.toggleMiniPlayerPanel()
                }
            }
            Spacer()
            MiniPlayerCommandPill(detailPane: self.$detailPane, showsVolume: self.$showsVolume, panelToggle: self.panelToggle)
                .opacity(self.showsCommandPill ? 1 : 0)
                .blur(radius: self.showsCommandPill ? 0 : 5)
                .scaleEffect(self.showsCommandPill ? 1 : 0.96, anchor: .topTrailing)
                .animation(AppAnimation.snappy, value: self.showsCommandPill)
        }
        .padding(.top, 12)
        .padding(.horizontal, 16)
    }

    private var showsCommandPill: Bool {
        self.isHovering || self.panel == .expanded || self.showsVolume
    }

    private var panelToggle: PlayerControl {
        let isExpanded = self.panel == .expanded
        return PlayerControl(
            symbol: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
            label: isExpanded ? String(localized: "Show Regular Mini Player") : String(localized: "Show Large Artwork")
        ) {
            self.playerService.presentation.toggleMiniPlayerPanel()
        }
    }

    private func trafficLight(_ color: Color, _ label: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .frame(width: 13, height: 13)
                .overlay { Circle().stroke(.black.opacity(0.20), lineWidth: 0.8) }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityLabel(label)
    }

    private func titles(titleWeight: Font.Weight, artistOpacity: Double, titleRole: ArtworkStyle.Role, artistRole: ArtworkStyle.Role) -> some View {
        let track = self.playerService.currentTrack
        let artist = track?.artistsDisplay ?? ""
        return VStack(alignment: .leading, spacing: 2) {
            Text(track?.title ?? String(localized: "Not Playing"))
                .font(.system(size: 13, weight: titleWeight))
                .foregroundStyle(.artwork(titleRole, else: .white.opacity(0.96)))
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.trackTitle)
            Text(artist.isEmpty ? String(localized: "Kaset") : artist)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.artwork(artistRole, else: .white.opacity(0.78 * artistOpacity)))
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.trackArtist)
        }
        .lineLimit(1)
        .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
        .overlay { WindowDragHandle() }
    }

    private func artwork(size: CGFloat, cornerRadius: CGFloat = 6) -> some View {
        Group {
            if let track = self.playerService.currentTrack {
                SongThumbnailView(song: track, size: size, cornerRadius: cornerRadius)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(.white.opacity(0.88))
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: min(size * 0.42, 96), weight: .semibold))
                            .foregroundStyle(.black.opacity(0.32))
                    }
                    .frame(width: size, height: size)
            }
        }
        .shadow(color: .black.opacity(0.20), radius: 10, y: 4)
    }

    @ViewBuilder
    private var lyrics: some View {
        if !self.settings.useLegacyMacOS15UI, #available(macOS 26.0, *) {
            LyricsView(client: self.client, showsHeader: false, preferredWidth: nil)
        } else {
            SimpleLyricsView(client: self.client, showsHeader: false, preferredWidth: nil)
        }
    }

    @ViewBuilder
    private var trackActions: some View {
        if self.authService.hasPersonalAccount {
            HStack(spacing: 6) {
                PlayerControlButton(control: .like(self.playerService), size: 12)
                    .accessibilityIdentifier(AccessibilityID.MiniPlayer.likeButton)
                PlayerMoreMenu(client: self.client)
            }
            .environment(\.playerControlStyle, .flatFilled)
            .opacity(self.isHovering ? 1 : 0)
            .blur(radius: self.isHovering ? 0 : 4)
            .scaleEffect(self.isHovering ? 1 : 0.97)
            .animation(AppAnimation.snappy, value: self.isHovering)
        }
    }

    private func transport(playSize: CGFloat, sideSize: CGFloat) -> some View {
        let player = self.playerService
        return HStack(spacing: 30) {
            PlayerControlButton(control: .shuffle(player, cyclesSmartShuffle: false), size: sideSize)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.shuffleButton)
            PlayerControlButton(control: .previous(player), size: sideSize + 2)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.previousButton)
            PlayerControlButton(control: .playPause(player), size: playSize)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.playPauseButton)
            PlayerControlButton(control: .next(player), size: sideSize + 2)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.nextButton)
            PlayerControlButton(control: .repeatMode(player), size: sideSize)
                .accessibilityIdentifier(AccessibilityID.MiniPlayer.repeatButton)
        }
        .environment(\.playerControlStyle, .overlay)
    }
}

private struct MiniPlayerArtworkShade: View {
    @Environment(\.deepColorTheme) private var theme

    var body: some View {
        let isThemed = self.theme != nil
        LinearGradient(
            colors: [.clear, .black.opacity(isThemed ? 0.66 : 0.40), .black.opacity(isThemed ? 0.88 : 0.86)],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: isThemed ? 210 : 170)
    }
}

struct MiniPlayerSurface: View {
    let isExpanded: Bool

    @Environment(\.deepColorTheme) private var theme

    static var shape: AnyShape {
        if #available(macOS 26.0, *) {
            AnyShape(ConcentricRectangle())
        } else {
            AnyShape(Rectangle())
        }
    }

    var body: some View {
        let shape = Self.shape
        shape
            .fill(.black.opacity(self.theme == nil ? (self.isExpanded ? 0.76 : 0.50) : 0))
            .compatGlass(interactive: true, in: shape, isEnabled: self.theme == nil)
            .overlay {
                shape.stroke(.white.opacity(0.20), lineWidth: 1)
            }
            .overlay {
                LinearGradient(colors: [.white.opacity(0.12), .clear, .black.opacity(0.18)], startPoint: .top, endPoint: .bottom)
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
            .overlay {
                shape.stroke(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            }
    }
}
