import Foundation
import YouTubeAskCore

struct AskFreeText {
    private struct Stage {
        let failed: String
        let http: String
        let rejected: String
    }

    private static let next = Stage(
        failed: "The authenticated watch bootstrap request failed", http: "The authenticated watch bootstrap returned HTTP",
        rejected: "YouTube did not explicitly confirm the watch bootstrap as signed in"
    )
    private static let panel = Stage(
        failed: "The prompt-free initial Ask panel request failed", http: "The prompt-free initial Ask panel returned HTTP",
        rejected: "YouTube did not explicitly confirm the initial Ask panel as signed in"
    )
    private static let unavailable = "No eligible PAyouchat free-text command was available from next or initial get_panel"
    private static let decodeFailed = "The Ask response could not be decoded safely"

    let api: InnerTube
    let credentials: Credentials

    static func run(_ videoID: String, prompt: String) async {
        guard let credentials = AskLive.credentials(videoID) else { return }
        print("🧪 Ask Gemini guarded free-text test\n====================================\n")
        print("Video ID: validated (value not displayed)\nPrompt: loaded privately (\(prompt.count) characters; content not displayed)")
        print("Safety: at most one prompt-free initial get_panel plus one generated get_panel; no retry or raw output")
        print("Request profile: runtime WEB configuration validated by the read-only Ask audit")
        do {
            guard let runtime = try? await AskRuntime.load(credentials) else {
                throw Failure("The authenticated WEB request snapshot could not be prepared")
            }
            let api = InnerTube(settings: Settings(target: .youtube), apiKey: runtime.key, liveClientVersion: runtime.clientVersion)
            try await AskFreeText(api: api, credentials: credentials).submit(prompt, videoID: videoID)
        } catch let error as Failure {
            print("❌ Free-text validation failed: \(error.localizedDescription)")
        } catch {
            print("❌ Free-text validation failed safely; no raw values were displayed")
        }
    }

    private func submit(_ prompt: String, videoID: String) async throws {
        let (command, source) = try await self.command(videoID: videoID)
        print("Eligible PAyouchat free-text command: validated from \(source) (opaque values hidden)")
        let response = try await self.send(prompt, command: command)
        AskLive.report(response, verbose: false)
        guard response.succeeded else { throw Failure("The one-shot free-text request returned HTTP \(response.status)") }
        guard let envelope = try? YouTubeAskWireDecoder.decode(response.data) else { throw Failure(Self.decodeFailed) }
        guard let conversation = try? YouTubeAskParser.parseConversation(from: envelope) else {
            throw Failure("The one-shot free-text response did not match a confirmed YouChat response container")
        }
        guard !conversation.messages.isEmpty else { throw Failure("The one-shot free-text response did not contain visible assistant text") }
        print("\nAssistant response:")
        conversation.messages.forEach { print(Ask.message($0)) }
        print("\nServer-issued follow-up suggestions: \(conversation.suggestions.count)")
        print("Opaque command and conversation values were not displayed or saved")
    }

    private func command(videoID: String) async throws -> (YouTubeAskFreeTextCommand, String) {
        let next = try await self.exchange(Self.next, "next", ["videoId": .string(videoID)], verifySession: false)
        let bootstrap = try Self.parse { try YouTubeAskParser.parseBootstrap(from: next) }
        if let command = bootstrap.freeTextCommand {
            return (command, "next")
        }
        guard let panelCommand = bootstrap.panelCommand else { throw Failure(Self.unavailable) }
        let body = try JSON(data: YouTubeAskRequestBuilder.makePanelBootstrapBody(command: panelCommand)).object
        let panel = try await self.exchange(Self.panel, "get_panel", body, verifySession: true)
        guard let command = try Self.parse({ try YouTubeAskParser.parseConversation(from: panel) }).freeTextCommand else {
            throw Failure(Self.unavailable)
        }
        return (command, "initial-get-panel")
    }

    private static func parse<Value>(_ parse: () throws -> Value?) throws -> Value {
        do {
            guard let value = try parse() else { throw Failure(self.unavailable) }
            return value
        } catch let error as Failure {
            throw error
        } catch YouTubeAskCoreError.ambiguousBootstrap {
            throw Failure("Multiple distinct eligible PAyouchat free-text commands were present")
        } catch {
            throw Failure("The eligible PAyouchat free-text command did not match the exact supported schema")
        }
    }

    private func send(_ prompt: String, command: YouTubeAskFreeTextCommand) async throws -> WireResponse {
        let body: JSON
        let tracking: JSON
        do {
            body = try JSON(data: YouTubeAskRequestBuilder.makeFreeTextBody(
                command: command, clientMessageID: AskLive.messageID(), userInputText: prompt, playerOffsetMilliseconds: 0
            ))
            tracking = try JSON(data: YouTubeAskRequestBuilder.makeFreeTextClickTrackingContext(command: command))
            guard Set(tracking.object.keys) == ["clickTracking"], Set(tracking["clickTracking"].object.keys) == ["clickTrackingParams"] else {
                throw Failure("")
            }
        } catch {
            throw Failure("The fixed free-text request body could not be encoded")
        }
        do {
            return try await self.post("get_panel", body.object, clickTracking: tracking["clickTracking"], verifySession: true)
        } catch let error as Failure {
            throw error
        } catch is ResponseSizeLimitError {
            throw Failure("The Ask response exceeded the safety limit")
        } catch {
            throw Failure("The one-shot free-text request failed")
        }
    }

    private func exchange(_ stage: Stage, _ endpoint: String, _ body: [String: JSON], verifySession: Bool) async throws -> YouTubeAskWireEnvelope {
        do {
            return try await Ask.exchange { try await self.post(endpoint, body, verifySession: verifySession) }.1
        } catch {
            switch error {
            case .tooLarge: throw Failure("The Ask response exceeded the safety limit")
            case let .network(failure as Failure): throw failure
            case .network, .configuration: throw Failure(stage.failed)
            case let .http(response): throw Failure("\(stage.http) \(response.status)")
            case .undecodable: throw Failure(Self.decodeFailed)
            case .signedOut: throw Failure(stage.rejected)
            }
        }
    }

    private func post(_ endpoint: String, _ body: [String: JSON], clickTracking: JSON? = nil, verifySession: Bool) async throws -> WireResponse {
        var prepared = try self.api.prepare(endpoint, body, auth: self.credentials)
        if let clickTracking, case var .object(context)? = prepared.body["context"] {
            context["clickTracking"] = clickTracking
            prepared.body["context"] = .object(context)
        }
        let data = try prepared.data()
        try YouTubeAskRequestBuilder.validateRequestBodySize(data)
        guard !verifySession || Credentials.load(.youtube)?.cookieHeader == self.credentials.cookieHeader else {
            throw Failure("The authenticated WEB request snapshot changed before the private prompt could be sent")
        }
        return try await InnerTube.post(prepared.url, headers: prepared.headers, body: data)
    }
}
