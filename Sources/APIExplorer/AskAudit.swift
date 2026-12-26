import Foundation
import YouTubeAskCore

enum AskAudit {
    static func run(_ videoID: String, settings: Settings) async {
        guard Ask.isVideoID(videoID) else { return print("❌ Invalid YouTube video ID") }
        guard settings.usesDefaultAccount else {
            print("❌ ask-video-audit does not support --authuser or --brand")
            return print("   The watch-page GET cannot safely guarantee the same selected identity as API probes.")
        }
        var settings = settings
        settings.target = .youtube
        let credentials = settings.usableCredentials
        print("🔬 Ask Gemini / YouChat API audit\n=================================\n\nVideo ID: \(videoID)")
        print("Auth material: \(credentials != nil ? "✅ available (server validity checked below)" : "⚠️ unavailable")")
        print("Safety: read-only probes; no prompt is submitted; opaque values remain hidden")
        print(settings.verbose ? "Verbose mode remains schema-only; raw response values are never emitted\n" : "")
        do {
            print("1) Watch-next bootstrap (`next`)")
            let api = try await InnerTube.connect(settings, cookies: credentials?.cookies ?? [])
            let bootstrap = try await Self.next(api, videoID: videoID, credentials: credentials)
            print("\n2) Ask panel bootstrap (`get_panel`, server-issued continuation)")
            try await Self.panel(api, command: bootstrap?.panelCommand, credentials: credentials)
            print("\n3) Combined watch bootstrap (`get_watch`)")
            let watch: [String: JSON] = ["playerRequest": ["videoId": .string(videoID)], "watchNextRequest": ["videoId": .string(videoID)]]
            try await print(WireAudit.summary(api.send("get_watch", watch, auth: credentials)))
            print("\n4) AI answer transport capability (`get_answer`, empty read-only probe)")
            try await print(WireAudit.summary(api.send("get_answer", [:], auth: credentials)))
            print("\n5) Current web frontend capability markers")
            try await Self.frontend(videoID: videoID, cookies: credentials?.cookies ?? [], verbose: settings.verbose)
        } catch {
            print("❌ Audit failed: \(error.localizedDescription)")
        }
    }

    private static func next(_ api: InnerTube, videoID: String, credentials: Credentials?) async throws -> YouTubeAskParsedBootstrap? {
        let response = try await api.send("next", ["videoId": .string(videoID)], auth: credentials)
        print(WireAudit.summary(response))
        let envelope = try? YouTubeAskWireDecoder.decode(response.data)
        let bootstrap = envelope.flatMap { try? YouTubeAskParser.parseBootstrap(from: $0) }
        switch envelope.map(Ask.session) {
        case .guest?:
            print("  Server session: ❌ signed out")
            if credentials != nil {
                print("  ⚠️ The available cookie export was not accepted as a signed-in YouTube WEB session.")
            }
        case .signedIn?: print("  Server session: ✅ signed in")
        default: break
        }
        let suggestions = bootstrap?.suggestions ?? []
        print("  Server-issued query suggestions: \(suggestions.count)")
        guard suggestions.contains(where: { Ask.isSummaryLabel($0.label) }) else {
            print("  Summary suggestion: unavailable")
            return bootstrap
        }
        print("  Summary suggestion: ✅ available")
        if api.settings.verbose, let json = try? JSON(data: response.data), case .object = json {
            AskSchema.print(json)
        }
        return bootstrap
    }

    private static func panel(_ api: InnerTube, command: YouTubeAskContinuationCommand?, credentials: Credentials?) async throws {
        guard let command else { return print("   No server-issued Ask panel continuation was available.") }
        let body = try JSON(data: YouTubeAskRequestBuilder.makePanelBootstrapBody(command: command)).object
        let response = try await api.send("get_panel", body, auth: credentials)
        print(WireAudit.summary(response))
        guard let envelope = try? YouTubeAskWireDecoder.decode(response.data),
              let suggestions = try? YouTubeAskParser.parseConversation(from: envelope).suggestions
        else { return }
        print("  Server-issued panel suggestions: \(suggestions.count)")
        print("  Panel summary suggestion: \(suggestions.contains { Ask.isSummaryLabel($0.label) } ? "✅ available" : "unavailable")")
    }

    private static func frontend(videoID: String, cookies: [HTTPCookie], verbose: Bool) async throws {
        var components = URLComponents(string: "https://www.youtube.com/watch")
        components?.queryItems = [URLQueryItem(name: "v", value: videoID)]
        guard let watchURL = components?.url else { return print("   ❌ Could not construct watch URL") }
        let page = try await Self.fetch(watchURL, cookies: cookies)
        guard page.succeeded, ["text/html", "application/xhtml+xml"].contains(page.mediaType ?? ""), let html = page.html else {
            return print("   ❌ Watch page source unavailable or not HTML (HTTP \(page.status))")
        }
        var script: String?
        if let scriptURL = FrontendAudit.mainScriptURL(in: html, base: watchURL) {
            do {
                let response = try await Self.fetch(scriptURL, cookies: [])
                let types = ["application/ecmascript", "application/javascript", "text/ecmascript", "text/javascript"]
                script = response.succeeded && types.contains(response.mediaType ?? "") ? response.html : nil
                print("   Watch page HTTP \(page.status)" + (script == nil ? "; main app source unavailable" : ", main app HTTP \(response.status)"))
            } catch let error as ResponseSizeLimitError {
                print("   Main app source skipped: \(error.localizedDescription)")
            } catch {
                print("   Watch page HTTP \(page.status); main app source unavailable")
            }
        } else {
            print("   Watch page HTTP \(page.status); main app asset not found")
        }
        print(FrontendAudit.capabilitySummary(html: html, mainJavaScript: script))
        if verbose, let script {
            print("\n" + FrontendAudit.flowSummary(mainJavaScript: script))
        }
    }

    private static func fetch(_ url: URL, cookies: [HTTPCookie]) async throws -> WireResponse {
        let allowed = { (url: URL?) in
            url?.scheme?.lowercased() == "https" && url?.host?.lowercased() == "www.youtube.com" && (url?.port ?? 443) == 443
        }
        guard allowed(url) else { throw Failure("Only HTTPS www.youtube.com resources are allowed") }
        let response = try await HTTP.get(url, cookies: cookies, timeout: 20, limit: 24 * 1_048_576)
        guard allowed(response.url) else { throw Failure("Invalid or cross-origin web response") }
        return response
    }
}

enum AskSchema {
    static func print(_ json: JSON) {
        if let layers = summaryLayers(json) {
            Swift.print("  Summary suggestion schema (values hidden):\n" + layers.map { "    - " + $0 }.joined(separator: "\n"))
        }
        Swift.print("  Summary chip schema tree (values hidden):")
        json.first("chipData").map { Self.tree($0, depth: 7).forEach { Swift.print("    - " + $0) } }
        for key in ["sendUserQueryCommand", "formDataDecoratorCommand"] {
            Swift.print("  \(key) schema (values hidden):")
            (json.first(key).map { Self.tree($0, depth: 10) } ?? ["unavailable"]).forEach { Swift.print("    - " + $0) }
        }
    }

    static func safeKey(_ key: String) -> String {
        let allowed = CharacterSet(charactersIn: "$-._abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return !key.isEmpty && key.count <= 80 && key.unicodeScalars.allSatisfy(allowed.contains) ? key : "<redacted-key>"
    }

    static func describe(_ value: JSON) -> String {
        switch value {
        case .string: "string"
        case .bool: "bool"
        case .number: "number"
        case .null: "null"
        case let .object(object):
            "object{\(object.keys.map(Self.safeKey).sorted().prefix(16).joined(separator: ","))\(object.count > 16 ? ",…" : "")}"
        case let .array(array): "array<\(array.first.map(Self.describe) ?? "empty")>"
        }
    }

    static func tree(_ root: JSON, depth maximum: Int) -> [String] {
        var lines: [String] = []
        var visited = 0
        func append(_ value: JSON, path: String, depth: Int) {
            guard depth <= maximum, visited < 400 else { return }
            visited += 1
            let isArray = value.kind == "array"
            lines.append("\(path): " + (["object", "array"].contains(value.kind) ? value.kind : Self.describe(value)))
            for (index, (key, nested)) in value.children.prefix(isArray ? 4 : 32).enumerated() {
                append(nested, path: path + (key.map { "." + Self.safeKey($0) } ?? "[\(index)]"), depth: depth + 1)
            }
        }
        append(root, path: "$", depth: 0)
        return lines + (visited >= 400 ? ["<schema traversal bounded>"] : [])
    }

    static func layer(_ via: String, _ object: [String: JSON]) -> String {
        let fields = object.keys.sorted().prefix(24).map { "\(Self.safeKey($0)):\(Self.describe(object[$0] ?? .null))" }
        return "via \(via) -> {\(fields.joined(separator: ", "))\(object.count > 24 ? ", …" : "")}"
    }

    static func summaryLayers(_ root: JSON) -> [String]? {
        var visited = 0
        var seen = Set<String>()
        var result: [String]?
        func walk(_ value: JSON, depth: Int, via: String, context: [String]) {
            guard result == nil, depth <= 80, visited < 100_000 else { return }
            visited += 1
            var context = context
            if case let .object(object) = value {
                context = Array((context + [Self.layer(via, object)]).suffix(8))
                if case let .object(model)? = object["youChatItemViewModel"] {
                    result = Self.summaryChip(model, context: context, seen: &seen)
                }
            }
            for (index, (key, nested)) in value.children.prefix(2048).enumerated() {
                walk(nested, depth: depth + 1, via: key.map(Self.safeKey) ?? "[\(index)]", context: context)
            }
        }
        walk(root, depth: 0, via: "$", context: [])
        return result
    }

    private static func summaryChip(_ model: [String: JSON], context: [String], seen: inout Set<String>) -> [String]? {
        guard case let .object(chips)? = model["chipsData"], case let .array(items)? = chips["chipData"] else { return nil }
        let base = Array((context + [Self.layer("youChatItemViewModel", model)]).suffix(8))
        let chipsContext = Array((base + [Self.layer("chipsData", chips)]).suffix(8))
        for (index, chip) in items.prefix(2048).enumerated() {
            guard case let .object(fields) = chip, let continuation = chip["continuation"].nonEmptyString,
                  let label = chip["text"].text, label.count <= 200, seen.insert(continuation).inserted
            else { continue }
            if Ask.isSummaryLabel(label) {
                return Array((chipsContext + [Self.layer("[\(index)]", fields)]).suffix(8))
            }
        }
        return nil
    }
}
