import Foundation

struct YouTubeComment: Identifiable, Hashable {
    struct Actions: Hashable {
        var like: String?
        var unlike: String?
        var dislike: String?
        var undislike: String?
        var replyParams: String?
        var replyMention: String?

        func command(from current: YouTubeRating?, to requested: YouTubeRating) -> String? {
            switch (requested, current) {
            case (.like, _): self.like
            case (.dislike, _): self.dislike
            case (.neutral, .like?): self.unlike
            case (.neutral, .dislike?): self.undislike
            case (.neutral, _): nil
            }
        }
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
