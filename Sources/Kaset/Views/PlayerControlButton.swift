import SwiftUI

enum PlayerControlStyle {
    case bar
    case overlay
    case glass
    case flat
    case flatFilled
    case fullScreen
    case chrome

    var weight: Font.Weight {
        switch self {
        case .bar: .regular
        case .overlay, .glass: .bold
        case .fullScreen: .medium
        case .chrome, .flat, .flatFilled: .semibold
        }
    }

    func foreground(isActive: Bool, theme: DeepColorTheme?) -> Color {
        if let theme, self != .chrome || !isActive {
            return isActive ? theme.accent.color : theme.primary.color.opacity(self == .bar ? 0.85 : 0.94)
        }
        return switch (self, isActive) {
        case (.chrome, true): .black.opacity(0.85)
        case (_, true): PackageResourceLookup.brandAccent
        case (.bar, false): .primary
        case (.overlay, false): .white.opacity(0.90)
        case (.glass, false): .white.opacity(0.94)
        case (.fullScreen, false), (.chrome, false), (.flat, false), (.flatFilled, false): .white.opacity(0.92)
        }
    }
}

extension EnvironmentValues {
    @Entry var playerControlStyle: PlayerControlStyle = .bar
}

struct PlayerControlButton: View {
    let control: PlayerControl
    var size: CGFloat = 16

    @Environment(\.playerControlStyle) private var style

    var body: some View {
        Group {
            if self.style == .bar {
                PlayerBarIconButton(action: self.control.action, isSelected: self.control.isActive) {
                    self.label
                }
            } else {
                Button(action: self.control.action) {
                    self.label
                }
                .buttonStyle(.plain)
            }
        }
        .disabled(!self.control.isEnabled)
        .help(self.control.label)
        .accessibilityLabel(self.control.label)
        .accessibilityValue(self.control.value ?? "")
    }

    private var label: PlayerControlLabel {
        PlayerControlLabel(
            symbol: self.control.symbol,
            isActive: self.control.isActive,
            badge: self.control.badge,
            isDimmed: self.control.isDimmed,
            size: self.size
        )
    }
}

struct PlayerControlLabel: View {
    let symbol: String
    var isActive = false
    var badge: String?
    var isDimmed = false
    var size: CGFloat = 16

    @Environment(\.playerControlStyle) private var style
    @Environment(\.mainWindowScale) private var scale
    @Environment(\.deepColorTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        switch self.style {
        case .bar:
            self.glyph
        case .overlay:
            self.glyph
                .frame(width: max(21, self.size + 7), height: max(21, self.size + 7))
                .background(self.activeFill, in: .rect(cornerRadius: 8, style: .continuous))
                .shadow(color: .black.opacity(0.62), radius: 2, y: 1)
        case .fullScreen:
            self.glyph
                .frame(minWidth: 36, minHeight: 40)
                .background(self.activeFill, in: .rect(cornerRadius: 10, style: .continuous))
                .contentShape(.rect)
        case .glass:
            self.glassGlyph
        case .flat, .flatFilled:
            self.flatGlyph
        case .chrome:
            self.glyph
                .frame(width: 24, height: 24)
                .background(self.isActive ? .white.opacity(0.92) : .clear, in: .circle)
                .frame(width: 28, height: 28)
                .contentShape(.rect)
        }
    }

    private var activeFill: Color {
        guard let theme, self.isActive else { return .clear }
        return theme.accent.color.opacity(0.22)
    }

    private var glyph: some View {
        Image(systemName: self.symbol)
            .windowFont(size: self.size, weight: self.style.weight)
            .foregroundStyle(self.style.foreground(isActive: self.isActive, theme: self.theme))
            .overlay(alignment: .topTrailing) {
                if let badge = self.badge {
                    Image(systemName: badge)
                        .windowFont(size: 8, weight: .bold)
                        .foregroundStyle(.artworkAccent)
                        .offset(x: self.scale.scaled(5), y: -self.scale.scaled(5))
                }
            }
            .opacity(self.isDimmed ? 0.5 : 1)
            .contentTransition(.symbolEffect(.replace))
    }

    private var flatGlyph: some View {
        let restingFill = self.style == .flatFilled ? 0.10 : 0
        let hoverFill = self.isHovering && self.isEnabled ? 0.12 : 0
        return self.glyph
            .symbolRenderingMode(.monochrome)
            .frame(width: 26, height: 26)
            .background(.white.opacity(restingFill + hoverFill), in: .circle)
            .contentShape(.circle)
            .onHover { self.isHovering = $0 }
            .animation(AppAnimation.quick, value: self.isHovering)
    }

    private var glassGlyph: some View {
        let accent = self.theme?.accent.color ?? PackageResourceLookup.brandAccent
        let isActive = self.isActive
        return self.glyph
            .symbolRenderingMode(.hierarchical)
            .frame(width: 22, height: 22)
            .background(isActive ? accent.opacity(0.20) : .white.opacity(0.05), in: .circle)
            .overlay {
                Circle().stroke(isActive ? accent.opacity(0.90) : .white.opacity(0.26), lineWidth: isActive ? 1.2 : 1)
            }
            .contentShape(.circle)
            .compatGlass(interactive: true, in: .circle)
            .shadow(color: .black.opacity(0.46), radius: 7, y: 2)
    }
}
