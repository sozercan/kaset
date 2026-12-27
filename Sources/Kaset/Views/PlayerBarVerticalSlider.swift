import SwiftUI

struct PlayerBarVerticalSlider: View {
    @Binding var value: Double

    var accent: Color?
    var accessibilityIdentifier: String?
    let accessibilityLabel: String
    var onEditingChanged: ((Bool) -> Void)?
    var onValueChanged: ((_ oldValue: Double, _ newValue: Double) -> Void)?

    @Environment(\.mainWindowScale) private var scale
    @Environment(\.colorScheme) private var colorScheme
    @State private var isDragging = false
    @State private var isHovering = false

    private var fill: AnyShapeStyle {
        self.accent.map(AnyShapeStyle.init) ?? AnyShapeStyle(.artworkAccent)
    }

    var body: some View {
        let thumb = self.scale.scaled(self.isDragging ? 14 : (self.isHovering ? 12 : 10))
        let thickness = self.scale.scaled(PlayerBarProgressLane.trackThickness)
        let hitOutset = self.scale.scaled(8)
        GeometryReader { proxy in
            let height = proxy.size.height
            let fillHeight = height * CGFloat(min(max(0, self.value), 1))

            ZStack(alignment: .bottom) {
                Capsule()
                    .fill((self.colorScheme == .dark ? Color.white : .black).opacity(self.isDragging || self.isHovering ? 0.28 : 0.18))
                    .frame(width: thickness)
                UnevenRoundedRectangle(bottomLeadingRadius: 999, bottomTrailingRadius: 999)
                    .fill(self.fill)
                    .frame(width: thickness, height: fillHeight)
                Circle()
                    .fill(self.fill)
                    .frame(width: thumb, height: thumb)
                    .offset(y: -min(max(0, fillHeight - thumb / 2), max(0, height - thumb)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: thumb)
            .padding(hitOutset)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        self.setEditing(true)
                        guard height > 0 else { return }
                        self.set(Double(1 - (drag.location.y - hitOutset) / height))
                    }
                    .onEnded { _ in self.setEditing(false) }
            )
            .padding(-hitOutset)
            .onHover { self.isHovering = $0 }
        }
        .frame(width: self.scale.scaled(28), height: self.scale.scaled(122))
        .accessibilityElement(children: .ignore)
        .playerBarAccessibility(id: self.accessibilityIdentifier, label: self.accessibilityLabel, value: "\(Int(min(max(0, self.value), 1) * 100))%")
        .accessibilityAdjustableAction { direction in
            self.setEditing(true)
            self.set(self.value + (direction == .increment ? 0.05 : -0.05))
            self.setEditing(false)
        }
    }

    private func setEditing(_ editing: Bool) {
        guard self.isDragging != editing else { return }
        self.isDragging = editing
        self.onEditingChanged?(editing)
    }

    private func set(_ newValue: Double) {
        let oldValue = self.value
        let clamped = min(max(0, newValue), 1)
        guard oldValue != clamped else { return }
        self.value = clamped
        self.onValueChanged?(oldValue, clamped)
    }
}
