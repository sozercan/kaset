import Foundation

struct ArtistHeader {
    let artist: Artist
    let description: String?
    let channelId: ChannelID?
    let isSubscribed: Bool
    let subscriberCount: String?
    let subscribedButtonText: String?
    let unsubscribedButtonText: String?
    let monthlyAudience: String?
    let mixPlaylistId: PlaylistID?
    let mixVideoId: String?

    init(renderers: [JSON], json: JSON, artist known: Artist) {
        func first<T>(_ transform: (JSON) -> T?) -> T? {
            renderers.lazy.compactMap(transform).first
        }
        let subscribe: (JSON) -> JSON = { $0["subscriptionButton", "subscribeButtonRenderer"] }
        let radio: (JSON) -> JSON = { $0["startRadioButton", "buttonRenderer", "navigationEndpoint"] }
        let trimmed: (String?) -> String? = { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        let pageType = json["pageType"].string ?? json.pageType
            ?? json["header", "musicImmersiveHeaderRenderer", "pageType"].string
            ?? json["header", "musicVisualHeaderRenderer", "pageType"].string
        let profileKind = Artist.profileKind(forPageType: pageType)
        self.artist = Artist(
            id: known.id,
            name: first { $0["title"].firstRunText } ?? known.name,
            thumbnailURL: first(\.thumbnailURL) ?? known.thumbnailURL,
            subtitle: known.subtitle,
            profileKind: profileKind == .unknown ? known.profileKind : profileKind
        )
        self.description = first { $0["description"].text }
        self.channelId = first { subscribe($0)["channelId"].string.map(ChannelID.init) } ?? (known.id.isChannel ? known.id : nil)
        self.isSubscribed = first(Self.subscribedState)?.bool ?? false
        self.subscriberCount = first { subscribe($0)["shortSubscriberCountText"].text ?? subscribe($0)["subscriberCountText"].text }
        self.subscribedButtonText = first { trimmed(subscribe($0)["subscribedButtonText"].text) }
        self.unsubscribedButtonText = first { trimmed(subscribe($0)["unsubscribedButtonText"].text) }
        self.monthlyAudience = first { trimmed($0["monthlyListenerCount"].text).flatMap { $0.isEmpty ? nil : $0 } }
        self.mixPlaylistId = first { radio($0)["watchPlaylistEndpoint", "playlistId"].string ?? radio($0)["watchEndpoint", "playlistId"].string }.map(PlaylistID.init)
        self.mixVideoId = first { radio($0)["watchPlaylistEndpoint"].exists ? nil : radio($0)["watchEndpoint", "videoId"].string }
    }

    private static func subscribedState(_ header: JSON) -> JSON? {
        let menuStates = header["menu", "menuRenderer", "items"].array.map { item -> JSON in
            switch item["toggleMenuServiceItemRenderer", "defaultIcon", "iconType"].string {
            case "SUBSCRIBE", "NOTIFICATION_OFF": false
            case "SUBSCRIBED", "NOTIFICATION_ON": true
            default: .null
            }
        }
        return ([header["subscriptionButton", "subscribeButtonRenderer", "subscribed"]] + menuStates).last { $0.bool != nil }
    }
}
