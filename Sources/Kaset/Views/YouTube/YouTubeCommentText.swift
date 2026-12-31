import SwiftUI

struct YouTubeCommentText: View {
    let text: String
    let videoDuration: TimeInterval?

    @Environment(\.openURL) private var openURL
    @Environment(\.deepColorTheme) private var theme

    var body: some View {
        self.linkedText
            .textSelection(.enabled)
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                GeometryReader { proxy in
                    ForEach(Self.linkAreas(in: layouts, proxy: proxy)) { area in
                        Button {
                            self.openURL(area.url)
                        } label: {
                            Color.clear
                                .frame(width: area.frame.width, height: area.frame.height)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointerStyle(.link)
                        .position(x: area.frame.midX, y: area.frame.midY)
                    }
                }
                .accessibilityHidden(true)
            }
    }

    private var linkedText: Text {
        let accent = self.theme?.accent.color ?? .accentColor
        return YouTubeCommentTimestamps.segments(of: self.text, videoDuration: self.videoDuration)
            .map { Self.text(for: $0, accent: accent) }
            .reduce(Text(verbatim: ""), +)
    }

    private static func text(for segment: YouTubeCommentTimestamps.Segment, accent: Color) -> Text {
        guard let url = segment.link else { return Text(verbatim: segment.text) }
        var link = AttributedString(segment.text)
        link.link = url
        link.foregroundColor = accent
        return Text(link).customAttribute(LinkAttribute(url: url))
    }

    private static func linkAreas(in layouts: Text.LayoutKey.Value, proxy: GeometryProxy) -> [LinkArea] {
        var areas: [LinkArea] = []
        for anchored in layouts {
            let origin = proxy[anchored.origin]
            for run in anchored.layout.joined() {
                guard let url = run[LinkAttribute.self]?.url else { continue }
                let frame = run.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                areas.append(LinkArea(id: areas.count, url: url, frame: frame))
            }
        }
        return areas
    }

    private struct LinkAttribute: TextAttribute {
        let url: URL
    }

    private struct LinkArea: Identifiable {
        let id: Int
        let url: URL
        let frame: CGRect
    }
}
