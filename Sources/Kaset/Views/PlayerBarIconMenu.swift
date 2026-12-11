import SwiftUI

struct PlayerBarIconMenu<MenuContent: View, Icon: View>: View {
    var isSelected = false
    var accessibilityID: String?
    var accessibilityLabel: String?
    @ViewBuilder var menuContent: () -> MenuContent
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        ZStack {
            self.icon()
                .accessibilityHidden(true)

            Menu {
                self.menuContent()
            } label: {
                Label {
                    Text(self.accessibilityLabel ?? "")
                } icon: {
                    Image(nsImage: NSImage(size: NSSize(width: 28, height: 28)))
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
