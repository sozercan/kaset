import SwiftUI

struct ArtistShelfHeader: View {
    let title: String
    let more: MusicDestination?

    var body: some View {
        HStack {
            Text(LocalizedStringKey(self.title))
                .font(.title2)
                .fontWeight(.bold)
            Spacer()
            if let more {
                NavigationLink(value: more) {
                    Text(String(localized: "See all")).font(.subheadline)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.artworkSystemAccent)
            }
        }
    }
}
