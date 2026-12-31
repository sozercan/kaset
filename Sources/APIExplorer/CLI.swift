import Foundation

struct Options: Sendable {
    var settings = Settings()
    var confirmLive = false
    var confirmHistoryWrite = false
    var followUp = false
    var freshChats = 1
    var bodyFile: String?
    var promptFile: String?
    var follow: [Int] = []
    var limit: Int?
    var mobile: MobileProfile.Kind?
    var mobileWebKey = false
    var mobileCookieOnly = false
    var tokenFile: String?
    var positional: [String] = []
}

enum Command: Equatable, Sendable {
    case help
    case list
    case auth
    case accounts
    case brandAccounts
    case browse(id: String, params: String?)
    case action(endpoint: String, body: String?)
    case wire(endpoint: String, body: String?)
    case discoverHelp
    case discover(endpoint: String, body: String?)
    case askAudit(videoID: String)
    case askParity(videoID: String, extraArguments: Bool)
    case askLive(videoID: String)
    case askFreeText(videoID: String)
    case searchAudit(query: String)
    case continuation(token: String, endpoint: String)
    case audioProbe(videoID: String, source: AudioProbe.Source)
    case playReportProbe(videoID: String, send: Bool)
    case queueProbe(videoID: String, playlistID: String?)
    case analyzeFile(path: String)
    case ytcfg(page: String?)
    case signinProbe(brand: String, authUser: Int, next: String?)
    case signinProbeReal(next: String?)
}

struct UsageError: Error, Equatable {
    let lines: [String]

    init(_ message: String, _ details: String...) {
        self.lines = ["❌ " + message] + details
    }
}

enum CLI {
    static func run(_ arguments: [String]) async -> Int32 {
        do {
            let (command, options) = try Self.parse(Array(arguments.dropFirst()))
            return await Self.execute(command, options) ? 0 : 1
        } catch {
            print(error.lines.joined(separator: "\n"))
            return 1
        }
    }

    static func parse(_ arguments: [String]) throws(UsageError) -> (Command, Options) {
        var options = Options()
        var index = arguments.startIndex
        while index < arguments.endIndex {
            let argument = arguments[index]
            index += 1
            if argument == "--" {
                options.positional += arguments[index...]
                break
            }
            guard let flag = Flag.table[argument] else {
                guard !argument.hasPrefix("--") || argument == "--help" else {
                    throw UsageError("Unknown option", "   Run 'swift run api-explorer help' for usage, or put -- before literal arguments")
                }
                options.positional.append(argument)
                continue
            }
            let value = index < arguments.endIndex ? arguments[index] : nil
            index += try flag.apply(value, &options)
        }
        guard let name = options.positional.first, !Self.asksForHelp(arguments) else { return (.help, options) }
        if let violation = CommandTable.rules.first(where: { $0.violated(name, options) }) {
            throw UsageError(violation.message)
        }
        guard let spec = CommandTable.specs[name] else {
            throw UsageError("Unknown command: \(name)", "   Run 'swift run api-explorer help' for usage")
        }
        let arguments = Array(options.positional.dropFirst())
        guard spec.arity.contains(arguments.count) else { throw spec.usage }
        return try (spec.make(arguments, options), options)
    }

    private static func asksForHelp(_ arguments: [String]) -> Bool {
        arguments.prefix { $0 != "--" }.contains { ["-h", "--help"].contains($0) }
    }

    static func execute(_ command: Command, _ options: Options) async -> Bool {
        let settings = options.settings
        switch command {
        case .help: print(Reference.help)
        case .list: print(Reference.endpoints)
        case .auth: Accounts.status(settings)
        case .accounts: await Accounts.slots(settings)
        case .brandAccounts: await Accounts.brands(settings)
        case let .browse(id, params): return await Commands.browse(id, params: params, settings: settings)
        case let .action(endpoint, body): return await Self.request(endpoint, body, wire: false, options)
        case let .wire(endpoint, body): return await Self.request(endpoint, body, wire: true, options)
        case .discoverHelp: print(Discovery.help())
        case let .discover(endpoint, body): return await Discovery.run(Self.discovery(endpoint, body, options), settings: settings)
        case let .askAudit(videoID):
            if settings.output != nil {
                print("⚠️ --output is ignored by ask-video-audit; the audit never saves raw payloads")
            }
            await AskAudit.run(videoID, settings: settings)
        case let .askParity(videoID, extra): await AskParity.run(videoID, settings: settings, unsupportedOptions: extra)
        case let .askLive(videoID): await AskLive.summaries(videoID, chats: options.freshChats, followUp: options.followUp, verbose: settings.verbose)
        case let .askFreeText(videoID): return await Self.freeText(videoID, options)
        case let .searchAudit(query):
            if settings.output != nil {
                print("⚠️ --output is ignored by search-audit; use 'action search' to save raw JSON")
            }
            await SearchProbe.run(query, settings: settings)
        case let .continuation(token, endpoint): return await Commands.continuation(token, endpoint: endpoint, settings: settings)
        case let .audioProbe(videoID, source): return await AudioProbe.run(videoID, source: source, settings: settings)
        case let .playReportProbe(videoID, send): return await AudioProbe.playReport(videoID, settings: settings, send: send)
        case let .queueProbe(videoID, playlistID): return await Queue.probe(videoID: videoID, playlistID: playlistID, settings: settings)
        case let .analyzeFile(path): return Commands.analyzeFile(path)
        case let .ytcfg(page): await SessionProbe.ytcfg(page, settings: settings)
        case let .signinProbe(brand, authUser, next): await SessionProbe.signin(brand: brand, authUser: authUser, next: next, settings: settings)
        case let .signinProbeReal(next): await SessionProbe.signinReal(next: next, settings: settings)
        }
        return true
    }

    private static func request(_ endpoint: String, _ inline: String?, wire: Bool, _ options: Options) async -> Bool {
        do {
            let endpoint = try InnerTube.endpointPath(endpoint)
            if Commands.privateBodyEndpoints.contains(endpoint), !wire || options.bodyFile == nil {
                print(wire ? "❌ \(endpoint) requires --body-file <chmod-600-path|->" : "❌ \(endpoint) must use wire-action, not action")
                print(wire ? "   Opaque panel/conversation values must not be placed in argv or shell history."
                    : "   Sensitive panel responses are always summarized with raw values hidden.")
                return false
            }
            let body = try PrivateFile.requestBody(inline: inline, file: options.bodyFile)
            if wire || endpoint == "next" {
                return await Commands.wire(endpoint, body: body, settings: options.settings)
            }
            return await Commands.action(endpoint, body: body, settings: options.settings)
        } catch {
            print("❌ \(error.localizedDescription)")
            return false
        }
    }

    private static func discovery(_ endpoint: String, _ body: String?, _ options: Options) -> DiscoveryRun {
        let auth: DiscoveryRun.MobileAuth = options.tokenFile.map { .token(path: $0) } ?? (options.mobileCookieOnly ? .cookieOnly : .web)
        let mobile = options.mobile.map { DiscoveryRun.Mobile(kind: $0, webKey: options.mobileWebKey, auth: auth) }
        return DiscoveryRun(
            endpoint: endpoint, inlineBody: body, bodyFile: options.bodyFile, follow: options.follow, limit: options.limit ?? 40, mobile: mobile
        )
    }

    private static func freeText(_ videoID: String, _ options: Options) async -> Bool {
        guard let promptFile = options.promptFile else { return false }
        do {
            try await AskFreeText.run(videoID, prompt: PrivateFile.prompt(promptFile))
            return true
        } catch {
            print("❌ Could not load the private prompt: \(error.localizedDescription)")
            return false
        }
    }
}
