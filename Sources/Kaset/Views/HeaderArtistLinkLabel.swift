import SwiftUI

struct HeaderArtistLinkLabel: View {
    let name: String
    let usesAccent: Bool

    @State private var isHovering = false

    var body: some View {
        Text(self.name)
            .windowFont(.largeTitle)
            .foregroundStyle(self.foregroundStyle)
            .animation(.easeInOut(duration: 0.15), value: self.isHovering)
            .onHover { hovering in
                self.isHovering = hovering
            }
    }

    private var foregroundStyle: AnyShapeStyle {
        if self.usesAccent {
            return AnyShapeStyle(.artworkAccent.opacity(self.isHovering ? 0.75 : 1))
        }
        return self.isHovering ? AnyShapeStyle(.artworkPrimary) : AnyShapeStyle(.artworkSecondary)
    }
}
