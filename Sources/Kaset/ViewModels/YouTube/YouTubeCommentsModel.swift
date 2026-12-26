import Foundation
import Observation

@MainActor
@Observable
final class YouTubeCommentsModel {
    private(set) var comments: [YouTubeComment] = []
    private(set) var postedComments: [YouTubeComment] = []
    private(set) var isLoading = false
    private(set) var next: String?
    private(set) var createCommentParams: String?
    private(set) var isPosting = false
    private(set) var ratings: [String: YouTubeRating] = [:]
    private(set) var replies: [String: [YouTubeComment]] = [:]
    private(set) var loadingReplies: Set<String> = []
    private(set) var postedReplies: [String: [YouTubeComment]] = [:]
    private(set) var postingReplyThreads: Set<String> = []
    private var claimed: Set<String> = []
    private var didLoadInitialPage = false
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
                let loaded = page.comments.filter { comment in !self.comments.contains { $0.id == comment.id } }
                self.comments += loaded
                self.claimCopies(of: &self.postedComments, in: loaded)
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

    func toggleRating(_ rating: YouTubeRating, of comment: YouTubeComment) async {
        let current = self.ratings[comment.id]
        let requested = current == rating ? .neutral : rating
        guard let action = comment.actions.command(from: current, to: requested), await self.perform(action) else { return }
        self.ratings[comment.id] = requested
    }

    func loadReplies(for comment: YouTubeComment) async {
        guard let token = comment.repliesContinuation, self.replies[comment.id] == nil,
              self.loadingReplies.insert(comment.id).inserted
        else { return }
        defer { self.loadingReplies.remove(comment.id) }
        do {
            let replies = try await self.client.getComments(continuation: token).comments.filter { $0.id != comment.id }
            self.replies[comment.id] = replies
            self.claimCopies(of: &self.postedReplies[comment.id, default: []], in: replies)
        } catch {
            guard !(error is CancellationError) else { return }
            DiagnosticsLogger.api.error("Failed to load replies: \(error.localizedDescription)")
        }
    }

    func postReply(text: String, to comment: YouTubeComment, inThread thread: YouTubeComment, author: YouTubeCommentAuthor) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let params = comment.actions.replyParams, self.postingReplyThreads.insert(thread.id).inserted else {
            return false
        }
        defer { self.postingReplyThreads.remove(thread.id) }
        let loadedBefore = Set(self.replies[thread.id]?.map(\.id) ?? [])
        guard await self.post({ try await self.client.postCommentReply(text: trimmed, createReplyParams: params) }) else { return false }
        self.postedReplies[thread.id, default: []].append(YouTubeComment(posted: trimmed, by: author))
        let loadedWhilePosting = (self.replies[thread.id] ?? []).filter { !loadedBefore.contains($0.id) }
        self.claimCopies(of: &self.postedReplies[thread.id, default: []], in: loadedWhilePosting)
        return true
    }

    func post(text: String, author: YouTubeCommentAuthor) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let params = self.createCommentParams, !self.isPosting else { return false }
        self.isPosting = true
        defer { self.isPosting = false }
        let loadedBefore = Set(self.comments.map(\.id))
        guard await self.post({ try await self.client.postComment(text: trimmed, createCommentParams: params) }) else { return false }
        self.postedComments.insert(YouTubeComment(posted: trimmed, by: author), at: 0)
        self.claimCopies(of: &self.postedComments, in: self.comments.filter { !loadedBefore.contains($0.id) })
        return true
    }

    private func claimCopies(of posted: inout [YouTubeComment], in loaded: [YouTubeComment]) {
        for comment in loaded where !self.claimed.contains(comment.id) {
            guard let match = posted.firstIndex(where: comment.isServerCopy) else { continue }
            posted.remove(at: match)
            self.claimed.insert(comment.id)
        }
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
}
