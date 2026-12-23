import Foundation

enum ColorMatchStyle: String, CaseIterable, Identifiable {
    case still = "static"
    case animated
    case live

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .still: String(localized: "Static")
        case .animated: String(localized: "Animated")
        case .live: String(localized: "Live")
        }
    }

    func effective(reduceMotion: Bool, lowPower: Bool, reduceTransparency: Bool) -> Self {
        reduceMotion || lowPower || reduceTransparency ? .still : self
    }
}
