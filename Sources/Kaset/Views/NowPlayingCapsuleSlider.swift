import SwiftUI

struct NowPlayingCapsuleSlider: View {
    @Binding var value: Double
    let accessibilityLabel: String
    var accessibilityValue: String?
    var onEditingChanged: ((Bool) -> Void)?

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.deepColorTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var isHovering = false
    @GestureState private var isDragging = false

    private static let keyboardStep = 0.05

    var body: some View {
        let isActive = self.isEnabled && (self.isHovering || self.isDragging)
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            ZStack(alignment: .leading) {
                Capsule().fill((self.theme?.accent.color ?? .white).opacity(0.2))
                Capsule()
                    .fill((self.theme?.accent.color ?? .white).opacity(isActive ? 0.95 : (self.theme == nil ? 0.7 : 0.85)))
                    .frame(width: max(proxy.size.width, 1) * min(max(self.value, 0), 1))
            }
            .frame(height: isActive ? 7 : 4)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating(self.$isDragging) { _, state, _ in state = true }
                    .onChanged { gesture in
                        let fromLeading = self.layoutDirection == .leftToRight ? gesture.location.x - frame.minX : frame.maxX - gesture.location.x
                        self.value = min(max(fromLeading / max(frame.width, 1), 0), 1)
                    }
            )
        }
        .frame(height: 16)
        .onHover { self.isHovering = $0 }
        .onChange(of: self.isDragging) { _, dragging in
            self.onEditingChanged?(dragging)
        }
        .animation(.easeOut(duration: 0.15), value: isActive)
        .focusable(interactions: .activate)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            let towardTrailing = (press.key == .rightArrow) == (self.layoutDirection == .leftToRight)
            self.adjust(by: towardTrailing ? Self.keyboardStep : -Self.keyboardStep)
            return .handled
        }
        .accessibilityElement()
        .accessibilityLabel(self.accessibilityLabel)
        .accessibilityValue(self.accessibilityValue ?? "\(Int((self.value * 100).rounded()))%")
        .accessibilityAdjustableAction { direction in
            self.adjust(by: direction == .increment ? Self.keyboardStep : -Self.keyboardStep)
        }
    }

    private func adjust(by delta: Double) {
        guard self.isEnabled, !self.isDragging else { return }
        let newValue = min(max(self.value + delta, 0), 1)
        guard newValue != self.value else { return }
        self.onEditingChanged?(true)
        self.value = newValue
        self.onEditingChanged?(false)
    }
}
