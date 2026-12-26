import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Kaset

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        self.state = self.state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return self.state ^ (self.state >> 29)
    }
}

@Suite("Deep Color Match")
struct DeepColorTests {
    private static let red = OKLabColor(red: 0.9, green: 0.15, blue: 0.1)
    private static let yellow = OKLabColor(red: 0.95, green: 0.85, blue: 0.2)
    private static let navy = OKLabColor(red: 0.05, green: 0.1, blue: 0.35)
    private static let gray = OKLabColor(red: 0.5, green: 0.5, blue: 0.5)
    private static let white = OKLabColor(red: 1, green: 1, blue: 1)

    private static func pixels(_ parts: [(OKLabColor, Int)]) -> [OKLabColor] {
        parts.flatMap { Array(repeating: $0.0, count: $0.1) }
    }

    @Test("OKLab round-trips through sRGB")
    func roundTrip() {
        for rgb in [SIMD3(0.2, 0.4, 0.8), SIMD3(0.9, 0.1, 0.1), SIMD3(1, 1, 1), SIMD3(0.0, 0.0, 0.0)] {
            let result = OKLabColor(red: rgb.x, green: rgb.y, blue: rgb.z).displayRGB
            for channel in 0 ..< 3 {
                #expect(abs(result[channel] - rgb[channel]) < 0.002)
            }
        }
    }

    @Test("Toning keeps the hue and stays inside sRGB")
    func toning() {
        let toned = Self.red.toned(lightness: 0.9, chroma: 0.3)
        #expect(toned.chroma < 0.3)
        #expect(Self.red.hueDistance(to: toned) < 0.01)
    }

    @Test("A vivid minority hue becomes the accent of a dominant one")
    func accentSelection() throws {
        let palette = try #require(ArtworkPalette.palette(of: Self.pixels([(Self.red, 1200), (Self.yellow, 300)])))
        #expect(palette.lead.hueDistance(to: Self.red) < 0.05)
        #expect(palette.accent.hueDistance(to: Self.yellow) < 0.05)
    }

    @Test("Stray pixels do not choose the accent")
    func accentIgnoresNoise() throws {
        let palette = try #require(ArtworkPalette.palette(of: Self.pixels([(Self.red, 1570), (Self.yellow, 30)])))
        #expect(palette.accent.hueDistance(to: Self.red) < 0.05)
    }

    @Test("Monochrome artwork stays neutral")
    func neutralArtwork() throws {
        let palette = try #require(ArtworkPalette.palette(of: Self.pixels([(Self.gray, 1000), (Self.white, 600)])))
        for depth in [DeepColorTheme.Depth.ambient, .immersive] {
            let theme = DeepColorTheme(palette: palette, depth: depth, colorScheme: .dark)
            for color in theme.mesh + [theme.accent, theme.primary, theme.secondary] {
                #expect(color.chroma < 0.005)
            }
        }
    }

    @Test("Empty artwork has no palette")
    func emptyArtwork() {
        #expect(ArtworkPalette.palette(of: []) == nil)
    }

    @Test("Text stays readable on every background colour", arguments: [ColorScheme.dark, .light])
    func contrast(scheme: ColorScheme) throws {
        let artworks: [[(OKLabColor, Int)]] = [
            [(Self.red, 1200), (Self.yellow, 400)],
            [(Self.navy, 1000), (Self.white, 600)],
            [(Self.yellow, 1500), (Self.gray, 100)],
            [(Self.gray, 800), (Self.white, 800)],
        ]
        for artwork in artworks {
            let palette = try #require(ArtworkPalette.palette(of: Self.pixels(artwork)))
            for depth in [DeepColorTheme.Depth.ambient, .immersive] {
                let theme = DeepColorTheme(palette: palette, depth: depth, colorScheme: scheme, motion: depth == .ambient ? .calm : .lively)
                #expect(theme.mesh.count == 6)
                for background in theme.textBackgrounds {
                    #expect(theme.primary.contrast(with: background) >= 5.9)
                    #expect(theme.secondary.contrast(with: background) >= 4.4)
                    #expect(theme.accent.contrast(with: background) >= 4.4)
                }
                let button = theme.base.mixed(with: theme.surface, amount: DeepColorTheme.surfaceOpacity)
                #expect(theme.accent.contrast(with: button) >= 4.5)
                #expect(theme.onAccent.contrast(with: theme.accent) >= 4.4)
            }
        }
    }

    @Test("Contrast holds for arbitrary artwork", arguments: [ColorScheme.dark, .light])
    func contrastOnArbitraryArtwork(scheme: ColorScheme) throws {
        var random = SeededGenerator(state: 42)
        let channel = 0.0 ... 1
        let reported = [OKLabColor(red: 46 / 255, green: 245 / 255, blue: 52 / 255), OKLabColor(red: 189 / 255, green: 52 / 255, blue: 194 / 255)]
        let generated = (0 ..< 400).map { _ in
            (0 ..< 3).map { _ in OKLabColor(red: .random(in: channel, using: &random), green: .random(in: channel, using: &random), blue: .random(in: channel, using: &random)) }
        }
        for colors in [reported] + generated {
            let palette = try #require(ArtworkPalette(swatches: zip(colors, [0.7, 0.3, 0.2]).map { .init(color: $0, share: $1) }))
            for (depth, motion) in [(DeepColorTheme.Depth.ambient, DeepColorTheme.Motion.calm), (.immersive, .flowing), (.immersive, .lively)] {
                let theme = DeepColorTheme(palette: palette, depth: depth, colorScheme: scheme, motion: motion)
                let offset = scheme == .dark ? 1.0 : -1.0
                for background in theme.textBackgrounds {
                    let rgb = (background.displayRGB * 255 + offset).rounded(.toNearestOrEven).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255)) / 255
                    let rendered = OKLabColor(red: rgb.x, green: rgb.y, blue: rgb.z)
                    for (color, target) in [(theme.primary, 6.0), (theme.secondary, 4.5), (theme.tertiary, 4.5), (theme.accent, 4.5)] {
                        #expect(color.contrast(with: background) >= target * 1.02)
                        #expect(color.contrast(with: rendered) >= target)
                    }
                }
            }
        }
    }

    @Test("Live video recolors the mesh and keeps the thumbnail controls readable", arguments: [ColorScheme.dark, .light])
    func liveMesh(scheme: ColorScheme) throws {
        let frame = try #require(ArtworkPalette(swatches: [.init(color: Self.red, share: 1)]))
        for original in [Self.white, Self.gray, Self.yellow, Self.navy] {
            let thumbnail = try #require(ArtworkPalette(swatches: [.init(color: original, share: 1)]))
            let theme = DeepColorTheme(palette: thumbnail, depth: .immersive, colorScheme: scheme)
            let live = DeepColorMeshState(theme: theme, frame: frame)
            let initial = DeepColorMeshState(theme: theme)
            #expect(live.base == initial.base)
            #expect(live.mesh != initial.mesh)
            for color in theme.liveMesh(frame) {
                let scale = scheme == .dark ? 1 + theme.motion.relief : 1 - theme.motion.relief
                let peak = color.toned(lightness: color.lightness * scale, chroma: color.chroma)
                for background in [peak, peak.mixed(with: theme.surface, amount: DeepColorTheme.surfaceOpacity)] {
                    #expect(theme.primary.contrast(with: background) >= 6)
                    #expect(theme.accent.contrast(with: background) >= 4.5)
                    #expect(theme.secondary.contrast(with: background) >= 4.5)
                    #expect(theme.tertiary.contrast(with: background) >= 4.5)
                }
            }
        }
    }

    @Test("The initial mesh is settled and only changed palettes need a transition")
    func meshTransition() throws {
        let palette = try #require(ArtworkPalette(swatches: [.init(color: Self.red, share: 1)]))
        let theme = DeepColorTheme(palette: .neutral, depth: .immersive, colorScheme: .dark)
        let start = DeepColorMeshState(theme: theme)
        let end = DeepColorMeshState(theme: theme, frame: palette)
        let initial = DeepColorMeshView.Transition(from: nil, to: start, start: 0)
        #expect(initial.isFinished(at: 0))
        #expect(initial.state(at: 0) == start)
        let change = DeepColorMeshView.Transition(from: start, to: end, start: 0)
        #expect(change.state(at: 0) == start)
        #expect(change.state(at: DeepColorMeshView.Transition.duration / 2) == start.mixed(with: end, progress: 0.875))
        #expect(change.state(at: DeepColorMeshView.Transition.duration) == end)
    }

    @Test("Transparent artwork has no palette and black artwork keeps one")
    func transparency() async throws {
        #expect(await ArtworkPalette.extract(from: Self.image(alpha: 0)) == nil)
        let black = try #require(await ArtworkPalette.extract(from: Self.image(alpha: 1)))
        #expect(black.lead.lightness < 0.05)
    }

    private static func image(alpha: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 20))
        image.lockFocus()
        NSColor(srgbRed: 0, green: 0, blue: 0, alpha: alpha).set()
        NSRect(x: 0, y: 0, width: 20, height: 20).fill(using: .copy)
        image.unlockFocus()
        return image
    }

    @Test("The ambient background is darker and calmer than the immersive one")
    func depth() throws {
        let palette = try #require(ArtworkPalette.palette(of: Self.pixels([(Self.red, 1600)])))
        let ambient = DeepColorTheme(palette: palette, depth: .ambient, colorScheme: .dark)
        let immersive = DeepColorTheme(palette: palette, depth: .immersive, colorScheme: .dark)
        #expect(ambient.mesh[0].lightness < immersive.mesh[0].lightness)
        #expect(ambient.mesh[0].chroma < immersive.mesh[0].chroma)
    }
}

@Suite("Appearance options")
@MainActor
struct AppearanceOptionTests {
    private static let red = OKLabColor(red: 0.9, green: 0.15, blue: 0.1)

    @Test("A neutral backdrop keeps the track accent")
    func neutralBackdrop() throws {
        let palette = try #require(ArtworkPalette(swatches: [.init(color: Self.red, share: 1)]))
        let theme = DeepColorTheme(palette: palette, backdrop: .neutral, depth: .ambient, colorScheme: .dark)
        #expect((theme.mesh + [theme.base, theme.surface]).allSatisfy { $0.chroma < 0.005 })
        #expect(theme.accent.hueDistance(to: Self.red) < 0.05)
        #expect(theme.accent.chroma > 0.05)
        #expect(theme.secondary.hueDistance(to: Self.red) < 0.05 && theme.secondary.chroma > 0.05)
    }

    @Test("Surfaces stand apart from the background and keep its hue", arguments: [ColorScheme.dark, .light])
    func surface(scheme: ColorScheme) throws {
        let palette = try #require(ArtworkPalette(swatches: [.init(color: Self.red, share: 1)]))
        for depth in [DeepColorTheme.Depth.ambient, .immersive] {
            let theme = DeepColorTheme(palette: palette, depth: depth, colorScheme: scheme)
            #expect(abs(theme.surface.lightness - theme.mesh[0].lightness) > 0.05)
            #expect(theme.surface.hueDistance(to: theme.mesh[0]) < 0.05)
            #expect(theme.primary.contrast(with: theme.surface) >= 3)
        }
    }

    @Test("The edge effect is full at the window edge and ends without a step")
    func edgeFalloff() {
        for curve in [EdgeFalloff.blur, EdgeFalloff.background] {
            let samples = stride(from: 0.0, through: 1, by: 0.125).map(curve)
            #expect(samples.first == 1)
            #expect(samples.last == 0)
            #expect(zip(samples, samples.dropFirst()).allSatisfy { $0 > $1 })
        }
        #expect(EdgeFalloff.blur(at: 0.9) < 0.01)
    }

    @Test("Edge gradients use the background colours next to them", arguments: [ColorScheme.dark, .light])
    func edgeColors(scheme: ColorScheme) throws {
        let palette = try #require(ArtworkPalette(swatches: [.init(color: Self.red, share: 1)]))
        for depth in [DeepColorTheme.Depth.ambient, .immersive] {
            let theme = DeepColorTheme(palette: palette, depth: depth, colorScheme: scheme)
            #expect(abs(theme.topEdge.lightness - theme.mesh[0].lightness) < 0.001)
            let range = [theme.base.lightness, theme.mesh[0].lightness].sorted()
            #expect((range[0] ... range[1]).contains(theme.bottomEdge.lightness))
        }
    }

    @Test("Appearance options persist", arguments: [true, false])
    func persistence(value: Bool) throws {
        let name = "AppearanceOptionTests.\(value)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let options: [ReferenceWritableKeyPath<SettingsManager, Bool>] = [
            \.deepColorMatchEnabled, \.matchesHomeBackground, \.progressiveBlurEnabled,
        ]
        let manager = SettingsManager(defaults: defaults, applyLocalization: { _ = $0 })
        #expect(options.allSatisfy { !manager[keyPath: $0] })
        options.forEach { manager[keyPath: $0] = value }
        let reloaded = SettingsManager(defaults: defaults, applyLocalization: { _ = $0 })
        #expect(options.allSatisfy { reloaded[keyPath: $0] == value })
    }
}

@Suite("Deep Color service")
@MainActor
struct DeepColorServiceTests {
    private static let first = URL(fileURLWithPath: "/first")
    private static let second = URL(fileURLWithPath: "/second")
    private static let missing = URL(fileURLWithPath: "/missing")

    private static func palette(_ red: Double) -> ArtworkPalette? {
        ArtworkPalette(swatches: [.init(color: OKLabColor(red: red, green: 0.2, blue: 0.2), share: 1)])
    }

    private static func service() -> DeepColorService {
        DeepColorService(handoffDelay: .zero) { url in
            switch url {
            case Self.first: await Self.palette(0.9)
            case Self.second: await Self.palette(0.4)
            default: nil
            }
        }
    }

    @Test("The music mini player shares music colors and stays isolated from YouTube")
    func sourceIsolation() {
        let music = DeepColorSubject.window(.music).service
        let video = DeepColorSubject.window(.video).service
        #expect(DeepColorSubject.nowPlaying.service === music)
        #expect(video !== music)
    }

    @Test("YouTube uses the supplied thumbnail first and can color direct video links")
    func videoArtwork() throws {
        var video = YouTubePlayingVideo(videoId: "example")
        let fallback = try #require(URL(string: "https://i.ytimg.com/vi/example/mqdefault.jpg"))
        #expect(video.colorArtwork == [fallback])
        video.thumbnailURL = Self.first
        #expect(video.colorArtwork == [Self.first, fallback])
    }

    @Test("Playlists try the cover once and fall back to a thumbnail derived from the video ID")
    func playlistArtwork() throws {
        var playlist = YouTubePlaylist(source: .playlist(.list(id: "playlist")), title: "Playlist")
        var video = YouTubeVideo(videoId: "example", title: "Example")
        let fallback = try #require(URL(string: "https://i.ytimg.com/vi/example/mqdefault.jpg"))
        #expect(YouTubePlaylistDetail(playlist: playlist, videos: [video]).colorArtwork == [fallback])
        playlist.thumbnailURL = Self.first
        video.thumbnailURL = Self.first
        #expect(YouTubePlaylistDetail(playlist: playlist, videos: [video]).colorArtwork == [Self.first, fallback])
        video.thumbnailURL = Self.second
        #expect(YouTubePlaylistDetail(playlist: playlist, videos: [video]).colorArtwork == [Self.first, Self.second, fallback])
        #expect(YouTubePlaylistDetail(playlist: playlist, videos: []).colorArtwork == [Self.first])
    }

    @Test("Search reserves space only for the stationary themed fade")
    func searchInset() {
        var environment = EnvironmentValues()
        #expect(environment.themedTopFadeHeight == 0)
        environment.deepColorTheme = DeepColorTheme(palette: .neutral, depth: .ambient, colorScheme: .dark)
        #expect(environment.themedTopFadeHeight == 20)
        environment.usesProgressiveBlur = true
        #expect(environment.themedTopFadeHeight == 0)
    }

    @Test("Watching a video follows its artwork even with Home Background off and a previous page still closing")
    func watchColors() throws {
        let video = try #require(Self.palette(0.9))
        let page = try #require(Self.palette(0.4))
        let source = DeepColorSubject.window(.video)
        let watch = source.theme(playback: video, page: page, scheme: .dark, matchesHome: false, watchingVideo: true)
        #expect(watch == DeepColorTheme(palette: video, depth: .immersive, colorScheme: .dark))
        let channel = source.theme(playback: video, page: page, scheme: .dark, matchesHome: false, watchingVideo: false)
        #expect(channel == DeepColorTheme(palette: page, depth: .immersive, colorScheme: .dark, motion: .flowing))
        let home = source.theme(playback: video, page: nil, scheme: .dark, matchesHome: false, watchingVideo: false)
        #expect(home == DeepColorTheme(palette: video, backdrop: .neutral, depth: .ambient, colorScheme: .dark))
    }

    @Test("The track falls back to the next artwork and clears without one")
    func track() async {
        let service = Self.service()
        await service.followTrack(artwork: [Self.missing, Self.second])
        #expect(service.trackPalette == Self.palette(0.4))
        await service.followTrack(artwork: [])
        #expect(service.trackPalette == nil)
    }

    @Test("The newest page wins and closing it restores the previous one")
    func pageStack() async {
        let service = Self.service()
        let (album, artist) = (UUID(), UUID())
        await service.openPage(album, artwork: [Self.first])
        await service.openPage(artist, artwork: [Self.second])
        #expect(service.pagePalette == Self.palette(0.4))
        service.closePage(artist)
        await service.finishHandoff()
        #expect(service.pagePalette == Self.palette(0.9))
        service.closePage(album)
        await service.finishHandoff()
        #expect(service.pagePalette == nil)
    }

    @Test("A page reuses the current track’s cached colors immediately")
    func knownPage() async {
        let service = Self.service()
        await service.openPage(UUID(), artwork: [Self.first])
        await service.followTrack(artwork: [Self.second])
        service.openPage(UUID(), showing: [Self.second])
        #expect(service.pagePalette == Self.palette(0.4))
    }

    @Test("Moving between pages never drops to the track colours")
    func pageHandoff() async {
        let service = Self.service()
        let (album, artist) = (UUID(), UUID())
        await service.openPage(album, artwork: [Self.first])
        service.closePage(album)
        service.openPage(artist)
        await service.finishHandoff()
        #expect(service.pagePalette == Self.palette(0.9))
        await service.openPage(artist, artwork: [Self.second])
        #expect(service.pagePalette == Self.palette(0.4))
    }

    @Test("Failed full artwork keeps the colours found in the preview")
    func failedFullArtwork() async {
        let service = Self.service()
        let album = UUID()
        await service.openPage(album, artwork: [Self.first])
        await service.openPage(album, artwork: [Self.missing])
        #expect(service.pagePalette == Self.palette(0.9))
    }

    @Test("A page falls back to its preview when the full artwork fails")
    func previewFallback() async {
        let service = Self.service()
        await service.openPage(UUID(), artwork: [Self.missing, Self.second])
        #expect(service.pagePalette == Self.palette(0.4))
    }

    @Test("A page without usable artwork does not inherit a closed page's colours")
    func missingArtwork() async {
        let service = Self.service()
        let (album, broken) = (UUID(), UUID())
        await service.openPage(album, artwork: [Self.first])
        service.openPage(broken)
        service.closePage(album)
        await service.openPage(broken, artwork: [Self.missing])
        #expect(service.pagePalette == nil)
    }
}
