import Foundation

struct YouTubeComment: Identifiable, Hashable {
    struct Actions: Hashable {
        var like: String?
        var unlike: String?
        var dislike: String?
        var undislike: String?
        var replyParams: String?
        var replyMention: String?
    }

    let id: String
    let author: String
    var authorAvatarURL: URL?
    let text: String
    var publishedText: String?
    var likeCountText: String?
    var authorChannelId: String?
    var actions = Actions()
    var repliesContinuation: String?
}
