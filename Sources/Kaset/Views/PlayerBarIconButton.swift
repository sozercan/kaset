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

    @Environment(\.mainWindowScale) private var scale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.deepColorTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func body(content: Content) -> some View {
        let size = self.scale.scaled(PlayerBarLayout.iconButtonSize)
        let base = self.theme?.accent.color ?? (self.colorScheme == .dark ? .white : .black)
        let selected = self.theme == nil ? 0.06 : 0.18
        let hovered = self.theme != nil && self.isSelected ? 0.26 : 0.08
        let opacity = self.isHovering && self.isEnabled ? hovered : (self.isSelected ? selected : 0)
        content
            .frame(width: size, height: size)
            .background(base.opacity(opacity), in: .rect(cornerRadius: self.scale.scaled(8), style: .continuous))
            .contentShape(.rect(cornerRadius: self.scale.scaled(8), style: .continuous))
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
