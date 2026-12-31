import SwiftUI

struct InteractiveCardStyle: ButtonStyle {
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(self.reduceMotion ? 1 : (configuration.isPressed ? 0.98 : (self.isHovering ? 1.02 : 1)))
            .shadow(
                color: self.isHovering ? .black.opacity(0.15) : .clear,
                radius: self.isHovering ? 12 : 0,
                x: 0,
                y: self.isHovering ? 4 : 0
            )
            .animation(AppAnimation.spring, value: configuration.isPressed)
            .animation(AppAnimation.spring, value: self.isHovering)
            .onHover { self.isHovering = $0 }
    }
}

struct InteractiveRowStyle: ButtonStyle {
    enum Hover {
        case tracked
        case external(Bool)
    }

    let cornerRadius: CGFloat
    let hover: Hover
    @State private var isHovering = false

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        switch self.hover {
        case .tracked:
            self.label(configuration, isHovered: self.isHovering)
                .onHover { self.isHovering = $0 }
        case let .external(isHovered):
            self.label(configuration, isHovered: isHovered)
        }
    }

    private func label(_ configuration: Configuration, isHovered: Bool) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: self.cornerRadius)
                    .fill(.artwork(.surface, else: .primary.opacity(0.06)))
                    .opacity(isHovered || configuration.isPressed ? 1 : 0)
            )
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(AppAnimation.quick, value: configuration.isPressed)
            .animation(AppAnimation.quick, value: isHovered)
    }
}

struct ChipButtonStyle: ButtonStyle {
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(self.reduceMotion ? 1 : (configuration.isPressed ? 0.95 : (self.isHovering ? 1.03 : 1)))
            .animation(AppAnimation.spring, value: configuration.isPressed)
            .animation(AppAnimation.spring, value: self.isHovering)
            .onHover { self.isHovering = $0 }
    }
}

extension ButtonStyle where Self == InteractiveCardStyle {
    static var interactiveCard: InteractiveCardStyle {
        InteractiveCardStyle()
    }
}

extension ButtonStyle where Self == InteractiveRowStyle {
    static var interactiveRow: InteractiveRowStyle {
        InteractiveRowStyle(cornerRadius: 8, hover: .tracked)
    }

    static func interactiveRow(cornerRadius: CGFloat) -> InteractiveRowStyle {
        InteractiveRowStyle(cornerRadius: cornerRadius, hover: .tracked)
    }

    static func interactiveRow(cornerRadius: CGFloat, isHovered: Bool) -> InteractiveRowStyle {
        InteractiveRowStyle(cornerRadius: cornerRadius, hover: .external(isHovered))
    }
}

extension ButtonStyle where Self == ChipButtonStyle {
    static var chip: ChipButtonStyle {
        ChipButtonStyle()
    }
}
