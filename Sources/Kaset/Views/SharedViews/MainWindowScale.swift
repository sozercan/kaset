import SwiftUI

enum MainWindowScale: Int, CaseIterable, Identifiable {
    case smallest = 80
    case small = 90
    case standard = 100
    case large = 110
    case larger = 120
    case largest = 130

    var id: Self { self }
    var factor: CGFloat { self.scaled(1) }
    var displayName: String { Double(self.factor).formatted(.percent) }
    var smaller: Self? { Self(rawValue: self.rawValue - 10) }
    var bigger: Self? { Self(rawValue: self.rawValue + 10) }

    func scaled(_ value: CGFloat) -> CGFloat {
        value * CGFloat(self.rawValue) / 100
    }

    func scaled(_ size: CGSize) -> CGSize {
        CGSize(width: self.scaled(size.width), height: self.scaled(size.height))
    }
}

extension EnvironmentValues {
    @Entry var mainWindowScale: MainWindowScale = .standard
}

@MainActor
extension MainWindowScale {
    func font(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> Font {
        let font = Font.system(style, weight: weight)
        guard self != .standard else { return font }
        if #available(macOS 26.0, *) {
            return font.scaled(by: self.factor)
        }
        let preferred = NSFont.preferredFont(forTextStyle: style.appKitStyle)
        let resized = Font(NSFontManager.shared.convert(preferred, toSize: self.scaled(preferred.pointSize)))
        return weight.map { resized.weight($0) } ?? resized
    }
}

private extension Font.TextStyle {
    var appKitStyle: NSFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

private struct MainWindowFont: ViewModifier {
    @Environment(\.mainWindowScale) private var scale

    let style: Font.TextStyle
    let weight: Font.Weight?

    func body(content: Content) -> some View {
        content.font(self.scale.font(self.style, weight: self.weight))
    }
}

private struct MainWindowSystemFont: ViewModifier {
    @Environment(\.mainWindowScale) private var scale

    let size: CGFloat
    let weight: Font.Weight

    func body(content: Content) -> some View {
        content.font(.system(size: self.scale.scaled(self.size), weight: self.weight))
    }
}

extension View {
    func windowFont(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> some View {
        self.modifier(MainWindowFont(style: style, weight: weight))
    }

    func windowFont(size: CGFloat, weight: Font.Weight = .regular) -> some View {
        self.modifier(MainWindowSystemFont(size: size, weight: weight))
    }
}
