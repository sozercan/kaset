import SwiftUI

typealias ContextMenuNavigate = (MusicDestination) -> Void

struct ContextMenuNavigationButton: View {
    let value: MusicDestination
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
