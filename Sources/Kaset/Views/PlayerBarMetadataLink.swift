import SwiftUI

struct PlayerBarMetadataButton: View {
    let text: String
    let isEnabled: Bool
    var isLoading = false
    var accessibilityIdentifier: String?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 4) {
                Text(self.text)
                    .font(.system(size: 12))
                    .lineLimit(1)
                if self.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.42)
                        .frame(width: 8, height: 8)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 12, maxHeight: 12, alignment: .leading)
            .foregroundStyle(self.isHovering && self.isEnabled ? .artworkPrimary : .artworkSecondary)
            .padding(.vertical, 6)
            .contentShape(.rect)
            .padding(.vertical, -6)
        }
        .buttonStyle(.plain)
        .disabled(!self.isEnabled)
        .animation(.easeInOut(duration: 0.15), value: self.isHovering)
        .animation(.easeInOut(duration: 0.12), value: self.isLoading)
        .onHover { self.isHovering = $0 }
        .playerBarAccessibility(id: self.accessibilityIdentifier)
    }
}
