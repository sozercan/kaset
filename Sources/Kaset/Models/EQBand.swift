import Foundation

struct EQBand: Identifiable, Hashable {
    enum FilterType: Hashable {
        case peaking
        case lowShelf
        case highShelf
    }

    let frequencyHz: Float
    let q: Float
    let type: FilterType

    var id: Float {
        self.frequencyHz
    }

    var displayLabel: String {
        guard self.frequencyHz >= 1000 else { return "\(Int(self.frequencyHz))" }
        let kilo = self.frequencyHz / 1000
        return kilo.rounded() == kilo ? "\(Int(kilo))K" : String(format: "%.1fK", kilo)
    }

    static let defaultBands = [
        EQBand(frequencyHz: 60, q: 0.71, type: .lowShelf),
        EQBand(frequencyHz: 150, q: 0.55, type: .peaking),
        EQBand(frequencyHz: 400, q: 0.5, type: .peaking),
        EQBand(frequencyHz: 1000, q: 0.5, type: .peaking),
        EQBand(frequencyHz: 2400, q: 0.55, type: .peaking),
        EQBand(frequencyHz: 15000, q: 0.71, type: .highShelf),
    ]
}
