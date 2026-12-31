import Foundation
import SwiftUI
import Testing
@testable import Kaset

@MainActor
@Suite(.serialized, .tags(.model))
struct LiquidGlassCompatTests {
    @Test("CompatGlassContainer with default spacing matches explicit zero")
    func compatGlassContainerDefaultSpacing() {
        #expect(CompatGlassContainer { Text("a") }.spacing == CompatGlassContainer(spacing: 0) { Text("a") }.spacing)
    }

    #if DEBUG
        @Test("Debug legacy macOS 15 UI setting persists and disables the command bar")
        func legacyUIOverride() throws {
            let isolated = try IsolatedSettings()
            defer { isolated.tearDown() }
            let manager = isolated.make()
            manager.useLegacyMacOS15UI = true
            #expect(isolated.defaults.bool(forKey: "settings.debug.useLegacyMacOS15UI"))
            #expect(isolated.make().useLegacyMacOS15UI)

            let shared = SettingsManager.shared
            let original = shared.useLegacyMacOS15UI
            defer { shared.useLegacyMacOS15UI = original }
            shared.useLegacyMacOS15UI = true
            #expect(!MainWindowModel.platformSupportsCommandBar)
        }
    #endif
}
