import SwiftUI

typealias ContextMenuNavigate = (any Hashable) -> Void

struct ContextMenuNavigationButton<Value: Hashable>: View {
    let value: Value
    let title: String
    let systemImage: String
    let navigate: ContextMenuNavigate?

    var body: some View {
        if let navigate {
            Button {
                navigate(self.value)
            } label: {
                Label(self.title, systemImage: self.systemImage)
            }
        } else {
            NavigationLink(value: self.value) {
                Label(self.title, systemImage: self.systemImage)
            }
        }
    }
}
