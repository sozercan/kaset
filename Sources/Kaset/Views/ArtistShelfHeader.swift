import SwiftUI

struct ArtistShelfHeader: View {
    let title: String
    let artistName: String
    let more: ShelfMoreEndpoint?

    var body: some View {
        HStack {
            Text(LocalizedStringKey(self.title))
                .windowFont(.title2)
                .fontWeight(.bold)
            Spacer()
            if let more {
                self.seeAll(more)
                    .buttonStyle(.plain)
                    .foregroundStyle(.artworkSystemAccent)
            }
        }
    }

    @ViewBuilder
    private func seeAll(_ more: ShelfMoreEndpoint) -> some View {
        let label = Text(String(localized: "See all")).windowFont(.subheadline)
        switch more.pageType {
        case .playlist:
            NavigationLink(value: Playlist(
                id: more.browseId,
                title: self.title,
                description: nil,
                thumbnailURL: nil,
                trackCount: nil,
                author: Artist.inline(name: self.artistName, namespace: "playlist-author")
            )) { label }
        case .artist, .discography:
            NavigationLink(value: ArtistSeeAllDestination(artistName: self.artistName, sectionTitle: self.title, endpoint: more)) { label }
        }
    }
}
