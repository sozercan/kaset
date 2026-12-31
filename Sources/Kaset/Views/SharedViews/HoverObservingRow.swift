import SwiftUI

struct HoverObservingRow<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    @State private var isHovered = false

    var body: some View {
        self.content(self.isHovered)
            .onHover { hovering in self.isHovered = hovering }
    }
}
