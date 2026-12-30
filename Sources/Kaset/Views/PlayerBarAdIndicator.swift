import SwiftUI

struct PlayerBarAdIndicator: View {
    @Environment(\.mainWindowScale) private var scale

    var body: some View {
        HStack(spacing: self.scale.scaled(8)) {
            Text("Ad", comment: "Compact badge shown during an advertisement")
                .windowFont(size: 10, weight: .semibold)
                .foregroundStyle(.black)
                .padding(.horizontal, self.scale.scaled(6))
                .padding(.vertical, self.scale.scaled(1))
                .background(.yellow, in: .capsule)
                .fixedSize()

            Capsule()
                .fill(.yellow)
                .frame(height: self.scale.scaled(PlayerBarProgressLane.trackThickness))
        }
        .frame(height: self.scale.scaled(30), alignment: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Advertisement"))
        .accessibilityIdentifier(AccessibilityID.PlayerBar.adIndicator)
    }
}
