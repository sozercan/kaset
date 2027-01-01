import AppKit
import SwiftUI

struct FullScreenPlayerView: View {
    enum SidePane {
        case lyrics
        case queue
    }

    private static let chromeInset: CGFloat = 8

    @Environment(PlayerService.self) private var playerService
    @Environment(AuthService.self) private var authService
    @Environment(\.usesLegacyMacOS15UI) private var usesLegacyMacOS15UI
    @Environment(\.deepColorTheme) private var theme
    @State private var sidePane: SidePane? = .lyrics
    @State private var windowIdentity: ObjectIdentifier?
    @State private var isWindowFullScreen = false
    @State private var wheel = VolumeScroll()

    var body: some View {
        GeometryReader { geometry in
            let columnWidth = self.sidePane == nil ? geometry.size.width : geometry.size.width / 2
            let artworkSize = max(180, min(geometry.size.height - 330, columnWidth - 120, 560))
            ZStack {
                self.backdrop
                HStack(spacing: 0) {
                    self.playerColumn(artworkSize: artworkSize)
                        .frame(width: columnWidth)
                        .frame(maxHeight: .infinity)
                    if let sidePane = self.sidePane {
                        self.sidePaneView(sidePane)
                            .deepColorText()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.vertical, 56)
                            .padding(.trailing, 48)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
            }
            .overlay(alignment: .topLeading) { self.windowControls }
            .overlay(alignment: .topTrailing) { self.volumeControls.padding(Self.chromeInset) }
            .overlay(alignment: .bottomTrailing) { self.sidePaneToggles.padding(Self.chromeInset) }
        }
        .ignoresSafeArea(edges: self.isWindowFullScreen ? [.horizontal, .bottom] : .all)
        .background {
            WindowAccessor { window in
                self.windowIdentity = ObjectIdentifier(window)
                self.isWindowFullScreen = window.styleMask.contains(.fullScreen)
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)
                .merge(with: NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification))
        ) { notification in
            guard let window = notification.object as? NSWindow, ObjectIdentifier(window) == self.windowIdentity else { return }
            self.isWindowFullScreen = window.styleMask.contains(.fullScreen)
        }
        .environment(\.colorScheme, .dark)
        .animation(AppAnimation.standard, value: self.sidePane)
    }

    private var backdrop: some View {
        ZStack {
            Color.black.opacity(self.theme == nil ? 1 : 0)
            if self.theme == nil, let track = self.playerService.currentTrack {
                SongThumbnailView(song: track, size: 320, cornerRadius: 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .scaleEffect(1.8)
                    .blur(radius: 90)
                    .opacity(0.85)
                    .clipped()
            }
            Color.black.opacity(self.theme == nil ? 0.25 : 0)
        }
        .ignoresSafeArea()
        .overlay { WindowDragHandle() }
    }

    private func playerColumn(artworkSize: CGFloat) -> some View {
        let player = self.playerService
        return VStack(alignment: .leading, spacing: 0) {
            self.artwork(size: artworkSize)
            self.trackInfo(fontSize: max(14, min(20, artworkSize * 0.05)))
                .padding(.top, 16)
            Group {
                if player.isShowingAd {
                    PlayerBarAdIndicator().padding(.top, -14)
                } else {
                    SeekSlider(style: .nowPlaying)
                }
            }
            .frame(height: 36, alignment: .top)
            .padding(.top, 18)
            HStack(spacing: 0) {
                PlayerControlButton(control: .shuffle(player), size: 15)
                Spacer(minLength: 8)
                PlayerControlButton(control: .previous(player), size: 24)
                Spacer(minLength: 8)
                PlayerControlButton(control: .playPause(player), size: 32)
                Spacer(minLength: 8)
                PlayerControlButton(control: .next(player), size: 24)
                Spacer(minLength: 8)
                PlayerControlButton(control: .repeatMode(player), size: 15)
            }
            .environment(\.playerControlStyle, .fullScreen)
            .padding(.top, 14)
        }
        .frame(width: artworkSize)
    }

    private func artwork(size: CGFloat) -> some View {
        Group {
            if let track = self.playerService.currentTrack {
                SongThumbnailView(song: track, size: size, cornerRadius: 10)
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.white.opacity(0.12))
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.32, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .frame(width: size, height: size)
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 24, y: 10)
    }

    private func trackInfo(fontSize: CGFloat) -> some View {
        let track = self.playerService.currentTrack
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(track?.title ?? String(localized: "Not Playing"))
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(.artwork(.accent, else: .white))
                Button(action: self.openArtist) {
                    Text(track.map(Self.subtitle(for:)) ?? "")
                        .font(.system(size: fontSize))
                        .foregroundStyle(.artwork(.secondary, else: .white.opacity(0.6)))
                }
                .buttonStyle(.plain)
                .disabled(track == nil)
                .pointerStyle(.link)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            if track != nil {
                if self.authService.hasPersonalAccount {
                    PlayerControlButton(control: .like(self.playerService), size: 12)
                }
                PlayerMoreMenu(client: self.playerService.ytMusicClient, showsGoToArtist: true) {
                    if $0 is Artist {
                        self.openArtist()
                    }
                }
            }
        }
        .environment(\.playerControlStyle, .glass)
    }

    @ViewBuilder
    private func sidePaneView(_ pane: SidePane) -> some View {
        switch pane {
        case .lyrics:
            if let client = self.playerService.ytMusicClient {
                if !self.usesLegacyMacOS15UI, #available(macOS 26.0, *) {
                    LyricsView(client: client, showsHeader: false, preferredWidth: nil, showsPanel: false)
                } else {
                    SimpleLyricsView(client: client, showsHeader: false, preferredWidth: nil, showsPanel: false)
                }
            }
        case .queue:
            NowPlayingQueueView()
        }
    }

    private var windowControls: some View {
        HStack(spacing: 2) {
            PlayerControlButton(control: PlayerControl(symbol: "xmark", label: String(localized: "Close"), action: self.close), size: 13)
                .keyboardShortcut(.cancelAction)
            PlayerControlButton(control: .miniPlayer(self.playerService, before: self.close), size: 13)
        }
        .environment(\.playerControlStyle, .chrome)
        .padding(.horizontal, 2)
        .compatGlass(interactive: true, in: .capsule)
        .padding(.leading, self.isWindowFullScreen ? Self.chromeInset : 78)
        .padding(.top, Self.chromeInset)
    }

    private var volumeControls: some View {
        HStack(spacing: 6) {
            PlaybackStatisticsButton()
            AirPlayButton(size: 13)
            Rectangle()
                .fill(.white.opacity(0.2))
                .frame(width: 1, height: 16)
            NowPlayingCapsuleSlider(
                value: Binding(get: { self.playerService.volume }, set: { self.playerService.setVolumeImmediately($0) }),
                accessibilityLabel: self.playerService.volumeLabel,
                onEditingChanged: { if $0 { self.playerService.beginVolumeAdjustment() } }
            )
            .frame(width: 90)
            .volumeScroll { self.wheel.apply($0, to: self.playerService) }
            PlayerControlButton(control: .mute(self.playerService), size: 13)
                .volumeScroll { self.wheel.apply($0, to: self.playerService) }
        }
        .environment(\.playerControlStyle, .chrome)
        .padding(.horizontal, 4)
        .compatGlass(interactive: true, in: .capsule)
    }

    private var sidePaneToggles: some View {
        HStack(spacing: 2) {
            self.sidePaneToggle(.lyrics, symbol: self.sidePane == .lyrics ? "quote.bubble.fill" : "quote.bubble", label: String(localized: "Lyrics"))
            self.sidePaneToggle(.queue, symbol: "list.bullet", label: String(localized: "Queue"))
        }
        .environment(\.playerControlStyle, .chrome)
        .padding(.horizontal, 2)
        .compatGlass(interactive: true, in: .capsule)
    }

    private func sidePaneToggle(_ pane: SidePane, symbol: String, label: String) -> some View {
        let isSelected = self.sidePane == pane
        return PlayerControlButton(control: PlayerControl(
            symbol: symbol,
            label: label,
            value: isSelected ? String(localized: "Showing") : String(localized: "Hidden"),
            isActive: isSelected
        ) {
            HapticService.toggle()
            self.sidePane = isSelected ? nil : pane
        }, size: 13)
    }

    static func subtitle(for track: Song) -> String {
        let artist = track.artistsDisplay.isEmpty ? String(localized: "Unknown Artist") : track.artistsDisplay
        guard let album = track.album?.title, !album.isEmpty else { return artist }
        return "\(artist) — \(album)"
    }

    private func openArtist() {
        self.close()
        self.playerService.presentation.requestArtistNavigation()
    }

    private func close() {
        withAnimation(AppAnimation.standard) {
            self.playerService.showFullScreenPlayer = false
        }
    }
}
