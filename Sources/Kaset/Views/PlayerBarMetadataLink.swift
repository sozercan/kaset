import SwiftUI

struct PlayerBarMetadataButton: View {
    let text: String
    let isEnabled: Bool
    var isLoading = false
    var accessibilityIdentifier: String?
    let action: () -> Void

    @Environment(\.mainWindowScale) private var scale
    @State private var isHovering = false

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: self.scale.scaled(4)) {
                Text(self.text)
                    .windowFont(size: 12)
                    .lineLimit(1)
                if self.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.42)
                        .frame(width: self.scale.scaled(8), height: self.scale.scaled(8))
                }
            }
            .frame(maxWidth: .infinity, minHeight: self.scale.scaled(12), maxHeight: self.scale.scaled(12), alignment: .leading)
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
