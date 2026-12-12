import SwiftUI

struct PlayerBarIconButton<Icon: View>: View {
    let action: () -> Void
    var isSelected = false
    var accessibilityID: String?
    var accessibilityLabel: String?
    var accessibilityValue: String?
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        Button(action: self.action) {
            Label {
                Text(self.accessibilityLabel ?? "")
            } icon: {
                self.icon()
                    .playerBarIconChrome(isSelected: self.isSelected)
            }
            .labelStyle(.iconOnly)
        }
        .buttonStyle(PressScaleButtonStyle())
        .playerBarAccessibility(id: self.accessibilityID, label: self.accessibilityLabel, value: self.accessibilityValue)
        .accessibilityAddTraits(self.isSelected ? .isSelected : [])
    }
}

private struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.72 : 1)
            .animation(AppAnimation.quick, value: configuration.isPressed)
    }
}

private struct PlayerBarIconChrome: ViewModifier {
    let isSelected: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func body(content: Content) -> some View {
        let base: Color = self.colorScheme == .dark ? .white : .black
        let opacity = self.isHovering && self.isEnabled ? 0.08 : (self.isSelected ? 0.06 : 0)
        content
            .frame(width: 28, height: 28)
            .background(base.opacity(opacity), in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect(cornerRadius: 8, style: .continuous))
            .opacity(self.isEnabled ? 1 : 0.38)
            .onHover { hovering in
                withAnimation(AppAnimation.quick) {
                    self.isHovering = hovering
                }
            }
    }
}

extension View {
    func playerBarIconChrome(isSelected: Bool) -> some View {
        self.modifier(PlayerBarIconChrome(isSelected: isSelected))
    }

    @ViewBuilder
    func playerBarAccessibility(id: String?, label: String? = nil, value: String? = nil) -> some View {
        let identified = Group {
            if let id {
                self.accessibilityIdentifier(id)
            } else {
                self
            }
        }
        if let label {
            identified.accessibilityLabel(label).accessibilityValue(value ?? "")
        } else {
            identified
        }
    }
}
