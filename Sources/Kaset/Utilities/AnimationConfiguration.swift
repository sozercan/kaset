import SwiftUI

enum AppAnimation {
    static let quick = Animation.easeOut(duration: 0.15)
    static let standard = Animation.easeInOut(duration: 0.25)
    static let smooth = Animation.easeInOut(duration: 0.35)
    static let spring = Animation.spring(response: 0.35, dampingFraction: 0.7)
    static let snappy = Animation.spring(response: 0.25, dampingFraction: 0.8)

    static func stagger(for index: Int) -> Double {
        min(Double(index) * 0.05, 0.5)
    }
}
