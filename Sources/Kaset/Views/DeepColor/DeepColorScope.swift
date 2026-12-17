import SwiftUI

extension EnvironmentValues {
    @Entry var deepColorTheme: DeepColorTheme?
}

enum DeepColorSubject: Equatable {
    case window(AppSource)
    case nowPlaying

    @MainActor var service: DeepColorService {
        self == .window(.video) ? .video : .music
    }

    func theme(
        playback: ArtworkPalette?,
        page: ArtworkPalette?,
        scheme: ColorScheme,
        matchesHome: Bool,
        watchingVideo: Bool
    ) -> DeepColorTheme {
        let watching = self == .window(.video) && watchingVideo
        if self != .nowPlaying, !watching, let page {
            return DeepColorTheme(palette: page, depth: .immersive, colorScheme: scheme, motion: .flowing)
        }
        let browsing = self != .nowPlaying && !watching
        return DeepColorTheme(
            palette: playback ?? .neutral,
            backdrop: browsing && !matchesHome ? .neutral : nil,
            depth: browsing ? .ambient : .immersive,
            colorScheme: scheme,
            motion: self == .nowPlaying ? .lively : .calm
        )
    }
}

extension YouTubeVideo {
    var colorArtwork: [URL] {
        [self.thumbnailURL, URL(string: "https://i.ytimg.com/vi/\(self.videoId)/mqdefault.jpg")].compactMap(\.self)
    }
}

extension YouTubePlaylistDetail {
    var colorArtwork: [URL] {
        let candidates = self.videos.first?.colorArtwork ?? []
        guard let cover = self.playlist.thumbnailURL else { return candidates }
        return [cover] + candidates.filter { $0 != cover }
    }
}

extension View {
    func deepColorScope(_ subject: DeepColorSubject) -> some View {
        self.modifier(DeepColorScope(subject: subject))
    }

    func deepColorPage(artwork: [URL?]) -> some View {
        self.modifier(DeepColorPage(artwork: artwork.compactMap(\.self)))
    }

    func withoutDeepColor() -> some View {
        self
            .environment(\.deepColorTheme, nil)
            .tint(nil)
    }

    func deepColorText() -> some View {
        self.modifier(DeepColorText())
    }
}

private struct DeepColorBackdrop: View {
    let style: ColorMatchStyle
    let subject: DeepColorSubject
    let theme: DeepColorTheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        let style = self.style.effective(reduceMotion: self.reduceMotion, lowPower: self.isLowPower, reduceTransparency: self.reduceTransparency)
        Group {
            if style == .live, self.subject == .window(.video) {
                LiveVideoMesh(theme: self.theme)
            } else {
                DeepColorMesh(theme: self.theme, isFlowing: style == .animated)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            self.isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

struct DeepColorMesh: NSViewRepresentable, Equatable {
    let theme: DeepColorTheme
    let isFlowing: Bool
    var frame: ArtworkPalette?

    func makeNSView(context _: Context) -> DeepColorMeshView {
        DeepColorMeshView()
    }

    func updateNSView(_ view: DeepColorMeshView, context _: Context) {
        view.isFlowing = self.isFlowing
        view.show(self.theme, frame: self.frame)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView _: DeepColorMeshView, context _: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

private struct DeepColorScope: ViewModifier {
    let subject: DeepColorSubject

    @Environment(PlayerService.self) private var playerService
    @Environment(\.colorScheme) private var colorScheme
    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @State private var settings = SettingsManager.shared

    private struct Request: Equatable {
        let subject: DeepColorSubject
        let artwork: [URL]
        let upcoming: [URL]
    }

    func body(content: Content) -> some View {
        let theme = self.theme
        let request = self.request
        let service = self.subject.service
        content
            .background {
                if let theme {
                    DeepColorBackdrop(style: self.isCovered ? .still : self.settings.backgroundStyle, subject: self.subject, theme: theme).ignoresSafeArea()
                }
            }
            .environment(service)
            .environment(\.deepColorTheme, theme)
            .environment(\.colorScheme, theme == nil ? self.colorScheme : self.themeScheme)
            .tint(theme?.accent.color)
            .task(id: request) {
                guard let request else { return }
                await service.followTrack(artwork: request.artwork)
                await service.preload(artwork: request.upcoming)
            }
    }

    private var isCovered: Bool {
        self.subject == .window(.music) && self.playerService.showFullScreenPlayer
    }

    private var themeScheme: ColorScheme {
        self.subject == .nowPlaying ? .dark : self.colorScheme
    }

    private var request: Request? {
        guard self.settings.deepColorMatchEnabled else { return nil }
        if self.subject == .window(.video) {
            return Request(subject: self.subject, artwork: self.youtubePlayer.currentVideo?.colorArtwork ?? [], upcoming: [])
        }
        let player = self.playerService
        let next = player.activePlaybackQueueIndex.flatMap { player.queue[safe: $0 + 1] }
        return Request(subject: self.subject, artwork: Self.artwork(of: player.currentTrack), upcoming: Self.artwork(of: next))
    }

    private static func artwork(of track: Song?) -> [URL] {
        [track?.thumbnailURL?.highQualityThumbnailURL, track?.fallbackThumbnailURL].compactMap(\.self)
    }

    private var theme: DeepColorTheme? {
        guard self.settings.deepColorMatchEnabled else { return nil }
        let service = self.subject.service
        return self.subject.theme(
            playback: service.trackPalette,
            page: service.pagePalette,
            scheme: self.themeScheme,
            matchesHome: self.settings.matchesHomeBackground,
            watchingVideo: self.subject == .window(.video) && self.youtubePlayer.activeInlineVideoId != nil
        )
    }
}

private struct DeepColorPage: ViewModifier {
    let artwork: [URL]

    @Environment(DeepColorService.self) private var service: DeepColorService?
    @State private var id = UUID()
    @State private var settings = SettingsManager.shared

    func body(content: Content) -> some View {
        content
            .task(id: self.request) {
                if self.request.isEmpty {
                    self.service?.closePage(self.id)
                } else {
                    await self.service?.openPage(self.id, artwork: self.request)
                }
            }
            .onAppear {
                if !self.request.isEmpty {
                    self.service?.openPage(self.id, showing: self.request)
                }
            }
            .onDisappear { self.service?.closePage(self.id) }
    }

    private var request: [URL] {
        self.settings.deepColorMatchEnabled ? self.artwork : []
    }
}

private struct DeepColorText: ViewModifier {
    @Environment(\.deepColorTheme) private var theme

    func body(content: Content) -> some View {
        if let theme {
            content.foregroundStyle(theme.primary.color, theme.secondary.color, theme.tertiary.color)
        } else {
            content
        }
    }
}
