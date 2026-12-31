import Foundation
import Observation

@MainActor
@Observable
final class YouTubeCommentsModel {
    private(set) var comments: [YouTubeComment] = []
    private(set) var isLoading = false
    private(set) var next: String?
    private(set) var createCommentParams: String?
    private(set) var isPosting = false
    private(set) var liked: Set<String> = []
    private(set) var disliked: Set<String> = []
    private(set) var replies: [String: [YouTubeComment]] = [:]
    private(set) var loadingReplies: Set<String> = []
    private(set) var postedReplies: [String: [YouTubeComment]] = [:]
    private(set) var postingReplyThreads: Set<String> = []
    private var claimed: Set<String> = []
    private(set) var didLoadInitialPage = false
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    private let client: any YouTubeClientProtocol

    init(client: any YouTubeClientProtocol, next: String? = nil) {
        self.client = client
        self.next = next
    }

    var canComment: Bool {
        self.createCommentParams != nil
    }

    func confirmedPostedReplies(inThread threadID: String) -> [YouTubeComment] {
        (self.replies[threadID] ?? []).filter { self.claimed.contains($0.id) }
    }

    func loadInitialPageIfNeeded() async {
        guard !self.didLoadInitialPage else { return }
        await self.loadMore()
    }

    func loadMore() async {
        if let loadTask {
            await loadTask.value
            return
        }
        guard let token = self.next else {
            self.didLoadInitialPage = true
            return
        }
        self.isLoading = true
        let task = Task {
            do {
                let page = try await self.client.getComments(continuation: token)
                guard !Task.isCancelled else { return }
                var seen = Set(self.comments.map(\.id))
                self.comments += page.comments.filter { seen.insert($0.id).inserted }
                self.next = page.next
                self.createCommentParams = page.createCommentParams ?? self.createCommentParams
            } catch {
                guard !Task.isCancelled else { return }
                if !(error is CancellationError) {
                    DiagnosticsLogger.api.error("Failed to load comments: \(error.localizedDescription)")
                    self.next = nil
                }
            }
            (self.didLoadInitialPage, self.isLoading, self.loadTask) = (true, false, nil)
        }
        self.loadTask = task
        await task.value
    }

    func cancel() {
        self.loadTask?.cancel()
        self.loadTask = nil
        (self.isLoading, self.isPosting, self.next) = (false, false, nil)
        (self.loadingReplies, self.postingReplyThreads) = ([], [])
    }

    func toggleLike(_ comment: YouTubeComment) async {
        let isLiked = self.liked.contains(comment.id)
        guard let action = isLiked ? comment.actions.unlike : comment.actions.like, await self.perform(action) else { return }
        if isLiked {
            self.liked.remove(comment.id)
        } else {
            self.liked.insert(comment.id)
            self.disliked.remove(comment.id)
        }
    }

    func toggleDislike(_ comment: YouTubeComment) async {
        let isDisliked = self.disliked.contains(comment.id)
        guard let action = isDisliked ? comment.actions.undislike : comment.actions.dislike, await self.perform(action) else { return }
        if isDisliked {
            self.disliked.remove(comment.id)
        } else {
            self.disliked.insert(comment.id)
            self.liked.remove(comment.id)
        }
    }

    func loadReplies(for comment: YouTubeComment) async {
        guard let token = comment.repliesContinuation, self.replies[comment.id] == nil,
              self.loadingReplies.insert(comment.id).inserted
        else { return }
        defer { self.loadingReplies.remove(comment.id) }
        do {
            let replies = try await self.client.getComments(continuation: token).comments.filter { $0.id != comment.id }
            self.replies[comment.id] = replies
            var remaining = self.postedReplies[comment.id] ?? []
            for reply in replies {
                if let match = remaining.firstIndex(where: { Self.isServerCopy(reply, of: $0) }) {
                    remaining.remove(at: match)
                    self.claimed.insert(reply.id)
                }
            }
            self.postedReplies[comment.id] = remaining.isEmpty ? nil : remaining
        } catch {
            guard !(error is CancellationError) else { return }
            DiagnosticsLogger.api.error("Failed to load replies: \(error.localizedDescription)")
        }
    }

    func postReply(text: String, to comment: YouTubeComment, inThread thread: YouTubeComment, author: (name: String, avatarURL: URL?)?) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let params = comment.actions.replyParams, self.postingReplyThreads.insert(thread.id).inserted else {
            return false
        }
        defer { self.postingReplyThreads.remove(thread.id) }
        let loadedBefore = Set(self.replies[thread.id]?.map(\.id) ?? [])
        guard await self.post({ try await self.client.postCommentReply(text: trimmed, createReplyParams: params) }) else { return false }
        let reply = YouTubeComment(
            id: "posted-\(UUID().uuidString)", author: author?.name ?? String(localized: "You"),
            authorAvatarURL: author?.avatarURL, text: trimmed
        )
        let loadedWhilePosting = (self.replies[thread.id] ?? []).filter { !loadedBefore.contains($0.id) && !self.claimed.contains($0.id) }
        if let copy = loadedWhilePosting.first(where: { Self.isServerCopy($0, of: reply) }) {
            self.claimed.insert(copy.id)
        } else {
            self.postedReplies[thread.id, default: []].append(reply)
        }
        return true
    }

    func post(text: String) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let params = self.createCommentParams, !self.isPosting else { return false }
        self.isPosting = true
        defer { self.isPosting = false }
        return await self.post { try await self.client.postComment(text: trimmed, createCommentParams: params) }
    }

    private func post(_ send: () async throws -> Void) async -> Bool {
        do {
            try await send()
            HapticService.success()
            return true
        } catch {
            DiagnosticsLogger.api.error("Failed to post comment: \(error.localizedDescription)")
            HapticService.error()
            return false
        }
    }

    private func perform(_ action: String) async -> Bool {
        do {
            try await self.client.performCommentAction(action)
            HapticService.toggle()
            return true
        } catch {
            DiagnosticsLogger.api.error("Failed to toggle comment rating: \(error.localizedDescription)")
            return false
        }
    }

    private static func isServerCopy(_ loaded: YouTubeComment, of posted: YouTubeComment) -> Bool {
        posted.author.hasPrefix("@") && loaded.author == posted.author
            && loaded.text.trimmingCharacters(in: .whitespacesAndNewlines) == posted.text
    }
}
