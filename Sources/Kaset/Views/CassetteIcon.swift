import SwiftUI

struct CassetteIcon: View {
    let size: CGFloat

    var body: some View {
        let reelY = -self.size * 0.05
        ZStack {
            RoundedRectangle(cornerRadius: self.size * 0.12)
                .frame(width: self.size, height: self.size * 0.65)
            RoundedRectangle(cornerRadius: self.size * 0.06)
                .fill(.background.opacity(0.3))
                .frame(width: self.size * 0.85, height: self.size * 0.35)
                .offset(y: reelY)
            ForEach([-0.22, 0.22], id: \.self) { x in
                Circle().fill(.background.opacity(0.5)).frame(width: self.size * 0.22, height: self.size * 0.22).offset(x: self.size * x, y: reelY)
                Circle().frame(width: self.size * 0.1, height: self.size * 0.1).offset(x: self.size * x, y: reelY)
            }
            RoundedRectangle(cornerRadius: self.size * 0.03)
                .fill(.background.opacity(0.2))
                .frame(width: self.size * 0.5, height: self.size * 0.1)
                .offset(y: self.size * 0.2)
        }
    }
}
