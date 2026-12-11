import AppKit
import SwiftUI

struct AmbientVideoBackdrop: View {
    let videoId: String?
    let thumbnailURL: URL?
    let style: AmbientBackdropStyle
    var liveFraction: Double?
    var storyboardSpec: String?

    @State private var palette: ColorExtractor.ColorPalette = .default
    @State private var thumbnailSwatches: [Color] = []
    @State private var frameSwatches: [[Color]] = []
    @State private var loadedVideoId: String?
    @State private var lowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    nonisolated static let animatedTimelineInterval: TimeInterval = 1.0 / 8.0

    var body: some View {
        let style = self.effectiveStyle
        Group {
            if style == .off {
                Color.clear
            } else if self.reduceTransparency {
                self.flatTint
            } else {
                ZStack {
                    Color(nsColor: .windowBackgroundColor)
                    self.ambientContent
                }
            }
        }
        .animation(.easeInOut(duration: 0.6), value: self.palette)
        .animation(.easeInOut(duration: 0.5), value: style)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)) { _ in
            self.lowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task(id: self.loadKey) {
            await self.load()
        }
    }

    private var loadKey: String {
        let style = self.effectiveStyle
        let hasStoryboardSpec = style == .live && self.storyboardSpec != nil
        return "\(self.videoId ?? "-")|\(style.rawValue)|\(hasStoryboardSpec)"
    }

    private var effectiveStyle: AmbientBackdropStyle {
        Self.effectiveStyle(
            requestedStyle: self.style,
            reduceMotion: self.reduceMotion,
            lowPowerModeEnabled: self.lowPowerModeEnabled
        )
    }

    nonisolated static func effectiveStyle(
        requestedStyle style: AmbientBackdropStyle,
        reduceMotion: Bool,
        lowPowerModeEnabled: Bool
    ) -> AmbientBackdropStyle {
        if style == .live, reduceMotion || lowPowerModeEnabled {
            return .soft
        }
        return style
    }

    private var ambientContent: some View {
        GeometryReader { geo in
            let style = self.effectiveStyle
            if style == .soft || self.reduceMotion {
                self.auroraLayer(size: geo.size, time: nil)
            } else {
                TimelineView(.periodic(from: .now, by: Self.animatedTimelineInterval)) { timeline in
                    self.auroraLayer(
                        size: geo.size,
                        time: timeline.date.timeIntervalSinceReferenceDate
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func auroraLayer(size: CGSize, time: TimeInterval?) -> some View {
        let frames = self.renderFrames
        let intensity: Double = self.effectiveStyle == .soft ? 0.7 : 1.0
        if frames.count <= 1 || self.reduceMotion {
            AmbientAuroraLayer(colors: frames.first ?? self.fallbackColors, size: size, time: time, intensity: intensity)
        } else {
            let position = (self.liveFraction ?? 0) * Double(frames.count - 1)
            let lower = min(max(Int(position.rounded(.down)), 0), frames.count - 1)
            let upper = min(lower + 1, frames.count - 1)
            let blend = position - Double(lower)
            let lowerColors = frames[lower].isEmpty ? self.fallbackColors : frames[lower]
            let upperColors = frames[upper].isEmpty ? self.fallbackColors : frames[upper]
            ZStack {
                AmbientAuroraLayer(colors: lowerColors, size: size, time: time, intensity: intensity)
                    .opacity(1 - blend)
                AmbientAuroraLayer(colors: upperColors, size: size, time: time, intensity: intensity)
                    .opacity(blend)
            }
            .animation(.easeInOut(duration: 0.7), value: self.liveFraction)
        }
    }

    private var colorsAreCurrent: Bool {
        self.loadedVideoId == self.videoId
    }

    private var currentPalette: ColorExtractor.ColorPalette {
        self.colorsAreCurrent ? self.palette : .default
    }

    private var renderFrames: [[Color]] {
        switch self.effectiveStyle {
        case .live where self.colorsAreCurrent && !self.frameSwatches.isEmpty:
            self.frameSwatches
        default:
            [self.fallbackColors]
        }
    }

    private var fallbackColors: [Color] {
        if self.colorsAreCurrent, !self.thumbnailSwatches.isEmpty {
            return self.thumbnailSwatches
        }
        return [self.currentPalette.primary, self.currentPalette.secondary]
    }

    private var flatTint: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [self.currentPalette.primary.opacity(0.14), .clear],
                startPoint: .top,
                endPoint: .center
            )
        }
    }

    private func load() async {
        let style = self.effectiveStyle
        guard style != .off else { return }

        let resolved = await self.loadThumbnailColors()
        if Task.isCancelled {
            return
        }
        let isNewVideo = self.loadedVideoId != self.videoId
        self.palette = resolved?.palette ?? .default
        self.thumbnailSwatches = resolved?.swatches ?? []
        if isNewVideo {
            self.frameSwatches = []
        }
        self.loadedVideoId = self.videoId

        guard style == .live else {
            self.frameSwatches = []
            return
        }

        let sets = await self.loadFrameSwatches()
        if Task.isCancelled {
            return
        }
        self.frameSwatches = sets
    }

    private func loadThumbnailColors() async -> (palette: ColorExtractor.ColorPalette, swatches: [Color])? {
        guard let url = self.thumbnailURL ?? self.fallbackThumbnailURL else { return nil }
        return await AmbientSwatchExtractor.loadPaletteAndSwatches(url: url, size: CGSize(width: 1280, height: 720))
    }

    private func loadFrameSwatches() async -> [[Color]] {
        if let spec = self.storyboardSpec, let sheet = StoryboardSheet(spec: spec) {
            let sets = await AmbientSwatchExtractor.loadStoryboardSwatches(sheet: sheet)
            if !sets.isEmpty {
                return sets
            }
        }

        var sets: [[Color]] = []
        for url in self.storyboardFrameURLs() {
            let swatches = await AmbientSwatchExtractor.loadSwatches(url: url, size: CGSize(width: 320, height: 180))
            if !swatches.isEmpty {
                sets.append(swatches)
            }
        }
        return sets
    }

    private var fallbackThumbnailURL: URL? {
        guard let videoId else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(videoId)/mqdefault.jpg")
    }

    private func storyboardFrameURLs() -> [URL] {
        guard let videoId else { return [] }
        return (1 ... 3).compactMap { URL(string: "https://i.ytimg.com/vi/\(videoId)/\($0).jpg") }
    }
}

extension View {
    func ambientVideoBackdrop(
        videoId: String?,
        thumbnailURL: URL?,
        style: AmbientBackdropStyle,
        liveFraction: Double?,
        storyboardSpec: String?
    ) -> some View {
        self.background {
            AmbientVideoBackdrop(
                videoId: videoId,
                thumbnailURL: thumbnailURL,
                style: style,
                liveFraction: liveFraction,
                storyboardSpec: storyboardSpec
            )
            .ignoresSafeArea()
        }
    }
}
