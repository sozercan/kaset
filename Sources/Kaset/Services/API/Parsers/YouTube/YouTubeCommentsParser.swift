import Foundation

enum YouTubeCommentsParser {
    static func parse(_ json: JSON) -> YouTubeCommentsPage {
        let entityComments = self.entityComments(json)
        let endpoints = json["onResponseReceivedEndpoints"].exists ? json["onResponseReceivedEndpoints"] : json["onResponseReceivedActions"]
        let items = endpoints.array.flatMap { endpoint in
            let append = endpoint["appendContinuationItemsAction"]["continuationItems"]
            return (append.exists ? append : endpoint["reloadContinuationItemsCommand"]["continuationItems"]).array
        }
        return YouTubeCommentsPage(
            comments: entityComments.isEmpty ? json.all("commentRenderer").compactMap(self.legacyComment) : entityComments,
            next: items.compactMap { YouTubeFeedParser.token($0["continuationItemRenderer"]) }.last,
            createCommentParams: self.firstString("createCommentParams", in: json)
        )
    }

    private static func entityComments(_ json: JSON) -> [YouTubeComment] {
        var payloads: [String: JSON] = [:]
        var ordered: [JSON] = []
        var surfaces: [String: YouTubeComment.Actions] = [:]
        for mutation in json["frameworkUpdates"]["entityBatchUpdate"]["mutations"].array {
            let payload = mutation["payload"]
            let key = mutation["entityKey"].string
            if payload["commentEntityPayload"].exists {
                ordered.append(payload["commentEntityPayload"])
                key.map { payloads[$0] = payload["commentEntityPayload"] }
            }
            let surface = payload["engagementToolbarSurfaceEntityPayload"].exists
                ? payload["engagementToolbarSurfaceEntityPayload"] : payload["commentSurfaceEntityPayload"]
            if let key, surface.exists {
                surfaces[key] = self.actions(surface)
            }
        }
        let viewModels = self.viewModels(json)
        guard !viewModels.isEmpty else { return ordered.compactMap(self.entityComment) }
        return viewModels.compactMap { viewModel, replies in
            guard let key = viewModel["commentKey"].string, var comment = payloads[key].flatMap(self.entityComment) else { return nil }
            if let surface = viewModel["toolbarSurfaceKey"].string.flatMap({ surfaces[$0] }) {
                comment.actions = surface
            }
            comment.repliesContinuation = replies
            return comment
        }
    }

    private static func actions(_ surface: JSON) -> YouTubeComment.Actions {
        let mention = surface["replyCommand"].first("editableText").flatMap(YouTubeItemParser.text)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return YouTubeComment.Actions(
            like: self.firstString("action", in: surface["likeCommand"]),
            unlike: self.firstString("action", in: surface["unlikeCommand"]),
            dislike: self.firstString("action", in: surface["dislikeCommand"]),
            undislike: self.firstString("action", in: surface["undislikeCommand"]),
            replyParams: self.firstString("createReplyParams", in: surface["replyCommand"]),
            replyMention: mention?.isEmpty == false ? mention : nil
        )
    }

    private static func viewModels(_ json: JSON) -> [(JSON, String?)] {
        if json["commentThreadRenderer"].exists {
            let thread = json["commentThreadRenderer"]
            return self.innerViewModel(thread["commentViewModel"]).map { [($0, self.firstString("token", in: thread["replies"]))] } ?? []
        }
        if let viewModel = self.innerViewModel(json["commentViewModel"]) {
            return [(viewModel, nil)]
        }
        let children = json.object.isEmpty ? json.array : Array(json.object.values)
        return children.flatMap(self.viewModels)
    }

    private static func innerViewModel(_ json: JSON) -> JSON? {
        let inner = json["commentViewModel"].exists ? json["commentViewModel"] : json
        return inner["commentKey"].exists ? inner : nil
    }

    private static func entityComment(_ payload: JSON) -> YouTubeComment? {
        let properties = payload["properties"]
        let author = payload["author"]
        guard let id = properties["commentId"].string,
              let text = properties["content"]["content"].string,
              let name = author["displayName"].string
        else { return nil }
        return YouTubeComment(
            id: id,
            author: name,
            authorAvatarURL: author["avatarThumbnailUrl"].string.flatMap(URL.init(string:)),
            text: text,
            publishedText: properties["publishedTime"].string,
            likeCountText: payload["toolbar"]["likeCountNotliked"].string,
            authorChannelId: author["channelId"].string,
            isMine: author["isCurrentUser"].bool == true
        )
    }

    private static func legacyComment(_ renderer: JSON) -> YouTubeComment? {
        guard let id = renderer["commentId"].string,
              let text = YouTubeItemParser.text(renderer["contentText"]),
              let author = YouTubeItemParser.text(renderer["authorText"])
        else { return nil }
        return YouTubeComment(
            id: id,
            author: author,
            authorAvatarURL: YouTubeItemParser.thumbnail(renderer["authorThumbnail"]),
            text: text,
            publishedText: YouTubeItemParser.text(renderer["publishedTimeText"]),
            likeCountText: YouTubeItemParser.text(renderer["voteCount"])
        )
    }

    private static func firstString(_ key: String, in json: JSON) -> String? {
        json.all(key).lazy.compactMap(\.string).first
    }
}
