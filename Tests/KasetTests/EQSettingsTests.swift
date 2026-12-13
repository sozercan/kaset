import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct EQSettingsTests {
    @Test("Every preset fits the band layout and the legal gain range, with distinct names")
    func presetTables() {
        for preset in EQPreset.allCases {
            #expect(preset.bandGainsDB.count == EQBand.defaultBands.count)
            #expect(preset.bandGainsDB.allSatisfy { (EQSettings.minGainDB ... EQSettings.maxGainDB).contains($0) })
        }
        #expect(EQPreset.flat.bandGainsDB.allSatisfy { $0 == 0 } && EQPreset.custom.bandGainsDB.allSatisfy { $0 == 0 })
        #expect(EQPreset.bassBooster.bandGainsDB[0] > 0 && EQPreset.bassReducer.bandGainsDB[0] < 0)
        #expect(EQPreset.trebleBooster.bandGainsDB[5] > 0 && EQPreset.trebleReducer.bandGainsDB[5] < 0)
        #expect(Set(EQPreset.allCases.map(\.displayName)).count == EQPreset.allCases.count)
    }

    static func settings(_ preamp: Float, _ gains: [Float]) -> EQSettings {
        EQSettings(isEnabled: true, preampDB: preamp, bandGainsDB: gains, preset: .custom)
    }

    @Test("Clamping caps and floors gains, keeps in-range values, and normalizes the band count", arguments: zip([
        Self.settings(99, [99, 99, 99, 99, 99, 99]), Self.settings(-99, [-99, -99, -99, -99, -99, -99]),
        Self.settings(-2, [-3, 0, 5.5, 7, -7.5, 11]), Self.settings(0, [1, 2, 3]), Self.settings(0, [1, 2, 3, 4, 5, 6, 7]),
    ], [
        Self.settings(12, [12, 12, 12, 12, 12, 12]), Self.settings(-12, [-12, -12, -12, -12, -12, -12]),
        Self.settings(-2, [-3, 0, 5.5, 7, -7.5, 11]), Self.settings(0, [1, 2, 3, 0, 0, 0]), Self.settings(0, [1, 2, 3, 4, 5, 6]),
    ]))
    func clamping(settings: EQSettings, expected: EQSettings) {
        var settings = settings
        settings.clampGains()
        #expect(settings == expected)
    }

    @Test("Auto trim removes 20% of the positive combined preamp and peak band gain", arguments: zip([
        Self.settings(0, [0, 0, 0, 0, 0, 0]), Self.settings(0, [-3, -6, -1, 0, -2, -4]), Self.settings(-6, [4, 0, 0, 0, 0, 0]),
        Self.settings(0, [3, 0, 0, 0, 0, 0]), Self.settings(0, [0, 0, 0, 12, 0, 0]), Self.settings(0, [3, 7, 1, -2, 5, 4]),
        Self.settings(6, [0, 0, 0, 0, 0, 0]), Self.settings(6, [0, 0, 0, 6, 0, 0]), Self.settings(-6, [0, 0, 0, 12, 0, 0]),
    ], [0, 0, 0, -0.6, -2.4, -1.4, -1.2, -2.4, -1.2] as [Float]))
    func autoTrim(settings: EQSettings, expected: Float) {
        #expect(abs(settings.autoTrimDB - expected) < 0.001)
    }

    @Test("Settings round-trip through JSON and flat starts disabled and neutral")
    func codableAndFlat() throws {
        let settings = EQSettings(isEnabled: true, preampDB: -1.5, bandGainsDB: [3, -2, 4.5, 0, 6, -1], preset: .rock)
        #expect(try JSONDecoder().decode(EQSettings.self, from: JSONEncoder().encode(settings)) == settings)
        #expect(EQSettings.flat == EQSettings(isEnabled: false, preampDB: 0, bandGainsDB: [0, 0, 0, 0, 0, 0], preset: .flat))
    }
}
