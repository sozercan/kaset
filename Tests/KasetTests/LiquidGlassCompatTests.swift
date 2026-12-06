import Foundation
import SwiftUI
import Testing
@testable import Kaset

@MainActor
@Suite(.tags(.model))
struct LiquidGlassCompatTests {
    @Test("CompatGlassContainer with default spacing matches explicit zero")
    func compatGlassContainerDefaultSpacing() {
        let defaultContainer = CompatGlassContainer { Text("a") }
        let explicit = CompatGlassContainer(spacing: 0) { Text("a") }
        #expect(defaultContainer.spacing == explicit.spacing)
    }

    @Test("legacy macOS 15 UI override disables macOS 26-only UI capabilities")
    func legacyUIOverrideDisablesModernUICapabilities() {
        #expect(PlatformCapabilities.supportsCommandBar(usesLegacyMacOS15UI: true) == false)
        #expect(PlatformCapabilities.supportsFoundationModels(usesLegacyMacOS15UI: true) == false)
    }

    #if DEBUG
        @Test("debug legacy macOS 15 UI setting persists")
        func debugLegacyUISettingPersists() {
            let settings = SettingsManager.shared
            let key = SettingsManager.Keys.useLegacyMacOS15UI
            let originalSetting = settings.useLegacyMacOS15UI
            let originalDefaultsValue = UserDefaults.standard.object(forKey: key)

            defer {
                settings.useLegacyMacOS15UI = originalSetting
                if let originalDefaultsValue {
                    UserDefaults.standard.set(originalDefaultsValue, forKey: key)
                } else {
                    UserDefaults.standard.removeObject(forKey: key)
                }
            }

            settings.useLegacyMacOS15UI = true
            #expect(UserDefaults.standard.bool(forKey: key))

            settings.useLegacyMacOS15UI = false
            #expect(UserDefaults.standard.bool(forKey: key) == false)
        }
    #endif
}
