import Foundation
import Synchronization
import Testing
import YouTubeAskCore
@testable import Kaset

enum YouTubeAskFixtures {
    enum Reply: Sendable {
        case data(Data)
        case status(Int)
        case failure
        case oversized
    }

    final class Requests: Sendable {
        private let storage = Mutex<[(URLRequest, Data?)]>([])

        var values: [URLRequest] {
            self.storage.withLock { $0.map(\.0) }
        }

        var bodies: [Data?] {
            self.storage.withLock { $0.map(\.1) }
        }

        func append(_ request: URLRequest) -> Int {
            self.storage.withLock {
                $0.append((request, YouTubeAskFixtures.read(request)))
                return $0.count
            }
        }
    }

    @MainActor
    struct Harness {
        let client: YouTubeClient
        let authService: AuthService
        let requests: Requests
    }

    @MainActor
    static func client(_ replies: [Reply], enabled: Bool = true) async throws -> Harness {
        let requests = Requests()
        let session = MockURLProtocol.makeMockSession { request in
            let index = requests.append(request) - 1
            guard index < replies.count else {
                Issue.record("Unexpected Ask request \(index + 1)")
                throw URLError(.badServerResponse)
            }
            return try Self.respond(request, with: replies[index])
        }
        let webKitManager = WebKitManager.makeTestInstance()
        let cookie = try #require(HTTPCookie(properties: [
            .name: "__Secure-3PAPISID", .value: "mock-token", .domain: ".youtube.com", .path: "/",
        ]))
        await webKitManager.dataStore.httpCookieStore.setCookie(cookie)
        let authService = AuthService(webKitManager: webKitManager)
        authService.completeLogin(sapisid: "mock-token")
        let client = YouTubeClient(
            authService: authService, webKitManager: webKitManager, session: session, askFeatureEnabled: enabled, cache: APICache()
        )
        client.askAccountBindingProvider = { YouTubeAskAccountBinding(scopeID: "fixture-primary-scope") }
        return Harness(client: client, authService: authService, requests: requests)
    }

    static let binding = YouTubeAskBinding(
        videoID: "fixture-video", authenticationGeneration: 0, account: YouTubeAskAccountBinding(scopeID: "fixture-scope"), session: UUID()
    )
    static let freeTextCommand = YouTubeAskFreeTextCommand(continuation: "fixture-free-text", clickTrackingParams: "fixture-click-tracking")

    static func suggestions(_ labels: [String]) -> [YouTubeAskParsedSuggestion] {
        labels.enumerated().map { YouTubeAskParsedSuggestion(label: $1, command: YouTubeAskContinuationCommand("fixture-suggestion-\($0)")) }
    }

    static func bootstrap(_ labels: [String], freeText: Bool = false) -> YouTubeAskBootstrap {
        YouTubeAskBootstrap(
            parsed: YouTubeAskParsedBootstrap(
                panelCommand: nil, freeTextCommand: freeText ? self.freeTextCommand : nil, suggestions: self.suggestions(labels)
            ),
            binding: self.binding
        )
    }

    static func conversation(
        _ labels: [String], messages: [YouTubeAskMessage] = [], freeText: Bool = false
    ) -> YouTubeAskConversation {
        YouTubeAskConversation(
            messages: messages, suggestions: self.suggestions(labels),
            freeTextCommand: freeText ? self.freeTextCommand : nil, binding: self.binding
        )
    }

    static func body(_ requests: Requests, at index: Int) throws -> JSON {
        let data = try #require(requests.bodies[index])
        return try JSON(data: data)
    }

    private static func respond(_ request: URLRequest, with reply: Reply) throws -> (HTTPURLResponse, Data) {
        let url = try #require(request.url)
        var headers = ["Content-Type": "application/json"]
        var (status, data) = (200, Data("{}".utf8))
        switch reply {
        case let .data(body): data = body
        case let .status(code): status = code
        case .oversized: headers["Content-Length"] = String(YouTubeAskLimits.maximumResponseBytes + 1)
        case .failure: throw URLError(.timedOut)
        }
        let response = try #require(HTTPURLResponse(
            url: url, statusCode: status, httpVersion: nil, headerFields: headers
        ))
        return (response, data)
    }

    private static func read(_ request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return data }
            data.append(buffer, count: count)
        }
    }

    static let eligibleNext = Data(
        #"""
        {
          "contents": {},
          "engagementPanels": [
            {
              "engagementPanelSectionListRenderer": {
                "panelIdentifier": "PAyouchat",
                "content": {
                  "youChatItemViewModel": {
                    "chipsData": {
                      "chipData": [
                        {
                          "text": {"simpleText": "Explain the main idea"},
                          "continuation": "fixture-chip-a"
                        },
                        {
                          "text": {"simpleText": "Résumer les points clés"},
                          "continuation": "fixture-chip-b"
                        }
                      ]
                    },
                    "sendUserQueryCommand": {
                      "innertubeCommand": {
                        "clickTrackingParams": "fixture-free-text-click-tracking",
                        "continuationCommand": {
                          "request": "CONTINUATION_REQUEST_TYPE_GET_PANEL",
                          "token": "fixture-free-text-continuation"
                        }
                      }
                    }
                  }
                }
              }
            }
          ]
        }
        """#.utf8
    )

    static let panelOnlyNext = Data(
        #"""
        {
          "contents": {},
          "engagementPanels": [
            {
              "engagementPanelSectionListRenderer": {
                "panelIdentifier": "PAyouchat",
                "continuationEndpoint": {
                  "continuationCommand": {
                    "request": "CONTINUATION_REQUEST_TYPE_GET_PANEL",
                    "token": "fixture-panel-continuation"
                  }
                }
              }
            }
          ]
        }
        """#.utf8
    )

    static let initialPanel = Data(
        #"""
        {
          "onResponseReceivedCommands": [
            {
              "appendContinuationItemsAction": {
                "continuationItems": [
                  {
                    "youChatItemViewModel": {
                      "chipsData": {
                        "chipData": [
                          {
                            "text": {"simpleText": "Ask a follow-up"},
                            "continuation": "fixture-follow-up"
                          }
                        ]
                      }
                    }
                  }
                ]
              }
            }
          ]
        }
        """#.utf8
    )

    static let conversation = Data(
        #"""
        {
          "onResponseReceivedCommands": [
            {
              "appendContinuationItemsAction": {
                "continuationItems": [
                  {
                    "youChatTextMessageViewModel": {
                      "text": {"content": "A synthetic assistant response."}
                    }
                  },
                  {
                    "youChatItemViewModel": {
                      "chipsData": {
                        "chipData": [
                          {
                            "text": {"simpleText": "Continue"},
                            "continuation": "fixture-next-chip"
                          }
                        ]
                      }
                    }
                  }
                ]
              }
            }
          ]
        }
        """#.utf8
    )
}
