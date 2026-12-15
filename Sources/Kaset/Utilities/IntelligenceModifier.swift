import SwiftUI

@available(macOS 26.0, *)
extension View {
    @ViewBuilder
    func requiresIntelligence() -> some View {
        if FoundationModelsService.shared.isAvailable {
            self
        }
    }
}
