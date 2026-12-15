import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.viewModel))
struct ArtistDetailTests {
    @Test("ArtistDetail exposes its artist's identity, name, and profile kind with header text intact")
    func artistDetailIdentity() {
        let artist = Artist(id: "UC123", name: "Test Artist", profileKind: .profile)
        let detail = ArtistDetail(
            artist: artist,
            description: nil,
            songs: [],
            thumbnailURL: nil,
            subscriberCount: "1.2M",
            subscribedButtonText: "Subscribed",
            monthlyAudience: "3M monthly audience"
        )
        #expect(detail.id == "UC123")
        #expect(detail.name == "Test Artist")
        #expect(detail.profileKind == .profile)
        #expect(detail.subscriberCount == "1.2M")
        #expect(detail.subscribedButtonText == "Subscribed")
        #expect(detail.monthlyAudience == "3M monthly audience")
    }
}
