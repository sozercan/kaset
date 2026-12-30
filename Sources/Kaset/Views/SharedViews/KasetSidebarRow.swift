import SwiftUI

struct KasetSidebarRow: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.mainWindowScale) private var scale
    @Environment(\.sidebarRowSize) private var rowSize

    var body: some View {
        let metrics = SidebarMetrics(self.rowSize)
        Button(action: self.action) {
            HStack(spacing: SidebarMetrics.gap) {
                Image(systemName: self.systemImage)
                    .windowFont(size: metrics.iconSize)
                    .foregroundStyle(self.appearsActive ? AnyShapeStyle(.artworkAccent) : AnyShapeStyle(.artworkSecondary))
                    .frame(width: self.scale.scaled(metrics.iconWidth))
                    .accessibilityHidden(true)
                Text(self.title)
                    .windowFont(size: metrics.textSize)
                    .foregroundStyle(.artworkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, SidebarMetrics.gap)
            .frame(maxWidth: .infinity, minHeight: self.scale.scaled(metrics.rowHeight), alignment: .leading)
            .sidebarChrome(isSelected: self.isSelected)
        }
        .buttonStyle(SidebarPressStyle())
        .sidebarListRow()
        .accessibilityAddTraits(self.isSelected ? .isSelected : [])
    }
}
