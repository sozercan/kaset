import Foundation

struct EQSettings: Codable, Equatable {
    static let minGainDB: Float = -12
    static let maxGainDB: Float = 12
    static let flat = EQSettings(isEnabled: false, preampDB: 0, bandGainsDB: EQPreset.flat.bandGainsDB, preset: .flat)

    var isEnabled: Bool
    var preampDB: Float
    var bandGainsDB: [Float]
    var preset: EQPreset

    var autoTrimDB: Float {
        -max(0, self.preampDB + (self.bandGainsDB.max() ?? 0)) * 0.2
    }

    mutating func clampGains() {
        let count = EQBand.defaultBands.count
        self.preampDB = Self.clamp(self.preampDB)
        self.bandGainsDB = (self.bandGainsDB.prefix(count) + Array(repeating: 0, count: max(0, count - self.bandGainsDB.count))).map(Self.clamp)
    }

    private static func clamp(_ value: Float) -> Float {
        min(max(value, self.minGainDB), self.maxGainDB)
    }
}
