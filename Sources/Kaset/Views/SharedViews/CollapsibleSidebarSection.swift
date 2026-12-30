import SwiftUI

struct CollapsibleSidebarSection<Rows: View, Accessory: View>: View {
    @Environment(\.mainWindowScale) private var scale
    let section: SidebarSection
    @ViewBuilder let rows: () -> Rows
    @ViewBuilder let accessory: () -> Accessory

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settings = SettingsManager.shared

    var body: some View {
        HStack(spacing: 0) {
            self.disclosure
            self.accessory()
        }
        .sidebarChrome()
        .padding(.top, SidebarMetrics.gap)
        .sidebarListRow()
        if !self.isCollapsed {
            self.rows()
        }
    }

    private var isCollapsed: Bool {
        self.settings.collapsedSidebarSections.contains(self.section)
    }

    private var disclosure: some View {
        Button(action: self.toggle) {
            HStack(spacing: SidebarMetrics.gap) {
                Image(systemName: "chevron.down")
                    .windowFont(size: 8, weight: .semibold)
                    .rotationEffect(.degrees(self.isCollapsed ? -90 : 0))
                    .flipsForRightToLeftLayoutDirection(true)
                    .frame(width: 12)
                    .accessibilityHidden(true)
                Text(self.section.title)
                    .windowFont(size: 11, weight: .medium)
                    .lineLimit(1)
                Spacer(minLength: SidebarMetrics.gap)
            }
            .padding(.leading, SidebarMetrics.gap)
            .frame(minHeight: self.scale.scaled(24))
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarPressStyle())
        .foregroundStyle(.artworkSecondary)
        .accessibilityLabel(self.section.title)
        .accessibilityValue(self.isCollapsed ? String(localized: "Collapsed") : String(localized: "Expanded"))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier(AccessibilityID.Sidebar.section(self.section))
    }

    private func toggle() {
        withAnimation(self.reduceMotion ? nil : AppAnimation.smooth) {
            self.settings.collapsedSidebarSections.formSymmetricDifference([self.section])
        }
    }
}

extension CollapsibleSidebarSection where Accessory == EmptyView {
    init(section: SidebarSection, @ViewBuilder rows: @escaping () -> Rows) {
        self.init(section: section, rows: rows, accessory: { EmptyView() })
    }
}

struct SidebarHeaderIcon: View {
    let systemImage: String

    @State private var isHovering = false

    var body: some View {
        Image(systemName: self.systemImage)
            .windowFont(size: 11, weight: .medium)
            .foregroundStyle(self.isHovering ? .artworkPrimary : .artworkSecondary)
            .frame(width: 26, height: 24)
            .contentShape(Rectangle())
            .onHover { self.isHovering = $0 }
    }
}
