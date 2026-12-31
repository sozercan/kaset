import Foundation

enum Flag: Sendable {
    case toggle(@Sendable (inout Options) throws(UsageError) -> Void)
    case value(missing: String, dash: Bool = false, @Sendable (inout Options, String) throws(UsageError) -> Void)

    func apply(_ value: String?, _ options: inout Options) throws(UsageError) -> Int {
        switch self {
        case let .toggle(apply):
            try apply(&options)
            return 0
        case let .value(missing, dash, apply):
            guard let value, value == "-" ? dash : !value.hasPrefix("-") else { throw UsageError(missing) }
            try apply(&options, value)
            return 1
        }
    }

    static func integer(_ message: String, in range: ClosedRange<Int>, _ apply: @escaping @Sendable (inout Options, Int) -> Bool) -> Flag {
        .value(missing: message) { options, value throws(UsageError) in
            guard let number = Int(value), range.contains(number), apply(&options, number) else { throw UsageError(message) }
        }
    }

    static func mobile(_ kind: MobileProfile.Kind) -> Flag {
        .toggle { options throws(UsageError) in
            guard options.mobile == nil else { throw UsageError("Select only one mobile client profile") }
            options.mobile = kind
        }
    }

    static func isClientVersion(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 64
            && value.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0.utf8.allSatisfy { (48 ... 57).contains($0) } }
    }

    static let table: [String: Flag] = {
        let entries: [([String], Flag)] = [
            (["-v", "--verbose"], .toggle { $0.settings.verbose = true }),
            (["--youtube", "--yt"], .toggle { $0.settings.target = .youtube }),
            (["--ios-music"], .mobile(.ios)),
            (["--android-music"], .mobile(.android)),
            (["--mobile-web-key"], .toggle { $0.mobileWebKey = true }),
            (["--mobile-cookie-only"], .toggle { $0.mobileCookieOnly = true }),
            (["--mobile-token-file"], .value(missing: "--mobile-token-file requires a private regular file path") { $0.tokenFile = $1 }),
            (["--no-auth", "--guest"], .toggle { $0.settings.guest = true }),
            (["--confirm-live-ai"], .toggle { $0.confirmLive = true }),
            (["--confirm-history-write"], .toggle { $0.confirmHistoryWrite = true }),
            (["--follow-up"], .toggle { $0.followUp = true }),
            (["--follow"], .integer("--follow requires a nonnegative entry index, at most 5 times", in: 0 ... Int.max) { options, index in
                options.follow.append(index)
                return options.follow.count <= 5
            }),
            (["--limit"], .integer("--limit requires an integer between 1 and 500", in: 1 ... 500) { $0.limit = $1
                return true
            }),
            (["-o"], .value(missing: "-o requires a path", dash: true) { $0.settings.output = $1 }),
            (["--output"], .value(missing: "--output requires a path", dash: true) { $0.settings.output = $1 }),
            (["--body-file"], .value(missing: "--body-file requires a path or -", dash: true) { $0.bodyFile = $1 }),
            (["--prompt-file"], .value(missing: "--prompt-file requires a path or -", dash: true) { $0.promptFile = $1 }),
            (["--authuser"], .integer("--authuser requires a nonnegative integer", in: 0 ... Int.max) { $0.settings.authUser = $1
                return true
            }),
            (["--brand"], .value(missing: "--brand requires an account ID") { $0.settings.brand = $1 }),
            (["--hl"], .value(missing: "--hl requires a language code") { options, value throws(UsageError) in
                let code = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !code.isEmpty, !code.hasPrefix("-") else { throw UsageError("Invalid --hl value: provide a language code such as en, ko, or zh-CN") }
                options.settings.hl = code
            }),
            (["--client-version"], .value(missing: "--client-version requires a value") { options, value throws(UsageError) in
                let version = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard Self.isClientVersion(version) else { throw UsageError("Invalid --client-version value: provide a version such as 1.20231204.01.00") }
                options.settings.clientVersion = version
            }),
            (["--fresh-chats"], .integer("--fresh-chats requires an integer between 1 and 3", in: 1 ... 3) { $0.freshChats = $1
                return true
            }),
        ]
        return Dictionary(entries.flatMap { names, flag in names.map { ($0, flag) } }) { first, _ in first }
    }()
}

struct CommandSpec: Sendable {
    let arity: ClosedRange<Int>
    let usage: UsageError
    let make: @Sendable ([String], Options) throws(UsageError) -> Command

    init(_ arity: ClosedRange<Int>, _ usage: UsageError, make: @escaping @Sendable ([String], Options) throws(UsageError) -> Command) {
        self.arity = arity
        self.usage = usage
        self.make = make
    }

    init(_ arity: ClosedRange<Int>, _ usage: UsageError, command: @escaping @Sendable ([String]) -> Command) {
        self.init(arity, usage) { arguments, _ in command(arguments) }
    }

    static func fixed(_ command: Command) -> CommandSpec {
        CommandSpec(0 ... Int.max, UsageError(""), make: { _, _ in command })
    }
}

struct ValidationRule: Sendable {
    let message: String
    let violated: @Sendable (String, Options) -> Bool
}

enum CommandTable {
    static let rules = [
        ValidationRule(message: "--prompt-file is supported only by ask-video-free-text-test") { $1.promptFile != nil && $0 != "ask-video-free-text-test" },
        ValidationRule(message: "--follow and --limit are supported only by discover") { $0 != "discover" && (!$1.follow.isEmpty || $1.limit != nil) },
        ValidationRule(message: "Mobile profiles are supported only by discover and cannot be combined with --youtube") {
            $1.mobile != nil && ($0 != "discover" || $1.settings.target == .youtube)
        },
        ValidationRule(message: "--mobile-web-key and --mobile-cookie-only require a discover mobile profile") {
            ($1.mobileWebKey || $1.mobileCookieOnly) && $1.mobile == nil
        },
        ValidationRule(message: "--mobile-token-file requires mobile discover and cannot mix with guest, cookie-only, or web account selection") {
            $1.tokenFile != nil && ($0 != "discover" || $1.mobile == nil || $1.settings.guest || $1.mobileCookieOnly || !$1.settings.usesDefaultAccount)
        },
    ]

    static let specs: [String: CommandSpec] = [
        "help": .fixed(.help), "-h": .fixed(.help), "--help": .fixed(.help), "list": .fixed(.list), "auth": .fixed(.auth),
        "accounts": .fixed(.accounts), "brandaccounts": .fixed(.brandAccounts),
        "browse": CommandSpec(1 ... .max, UsageError("Usage: browse <browseId> [params]")) { .browse(id: $0[0], params: $0.at(1)) },
        "action": CommandSpec(1 ... .max, UsageError("Usage: action <endpoint> [body-json] [--body-file <path|->]")) {
            .action(endpoint: $0[0], body: $0.at(1))
        },
        "wire-action": CommandSpec(1 ... .max, UsageError(
            "Usage: wire-action <endpoint> [body-json] [--body-file <path|->]", "   Safely reports structure without printing raw response values."
        )) { .wire(endpoint: $0[0], body: $0.at(1)) },
        "discover": CommandSpec(1 ... 2, UsageError("Usage: discover <endpoint> [body-json] [--body-file <path|->] [--follow N]")) {
            $0 == ["help"] ? .discoverHelp : .discover(endpoint: $0[0], body: $0.at(1))
        },
        "ask-video-audit": CommandSpec(1 ... .max, UsageError("Usage: ask-video-audit <videoId>")) { .askAudit(videoID: $0[0]) },
        "ask-video-parity": CommandSpec(1 ... .max, UsageError("Usage: ask-video-parity <videoId>"), make: { arguments, options in
            let extra = arguments.count != 1 || options.settings.output != nil || options.bodyFile != nil
                || options.settings.clientVersion != nil || options.followUp || options.freshChats != 1
            return .askParity(videoID: arguments[0], extraArguments: extra)
        }),
        "ask-video-live-test": CommandSpec(1 ... 1, UsageError("Usage: ask-video-live-test <videoId> --confirm-live-ai [--follow-up] [--fresh-chats N]"), make: Self.live),
        "ask-video-free-text-test": CommandSpec(
            1 ... 1, UsageError("Usage: ask-video-free-text-test <videoId> --confirm-live-ai --prompt-file <chmod-600-path|->"), make: Self.freeText
        ),
        "search-audit": CommandSpec(1 ... 1, UsageError("Usage: search-audit <query>", "   Example: search-audit \"ambient electronic mix\"")) {
            .searchAudit(query: $0[0])
        },
        "continuation": CommandSpec(1 ... .max, UsageError(
            "Usage: continuation <token> [endpoint]", "   endpoint: 'browse' (default), 'search' for search, or 'next' for mix queues",
            "   Get the token from a browse response's continuationItemRenderer or", "   from a next response's nextRadioContinuationData.continuation"
        )) { arguments, _ throws(UsageError) in
            let endpoint = arguments.at(1) ?? "browse"
            guard ["browse", "search", "next"].contains(endpoint) else {
                throw UsageError("continuation endpoint must be browse, search, or next")
            }
            return .continuation(token: arguments[0], endpoint: endpoint)
        },
        "audio-probe": CommandSpec(1 ... 1, UsageError("Usage: audio-probe <videoId>")) { .audioProbe(videoID: $0[0], source: .guest) },
        "audio-probe-account": CommandSpec(1 ... 1, UsageError("Usage: audio-probe-account <videoId>")) { arguments, options throws(UsageError) in
            guard options.settings.target == .music, !options.settings.guest else {
                throw UsageError("audio-probe-account requires a signed-in Music session")
            }
            return .audioProbe(videoID: arguments[0], source: .account)
        },
        "play-report-probe": Self.playReport("play-report-probe", send: false),
        "play-report-send": Self.playReport("play-report-send", send: true),
        "queue-probe": CommandSpec(1 ... .max, UsageError(
            "Usage: queue-probe <videoId> [playlistId]", "   playlistId defaults to RDAMVM<videoId>, matching YTMusicClient.getRadioQueue"
        )) { .queueProbe(videoID: $0[0], playlistID: $0.at(1)) },
        "analyze-file": CommandSpec(1 ... .max, UsageError("Usage: analyze-file <path>")) { .analyzeFile(path: $0[0]) },
        "ytcfg": CommandSpec(0 ... .max, UsageError("")) { .ytcfg(page: $0.at(0)) },
        "signin-probe": CommandSpec(1 ... .max, UsageError("Usage: signin-probe <brandId> [authuserIndex] [nextWatchURL]")) { arguments, _ throws(UsageError) in
            guard let authUser = Int(arguments.at(1) ?? "0"), authUser >= 0 else {
                throw UsageError("signin-probe authuserIndex must be a nonnegative integer")
            }
            return .signinProbe(brand: arguments[0], authUser: authUser, next: arguments.at(2))
        },
        "signin-probe-real": CommandSpec(0 ... .max, UsageError("")) { .signinProbeReal(next: $0.at(0)) },
    ]

    private static func playReport(_ name: String, send: Bool) -> CommandSpec {
        CommandSpec(1 ... 1, UsageError("Usage: \(name) <videoId>\(send ? " --confirm-history-write" : "")")) { arguments, options throws(UsageError) in
            guard options.settings.target == .music, !options.settings.guest else {
                throw UsageError("\(name) requires a signed-in Music session")
            }
            guard send == options.confirmHistoryWrite else {
                throw UsageError("--confirm-history-write is required by, and only for, play-report-send", "   That command adds a play to the account's history.")
            }
            return .playReportProbe(videoID: arguments[0], send: send)
        }
    }

    private static func live(_ arguments: [String], _ options: Options) throws(UsageError) -> Command {
        guard options.confirmLive else {
            throw UsageError("ask-video-live-test requires --confirm-live-ai", "   This command sends the server-issued summary suggestion to YouTube.")
        }
        let settings = options.settings
        guard settings.output == nil, options.bodyFile == nil, settings.clientVersion == nil, !settings.guest, settings.usesDefaultAccount else {
            throw UsageError(
                "ask-video-live-test received an unsupported authentication, client, or file option",
                "   Supported options: --confirm-live-ai, --follow-up, --fresh-chats N, --verbose"
            )
        }
        return .askLive(videoID: arguments[0])
    }

    private static func freeText(_ arguments: [String], _ options: Options) throws(UsageError) -> Command {
        guard options.confirmLive else {
            throw UsageError("ask-video-free-text-test requires --confirm-live-ai", "   This command submits one private free-text prompt to YouTube.")
        }
        guard options.promptFile != nil else { throw UsageError("ask-video-free-text-test requires --prompt-file <chmod-600-path|->") }
        let settings = options.settings
        guard settings.output == nil, options.bodyFile == nil, !settings.verbose, settings.clientVersion == nil, !settings.guest,
              settings.usesDefaultAccount, !options.followUp, options.freshChats == 1
        else {
            throw UsageError(
                "ask-video-free-text-test received an unsupported option or account mode",
                "   Supported options: --confirm-live-ai and --prompt-file <chmod-600-path|->"
            )
        }
        return .askFreeText(videoID: arguments[0])
    }
}

extension Array {
    func at(_ index: Int) -> Element? {
        self.indices.contains(index) ? self[index] : nil
    }
}
