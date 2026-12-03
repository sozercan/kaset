import SwiftUI

struct MiniPlayerGlassIconLabel: View {
    let systemName: String
    let isActive: Bool
    let size: CGFloat
    var fontSize: CGFloat = 13
    var restingFillOpacity: Double = 0

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        Image(systemName: self.systemName)
            .font(.system(size: self.fontSize, weight: .semibold))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(self.iconStyle)
            .frame(width: self.size, height: self.size)
            .background(self.fillStyle, in: .circle)
            .contentShape(.circle)
            .onHover { hovering in
                self.isHovering = hovering
            }
            .animation(AppAnimation.quick, value: self.isHovering)
    }

    private var iconStyle: Color {
        if self.isActive {
            return PackageResourceLookup.brandAccent
        }
        return .white.opacity(0.92)
    }

    private var fillStyle: Color {
        let hoverBoost = self.isHovering && self.isEnabled ? 0.12 : 0
        return .white.opacity(self.restingFillOpacity + hoverBoost)
    }
}
