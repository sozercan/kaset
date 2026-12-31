import Foundation
import YouTubeAskCore

enum ParityFailure: Error, Equatable {
    enum Stage: String {
        case next
        case panel
    }

    case none
    case invalidVideoID
    case authenticationUnavailable
    case unsupportedAccountSelection
    case unsupportedOptions
    case runtimeConfigurationUnavailable
    case requestConfigurationUnavailable
    case ineligible
    case panelCommandUnavailable
    case summarySuggestionUnavailable
    case stage(Stage, String)

    var name: String {
        switch self {
        case let .stage(stage, kind): stage.rawValue + "-" + kind
        case .none: "none"
        case .ineligible: "ineligible"
        case .invalidVideoID: "invalid-video-id"
        case .authenticationUnavailable: "authentication-unavailable"
        case .unsupportedAccountSelection: "unsupported-account-selection"
        case .unsupportedOptions: "unsupported-options"
        case .runtimeConfigurationUnavailable: "runtime-configuration-unavailable"
        case .requestConfigurationUnavailable: "request-configuration-unavailable"
        case .panelCommandUnavailable: "panel-command-unavailable"
        case .summarySuggestionUnavailable: "summary-suggestion-unavailable"
        }
    }

    init(_ stage: Stage, _ error: AskExchangeError) {
        switch error {
        case .configuration: self = .requestConfigurationUnavailable
        case .tooLarge: self = .stage(stage, "response-too-large")
        case .network: self = .stage(stage, "network-failure")
        case let .http(response) where [401, 403].contains(response.status): self = .stage(stage, "authentication-rejected")
        case let .http(response) where response.status == 429: self = .stage(stage, "rate-limited")
        case .http: self = .stage(stage, "http-failure")
        case .undecodable: self = .stage(stage, "decode-failure")
        case .signedOut: self = .stage(stage, "authentication-rejected")
        }
    }
}

struct ParityReport {
    struct Metrics {
        var status: Int?
        var bytes: Int?
        var format: String?
        var chips = 0
        var freeText = "not-run"
    }

    let profile: String
    var next = Metrics()
    var panel = Metrics()
    var eligibility = "unknown"
    var failure = ParityFailure.none

    var lines: [String] {
        let value = { (metric: Int?) in metric.map(String.init) ?? "not-run" }
        return [
            "profile: \(self.profile)", "status: next=\(value(self.next.status)) panel=\(value(self.panel.status))",
            "size: next=\(value(self.next.bytes)) panel=\(value(self.panel.bytes))",
            "format: next=\(self.next.format ?? "not-run") panel=\(self.panel.format ?? "not-run")", "eligibility: \(self.eligibility)",
            "chip-counts: next=\(self.next.chips) panel=\(self.panel.chips)",
            "free-text-capability: next=\(self.next.freeText) panel=\(self.panel.freeText)", "failure-category: \(self.failure.name)",
        ]
    }

    func render() {
        print(self.lines.joined(separator: "\n"))
    }
}

enum AskParity {
    static func run(_ videoID: String, settings: Settings, unsupportedOptions: Bool) async {
        let credentials = settings.guest ? nil : Credentials.load(.youtube).flatMap { $0.isUsable ? $0 : nil }
        let preflight: ParityFailure? = if !Ask.isVideoID(videoID) {
            .invalidVideoID
        } else if unsupportedOptions {
            .unsupportedOptions
        } else if credentials == nil {
            .authenticationUnavailable
        } else if !settings.usesDefaultAccount {
            .unsupportedAccountSelection
        } else {
            nil
        }
        guard let credentials, preflight == nil else {
            return ParityReport(profile: "preflight", failure: preflight ?? .none).render()
        }
        _ = await Self.select(videoID, credentials: credentials, evaluateAll: true)
    }

    static func select(_ videoID: String, credentials: Credentials, evaluateAll: Bool = false) async -> AskClient? {
        var selected: AskClient?
        let fixed = YouTubeAskRequestProfile.orderedParityProfiles(runtimeClientVersion: YouTubeAskRequestProfile.productionClientVersion)
        for profile in fixed.prefix(2) {
            let client = AskClient(profile: profile, runtime: nil, credentials: credentials)
            let report = await Self.evaluate(client, videoID: videoID)
            report.render()
            if report.failure == .none {
                selected = selected ?? client
                guard evaluateAll else { return client }
            }
            print()
        }
        guard let runtime = try? await AskRuntime.load(credentials) else {
            ParityReport(profile: "runtime-web-all-proofs", failure: .runtimeConfigurationUnavailable).render()
            return selected
        }
        let profile = YouTubeAskRequestProfile.orderedParityProfiles(runtimeClientVersion: runtime.clientVersion)[2]
        let client = AskClient(profile: profile, runtime: runtime, credentials: credentials)
        let report = await Self.evaluate(client, videoID: videoID)
        report.render()
        return selected ?? (report.failure == .none ? client : nil)
    }

    static func evaluate(_ client: AskClient, videoID: String) async -> ParityReport {
        var report = ParityReport(profile: client.name)
        do {
            let bootstrap = try await Self.bootstrap(client, videoID: videoID, report: &report)
            guard let command = bootstrap.panelCommand else { throw ParityFailure.panelCommandUnavailable }
            let envelope = try await Self.stage(.panel, client, "get_panel", YouTubeAskRequestBuilder.makePanelBootstrapBody(command: command), into: &report.panel)
            guard let conversation = try? YouTubeAskParser.parseConversation(from: envelope) else { throw ParityFailure.stage(.panel, "parse-failure") }
            report.panel.chips = conversation.suggestions.count
            report.panel.freeText = conversation.freeTextCommand == nil ? "absent" : "present"
            guard (bootstrap.suggestions.map(\.label) + conversation.suggestions.map(\.label)).contains(where: Ask.isSummaryLabel) else {
                throw ParityFailure.summarySuggestionUnavailable
            }
        } catch {
            report.failure = error as? ParityFailure ?? .requestConfigurationUnavailable
        }
        return report
    }

    private static func bootstrap(_ client: AskClient, videoID: String, report: inout ParityReport) async throws -> YouTubeAskParsedBootstrap {
        let body = try JSON.object(["videoId": .string(videoID)]).data()
        let envelope = try await Self.stage(.next, client, "next", body, into: &report.next)
        let parsed: YouTubeAskParsedBootstrap?
        do {
            parsed = try YouTubeAskParser.parseBootstrap(from: envelope)
        } catch {
            throw ParityFailure.stage(.next, "parse-failure")
        }
        guard let parsed else {
            report.eligibility = "ineligible"
            throw ParityFailure.ineligible
        }
        report.eligibility = "eligible"
        report.next.chips = parsed.suggestions.count
        report.next.freeText = parsed.freeTextCommand == nil ? "absent" : "present"
        return parsed
    }

    private static func stage(
        _ stage: ParityFailure.Stage, _ client: AskClient, _ endpoint: String, _ body: Data, into metrics: inout ParityReport.Metrics
    ) async throws -> YouTubeAskWireEnvelope {
        do {
            let (response, envelope) = try await client.exchange(endpoint, body)
            (metrics.status, metrics.bytes, metrics.format) = (response.status, response.data.count, Ask.wireFormat(envelope))
            return envelope
        } catch {
            metrics.status = error.response?.status
            metrics.bytes = error.response?.data.count
            if case let .signedOut(_, envelope) = error {
                metrics.format = Ask.wireFormat(envelope)
            }
            throw ParityFailure(stage, error)
        }
    }
}
