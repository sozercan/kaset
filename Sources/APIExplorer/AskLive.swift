import Foundation
import YouTubeAskCore

enum AskLive {
    static func summaries(_ videoID: String, chats: Int, followUp: Bool, verbose: Bool) async {
        guard let credentials = Self.credentials(videoID) else { return }
        print("🧪 Ask Gemini live summary test\n===============================\n")
        print("Video ID: \(videoID)\nFresh chats requested: \(chats)\nServer-issued follow-up: \(followUp ? "enabled" : "disabled")")
        print("Safety: only the server-issued summary suggestion is replayed; opaque state stays in memory")
        print("\nRead-only request-profile validation:")
        guard let client = await AskParity.select(videoID, credentials: credentials) else {
            return print("\n❌ No request profile passed authenticated Ask parity validation")
        }
        print("\nSelected request profile: \(client.name)")
        print("The selected profile and runtime bundle will be reused for every live Ask request")
        var answers: [YouTubeAskParsedMessage] = []
        for chat in 1 ... chats {
            print("\nChat \(chat): server-issued summary")
            do {
                try await answers.append(Self.chat(client, videoID: videoID, followUp: followUp, verbose: verbose))
            } catch {
                return print("❌ Chat \(chat) failed: \(error.localizedDescription)")
            }
        }
        guard answers.count > 1 else { return }
        let equal = answers.contains(where: \.wasTruncated) ? "not evaluated (truncated answer)"
            : (Set(answers.map(\.text)).count == 1 ? "yes" : "no")
        print("\nFresh-chat validation:\n  Successful independent bootstraps: \(answers.count)")
        print("  Generated summaries exactly equal: \(equal)\n  Conversation identifiers: not displayed or inferred")
    }

    static func credentials(_ videoID: String) -> Credentials? {
        guard Ask.isVideoID(videoID) else {
            print("❌ Invalid YouTube video ID")
            return nil
        }
        guard let credentials = Credentials.load(.youtube), credentials.isUsable else {
            print("❌ No usable Kaset cookie export is available")
            return nil
        }
        return credentials
    }

    private static func chat(_ client: AskClient, videoID: String, followUp: Bool, verbose: Bool) async throws -> YouTubeAskParsedMessage {
        let response = try await Self.summary(client, videoID: videoID)
        Self.report(response, verbose: verbose)
        let conversation = try YouTubeAskParser.parseConversation(from: YouTubeAskWireDecoder.decode(response.data))
        guard let answer = conversation.messages.first else { throw Failure("No generated summary text was found") }
        print("\nSummary:\n\(Ask.message(answer))")
        guard followUp else { return answer }
        guard let question = conversation.suggestions.first(where: { !Ask.isSummaryLabel($0.label) }) else {
            throw Failure("The summary response did not expose a follow-up suggestion")
        }
        print("\nFollow-up question:\n\(Ask.sanitized(question.label, limit: 500))")
        let followUpResponse = try await Self.suggest(question, client)
        Self.report(followUpResponse, verbose: verbose)
        let followUpConversation = try YouTubeAskParser.parseConversation(from: YouTubeAskWireDecoder.decode(followUpResponse.data))
        guard let followUpAnswer = followUpConversation.messages.first else { throw Failure("No generated follow-up answer was found") }
        print("\nFollow-up answer:\n\(Ask.message(followUpAnswer))")
        return answer
    }

    private static func summary(_ client: AskClient, videoID: String) async throws -> WireResponse {
        let body = try JSON.object(["videoId": .string(videoID)]).data()
        let next = try await Self.step(client, "next", body, label: "Watch bootstrap request", operation: "watch bootstrap").1
        guard let bootstrap = try YouTubeAskParser.parseBootstrap(from: next) else { throw Failure("No eligible Ask bootstrap was available") }
        if let suggestion = bootstrap.suggestions.first(where: { Ask.isSummaryLabel($0.label) }) {
            return try await Self.suggest(suggestion, client)
        }
        guard let command = bootstrap.panelCommand else { throw Failure("No server-issued Ask panel continuation was available") }
        let panelBody = YouTubeAskRequestBuilder.makePanelBootstrapBody(command: command)
        let panel = try await Self.step(client, "get_panel", panelBody, label: "Ask panel bootstrap", operation: "Ask panel bootstrap").1
        let suggestions = try YouTubeAskParser.parseConversation(from: panel).suggestions
        guard let suggestion = suggestions.first(where: { Ask.isSummaryLabel($0.label) }) else {
            throw Failure("No recognizable server-issued summary suggestion was found (watch candidates: \(bootstrap.suggestions.count), panel candidates: \(suggestions.count))")
        }
        return try await Self.suggest(suggestion, client)
    }

    private static func suggest(_ suggestion: YouTubeAskParsedSuggestion, _ client: AskClient) async throws -> WireResponse {
        let body = try YouTubeAskRequestBuilder.makeDirectChipBody(command: suggestion.command, clientMessageID: Self.messageID())
        return try await Self.step(client, "get_panel", body, label: "Ask panel request", operation: "Ask suggestion").0
    }

    private static func step(_ client: AskClient, _ endpoint: String, _ body: Data, label: String, operation: String) async throws -> (WireResponse, YouTubeAskWireEnvelope) {
        do {
            return try await client.exchange(endpoint, body)
        } catch {
            switch error {
            case let .http(response): throw Failure("\(label) returned HTTP \(response.status)")
            case .signedOut: throw Failure("YouTube did not explicitly confirm the \(operation) response as signed in")
            case .undecodable: throw Failure("The \(operation) response could not be decoded")
            case .tooLarge: throw ResponseSizeLimitError(maximumBytes: InnerTube.responseLimit)
            case .configuration: throw Failure("The Ask request configuration was unavailable")
            case let .network(underlying): throw underlying
            }
        }
    }

    static func messageID() -> String {
        "youchat-\(max(0, Int64(Date().timeIntervalSince1970 * 1000)))"
    }

    static func report(_ response: WireResponse, verbose: Bool) {
        print("  HTTP \(response.status), \(response.data.count) response bytes")
        if verbose {
            print(WireAudit.summary(response))
        }
    }
}
