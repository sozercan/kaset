import SwiftUI

extension EnvironmentValues {
    @Entry var deepColorTheme: DeepColorTheme?
}

enum DeepColorSubject {
    case window
    case nowPlaying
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
    let isFlowing: Bool

    @Environment(\.deepColorTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        ZStack {
            if let theme {
                DeepColorMesh(theme: theme, isFlowing: self.isFlowing && !self.reduceMotion && !self.isLowPower)
                    .transition(.opacity)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            self.isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

private struct DeepColorMesh: NSViewRepresentable {
    let theme: DeepColorTheme
    let isFlowing: Bool

    func makeNSView(context _: Context) -> DeepColorMeshView {
        DeepColorMeshView()
    }

    func updateNSView(_ view: DeepColorMeshView, context _: Context) {
        view.isFlowing = self.isFlowing
        view.show(self.theme)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView _: DeepColorMeshView, context _: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

private struct DeepColorScope: ViewModifier {
    let subject: DeepColorSubject

    @Environment(PlayerService.self) private var playerService
    @Environment(\.colorScheme) private var colorScheme
    @State private var service = DeepColorService.shared
    @State private var settings = SettingsManager.shared

    private struct Request: Equatable {
        let isEnabled: Bool
        let artwork: [URL]
        let upcoming: [URL]
    }

    func body(content: Content) -> some View {
        let theme = self.theme
        content
            .background { DeepColorBackdrop(isFlowing: self.settings.animatesBackground && !self.isCovered).ignoresSafeArea() }
            .environment(\.deepColorTheme, theme)
            .environment(\.colorScheme, theme == nil ? self.colorScheme : self.themeScheme)
            .tint(theme?.accent.color)
            .task(id: self.request) {
                guard self.request.isEnabled else { return }
                await self.service.followTrack(artwork: self.request.artwork)
                await self.service.preload(artwork: self.request.upcoming)
            }
    }

    private var isCovered: Bool {
        self.subject == .window && self.playerService.showFullScreenPlayer
    }

    private var themeScheme: ColorScheme {
        self.subject == .nowPlaying ? .dark : self.colorScheme
    }

    private var isEnabled: Bool {
        self.settings.deepColorMatchEnabled && (self.subject == .nowPlaying || self.settings.appSource == .music)
    }

    private var request: Request {
        let player = self.playerService
        let next = player.activePlaybackQueueIndex.flatMap { player.queue[safe: $0 + 1] }
        return Request(isEnabled: self.isEnabled, artwork: Self.artwork(of: player.currentTrack), upcoming: Self.artwork(of: next))
    }

    private static func artwork(of track: Song?) -> [URL] {
        [track?.thumbnailURL?.highQualityThumbnailURL, track?.fallbackThumbnailURL].compactMap(\.self)
    }

    private var theme: DeepColorTheme? {
        guard self.isEnabled else { return nil }
        if self.subject == .window, let page = self.service.pagePalette {
            return DeepColorTheme(palette: page, depth: .immersive, colorScheme: self.themeScheme, motion: .flowing)
        }
        return DeepColorTheme(
            palette: self.service.trackPalette ?? .neutral,
            backdrop: self.subject == .window && !self.settings.matchesHomeBackground ? .neutral : nil,
            depth: self.subject == .window ? .ambient : .immersive,
            colorScheme: self.themeScheme,
            motion: self.subject == .window ? .calm : .lively
        )
    }
}

private struct DeepColorPage: ViewModifier {
    let artwork: [URL]

    @State private var id = UUID()
    @State private var settings = SettingsManager.shared

    func body(content: Content) -> some View {
        content
            .task(id: self.request) {
                if self.request.isEmpty {
                    DeepColorService.shared.closePage(self.id)
                } else {
                    await DeepColorService.shared.openPage(self.id, artwork: self.request)
                }
            }
            .onAppear {
                if !self.request.isEmpty {
                    DeepColorService.shared.openPage(self.id, showing: self.request)
                }
            }
            .onDisappear { DeepColorService.shared.closePage(self.id) }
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
