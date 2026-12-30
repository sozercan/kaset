import SwiftUI
import Testing
@testable import Kaset

@MainActor
struct MainWindowScaleTests {
    @Test("Window scale defaults to actual size and ignores unsupported preferences", arguments: [0, 55, 115, 1000])
    func defaults(invalid: Int) throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        #expect(isolated.make().mainWindowScale == .standard)
        isolated.set(invalid, .mainWindowScale)
        #expect(isolated.make().mainWindowScale == .standard)
    }

    @Test("Menu steps stop at the limits and agree with the settings picker")
    func steps() {
        let scales = MainWindowScale.allCases
        #expect(scales.first?.smaller == nil)
        #expect(scales.last?.bigger == nil)
        for (lower, upper) in zip(scales, scales.dropFirst()) {
            #expect(lower.bigger == upper)
            #expect(upper.smaller == lower)
        }
    }

    @Test("Scale persists across source switches and relaunches", arguments: MainWindowScale.allCases)
    func persistence(scale: MainWindowScale) throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        let settings = isolated.make()
        settings.mainWindowScale = scale
        settings.appSource = .video
        #expect(settings.mainWindowScale == scale)
        #expect(isolated.stored(.mainWindowScale) as? Int == scale.rawValue)
        #expect(isolated.make().mainWindowScale == scale)
    }

    @Test("Text is rasterized at the requested point size", arguments: MainWindowScale.allCases, [1.0, 2.0])
    func nativeText(scale: MainWindowScale, backing: CGFloat) throws {
        let label = Text(verbatim: "Kaset 123 한글")
        let actual = label.windowFont(size: 20, weight: .medium).environment(\.mainWindowScale, scale)
        let reference = label.font(.system(size: CGFloat(scale.rawValue) / 5, weight: .medium))
        let observed = try self.render(actual, backing: backing)
        let expected = try self.render(reference, backing: backing)
        #expect(observed == expected)
    }

    @Test("Scaled text styles reflow inside a native hosting view")
    func intrinsicSize() {
        let label = Text(verbatim: "Kaset title").windowFont(.title2, weight: .bold)
        let initial = NSHostingView(rootView: label).fittingSize
        let enlarged = NSHostingView(rootView: label.environment(\.mainWindowScale, .largest)).fittingSize
        let reduced = NSHostingView(rootView: label.environment(\.mainWindowScale, .smallest)).fittingSize
        #expect(enlarged.width > initial.width)
        #expect(enlarged.height > initial.height)
        #expect(reduced.width < initial.width)
        #expect(reduced.height < initial.height)
    }

    @Test("Compact transport keeps timestamps visible at the same seek fraction", arguments: MainWindowScale.allCases)
    func compactTimeline(scale: MainWindowScale) throws {
        func lane(duration: TimeInterval) -> some View {
            PlayerBarProgressLane(
                scrub: .constant(.idle),
                progress: duration / 2,
                duration: duration,
                identity: "test",
                isLive: false,
                canSeek: true,
                isLoading: false,
                controlsWidth: scale.scaled(266),
                onSeek: { _ in Issue.record("Rendering the timeline triggered a seek") }
            )
            .frame(width: scale.scaled(300))
            .environment(\.mainWindowScale, scale)
        }
        let first = try self.render(lane(duration: 120), backing: 2)
        let second = try self.render(lane(duration: 240), backing: 2)
        #expect(first != second)
    }

    @Test("The episode card follows the artwork width", arguments: MainWindowScale.allCases)
    func podcastCard(scale: MainWindowScale) {
        let episode = PodcastEpisode(
            id: "episode", title: "Title", showTitle: "Show", showBrowseId: nil,
            description: nil, thumbnailURL: nil, publishedDate: nil, duration: nil,
            durationSeconds: 120, playbackProgress: 0, isPlayed: false
        )
        let card = PodcastEpisodeCard(episode: episode) { Issue.record("Measuring the card triggered playback") }
            .environment(\.mainWindowScale, scale)
        let size = NSHostingView(rootView: card).fittingSize
        #expect(size.width == CGFloat(scale.rawValue * 2))
        #expect(size.height > scale.scaled(112))
    }

    @Test("The scaled volume panel stays centered above the button", arguments: MainWindowScale.allCases)
    func volumePanel(scale: MainWindowScale) {
        let layout = PlayerBarVolumeLayout(scale: scale)
        let anchor = CGPoint(x: -120, y: 30)
        let frame = layout.frame(above: anchor)
        #expect(abs(frame.midX - anchor.x) < 0.001)
        #expect(frame.minY == anchor.y)
        #expect(abs(frame.width - scale.scaled(90)) < 0.001)
        #expect(abs(frame.height - scale.scaled(198)) < 0.001)
        let slider = PlayerBarVerticalSlider(value: .constant(0.5), accessibilityLabel: "Volume")
            .environment(\.mainWindowScale, scale)
        let size = NSHostingView(rootView: slider).fittingSize
        #expect(abs(size.width - scale.scaled(28)) < 1)
        #expect(abs(size.height - scale.scaled(122)) < 1)
    }

    private func render(_ view: some View, backing: CGFloat) throws -> Data {
        let renderer = ImageRenderer(content: view.fixedSize())
        renderer.scale = backing
        let image = try #require(renderer.cgImage)
        return try #require(image.dataProvider?.data) as Data
    }
}
