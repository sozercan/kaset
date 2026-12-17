import SwiftUI

struct ArtworkStyle: ShapeStyle {
    enum Role {
        case primary
        case secondary
        case accent
        case onAccent
        case base
        case surface
        case onArtwork
        case onArtworkSecondary
    }

    let role: Role
    let fallback: Color

    func resolve(in environment: EnvironmentValues) -> Color {
        guard let theme = environment.deepColorTheme else { return self.fallback }
        return switch self.role {
        case .primary: theme.primary.color
        case .secondary: theme.secondary.color
        case .accent: theme.accent.color
        case .onAccent: theme.onAccent.color
        case .base: theme.base.color
        case .surface: theme.surface.color.opacity(DeepColorTheme.surfaceOpacity)
        case .onArtwork: .white
        case .onArtworkSecondary: .white.opacity(0.86)
        }
    }
}

struct ArtworkTextStyle: ShapeStyle {
    enum Level {
        case primary
        case secondary
        case tertiary
    }

    let level: Level

    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        let theme = environment.deepColorTheme
        return switch self.level {
        case .primary: theme.map { AnyShapeStyle($0.primary.color) } ?? AnyShapeStyle(.primary)
        case .secondary: theme.map { AnyShapeStyle($0.secondary.color) } ?? AnyShapeStyle(.secondary)
        case .tertiary: theme.map { AnyShapeStyle($0.tertiary.color) } ?? AnyShapeStyle(.tertiary)
        }
    }
}

extension ShapeStyle where Self == ArtworkTextStyle {
    static var artworkPrimary: ArtworkTextStyle {
        ArtworkTextStyle(level: .primary)
    }

    static var artworkSecondary: ArtworkTextStyle {
        ArtworkTextStyle(level: .secondary)
    }

    static var artworkTertiary: ArtworkTextStyle {
        ArtworkTextStyle(level: .tertiary)
    }
}

struct ArtworkDivider: View {
    @Environment(\.deepColorTheme) private var theme

    var body: some View {
        if let theme {
            Rectangle()
                .fill(theme.accent.color.opacity(0.14))
                .frame(height: 1)
        } else {
            Divider()
        }
    }
}

extension ShapeStyle where Self == ArtworkStyle {
    static var artworkAccent: ArtworkStyle {
        .artwork(.accent, else: PackageResourceLookup.brandAccent)
    }

    static var artworkSystemAccent: ArtworkStyle {
        .artwork(.accent, else: .accentColor)
    }

    static var artworkOnAccent: ArtworkStyle {
        .artwork(.onAccent, else: .white)
    }

    static func artwork(_ role: ArtworkStyle.Role, else fallback: Color) -> ArtworkStyle {
        ArtworkStyle(role: role, fallback: fallback)
    }
}

struct DeepColorButtonStyle: ButtonStyle {
    let theme: DeepColorTheme
    var isProminent = false

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(self.isProminent ? self.theme.onAccent.color : self.theme.accent.color)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background { self.surface }
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(self.isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .animation(AppAnimation.quick, value: configuration.isPressed)
            .animation(AppAnimation.quick, value: self.isHovering)
            .onHover { self.isHovering = $0 }
    }

    @ViewBuilder
    private var surface: some View {
        if self.isProminent {
            Capsule()
                .fill(.tint)
                .brightness(self.isHovering && self.isEnabled ? 0.05 : 0)
        } else {
            Capsule()
                .fill(self.theme.surface.color.opacity(DeepColorTheme.surfaceOpacity))
                .strokeBorder(self.theme.accent.color.opacity(self.isHovering && self.isEnabled ? 0.65 : 0.28), lineWidth: 0.75)
        }
    }
}

extension View {
    func artworkButton(isProminent: Bool = false) -> some View {
        self.modifier(ArtworkButtonModifier(isProminent: isProminent))
    }
}

private struct ArtworkButtonModifier: ViewModifier {
    let isProminent: Bool

    @Environment(\.deepColorTheme) private var theme

    func body(content: Content) -> some View {
        if let theme {
            content.buttonStyle(DeepColorButtonStyle(theme: theme, isProminent: self.isProminent))
        } else {
            content.buttonStyle(.bordered)
        }
    }
}
