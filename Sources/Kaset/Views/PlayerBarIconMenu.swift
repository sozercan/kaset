import SwiftUI

struct PlayerBarIconMenu<MenuContent: View, Icon: View>: View {
    var isSelected = false
    var accessibilityID: String?
    var accessibilityLabel: String?
    @ViewBuilder var menuContent: () -> MenuContent
    @ViewBuilder var icon: () -> Icon

    @Environment(\.mainWindowScale) private var scale

    var body: some View {
        let size = self.scale.scaled(PlayerBarLayout.iconButtonSize)
        ZStack {
            self.icon()
                .accessibilityHidden(true)

            Menu {
                self.menuContent()
            } label: {
                Label {
                    Text(self.accessibilityLabel ?? "")
                } icon: {
                    Image(nsImage: NSImage(size: NSSize(width: size, height: size)))
                }
                .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .playerBarAccessibility(id: self.accessibilityID, label: self.accessibilityLabel)
        }
        .playerBarIconChrome(isSelected: self.isSelected)
    }
}
