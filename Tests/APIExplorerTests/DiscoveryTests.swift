import Foundation
import Testing
@testable import APIExplorer

@Suite("Read-only API discovery")
struct DiscoveryTests {
    private func audit(_ endpoint: String, _ body: [String: JSON], _ response: JSON) throws -> DiscoveryAudit {
        try DiscoveryAudit(response: response, request: DiscoveryRequest(endpoint: endpoint, body: body))
    }

    private func audit(_ response: JSON) throws -> DiscoveryAudit {
        try self.audit("browse", ["browseId": "FEmusic_home"], response)
    }

    private func expectHidden(_ audit: DiscoveryAudit, _ values: String...) {
        let report = audit.rendered(verbose: true)
        for value in values {
            #expect(!report.contains(value))
        }
    }

    private func privateDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return directory
    }

    @Test("Play report probes send account headers only to YouTube stats over HTTPS")
    func playReportURLs() {
        #expect(AudioProbe.acceptsReportURL(URL(string: "https://s.youtube.com/api/stats/playback")))
        #expect(!AudioProbe.acceptsReportURL(URL(string: "http://s.youtube.com/api/stats/playback")))
        #expect(!AudioProbe.acceptsReportURL(URL(string: "https://example.org/api/stats/playback")))
        #expect(!AudioProbe.acceptsReportURL(nil))
    }

    @Test("Mobile profiles keep version, device identity, and authentication headers consistent")
    func mobileProfiles() {
        let ios = MobileProfile(.ios, version: "9.07.1")
        let context = ios.context(language: "tr")
        #expect(context["clientName"].string == "IOS_MUSIC" && context["clientVersion"].string == "9.07.1" && context["hl"].string == "tr")
        #expect(context["platform"].string == "MOBILE" && !context["browserName"].exists && ios.userAgent.contains("/9.07.1 ") && MobileProfile(.ios).version == "9.06.4")
        let android = MobileProfile(.android, version: "7.21.50")
        let androidContext = android.context(language: "en")
        #expect(androidContext["osName"].string == "Android" && androidContext["androidSdkVersion"].int == 33 && !androidContext["deviceModel"].exists)
        let web = ["Cookie": "test-cookie", "Authorization": "SAPISIDHASH mock-proof", "X-Goog-AuthUser": "1", "Origin": "https://music.youtube.com"]
        var headers = web
        android.apply(to: &headers, auth: .web, cookieHeader: nil)
        #expect(headers["Authorization"] == "SAPISIDHASH mock-proof" && headers["Origin"] != nil && headers["X-Youtube-Client-Name"] == "21")
        #expect(headers["X-Youtube-Client-Version"] == "7.21.50" && headers["User-Agent"]?.contains("Android 13;") == true)
        android.apply(to: &headers, auth: .cookieOnly, cookieHeader: "test-cookie")
        #expect(headers["Authorization"] == nil && headers["Cookie"] == "test-cookie" && headers["Origin"] != nil)
        android.apply(to: &headers, auth: .bearer("mock-access-token"), cookieHeader: nil)
        #expect(headers["Authorization"] == "Bearer mock-access-token")
        #expect(["Cookie", "X-Goog-AuthUser", "Origin"].allSatisfy { headers[$0] == nil })
        for (kind, auth) in MobileProfile.Kind.allCases.flatMap({ kind in [(kind, MobileProfile.Auth.web), (kind, .cookieOnly)] }) {
            var guest = web.filter { $0.key != "Cookie" && $0.key != "Authorization" }
            MobileProfile(kind).apply(to: &guest, auth: auth, cookieHeader: nil)
            #expect(Set(guest.keys) == ["User-Agent", "X-Youtube-Client-Name", "X-Youtube-Client-Version"])
        }
    }

    @Test("Private token files must be owner-only regular files with a raw token")
    func mobileTokenFile() throws {
        let directory = try self.privateDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("access-token")
        #expect(FileManager.default.createFile(atPath: file.path, contents: Data("mock-access-token\n".utf8), attributes: [.posixPermissions: 0o600]))
        #expect(try PrivateFile.accessToken(file.path) == "mock-access-token")
        let link = directory.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(throws: (any Error).self) { try PrivateFile.accessToken(link.path) }
        #expect(throws: (any Error).self) { try PrivateFile.accessToken("-") }
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        #expect(throws: (any Error).self) { try PrivateFile.accessToken(file.path) }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        for invalid in ["", "Bearer mock-token", "mock-token\r\nCookie: test-cookie", String(repeating: "x", count: 8193)] {
            try Data(invalid.utf8).write(to: file)
            #expect(throws: (any Error).self) { try PrivateFile.accessToken(file.path) }
        }
        #expect(throws: (any Error).self) { try PrivateFile.requestBody(inline: "{}", file: file.path) }
        #expect(throws: (any Error).self) { try PrivateFile.requestBody(inline: "[]", file: nil) }
        #expect(try PrivateFile.requestBody(inline: #"{"browseId":"FEmusic_home"}"#, file: nil) == ["browseId": "FEmusic_home"])
    }

    @Test("Invalid token files get a separate redacted diagnostic and inputs are never overwritten", arguments: [false, true])
    func discoveryFiles(mobileInput: Bool) async throws {
        let directory = try self.privateDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("private-input")
        let original = Data((mobileInput ? "Bearer mock-token" : #"{"params":"mock-private-params"}"#).utf8)
        #expect(FileManager.default.createFile(atPath: file.path, contents: original, attributes: [.posixPermissions: 0o600]))
        let run = { (path: String, output: String) in
            let mobile = mobileInput ? DiscoveryRun.Mobile(kind: .ios, auth: .token(path: path)) : nil
            let discovery = DiscoveryRun(endpoint: "browse", inlineBody: mobileInput ? "{}" : nil, bodyFile: mobileInput ? nil : path, mobile: mobile)
            return await Discovery.run(discovery, settings: Settings(guest: true, output: output))
        }
        if mobileInput {
            let report = directory.appendingPathComponent("report.txt")
            let body = DiscoveryRun(endpoint: "browse", inlineBody: #"{"browseId":"FEmusic_home"}"#, mobile: .init(kind: .ios, auth: .token(path: file.path)))
            #expect(await !Discovery.run(body, settings: Settings(guest: true, output: report.path)))
            let output = try String(contentsOf: report, encoding: .utf8)
            #expect(output.contains("Invalid mobile access-token file") && !output.contains("Unsupported discovery request"))
            #expect(!output.contains("mock-token") && !output.contains(file.path))
        }
        for alias in try self.aliases(of: file) {
            #expect(await !run(file.path, alias))
            #expect(try Data(contentsOf: file) == original)
        }
        let missing = directory.appendingPathComponent("missing").path
        #expect(await !run(missing, missing))
        #expect(!FileManager.default.fileExists(atPath: missing))
    }

    @Test("Discovery protects cookie archives and redirected stdin aliases")
    func implicitAliases() throws {
        let directory = try self.privateDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("cookies.dat")
        #expect(FileManager.default.createFile(atPath: file.path, contents: Data("test-cookie".utf8), attributes: [.posixPermissions: 0o600]))
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        let stdin = input.fileDescriptor
        for alias in try self.aliases(of: file) {
            #expect(Discovery.outputOverwritesInput(alias, bodyFile: nil, tokenFile: nil, cookieFile: file, standardInput: stdin))
            #expect(Discovery.outputOverwritesInput(alias, bodyFile: "-", tokenFile: nil, cookieFile: nil, standardInput: stdin))
        }
        let report = directory.appendingPathComponent("report.txt").path
        #expect(!Discovery.outputOverwritesInput(report, bodyFile: "-", tokenFile: nil, cookieFile: file, standardInput: stdin))
        let pipe = Pipe()
        #expect(!Discovery.outputOverwritesInput(file.path, bodyFile: "-", tokenFile: nil, cookieFile: nil, standardInput: pipe.fileHandleForReading.fileDescriptor))
    }

    @Test("Request validation rejects mutations, forms, and coerced scalars")
    func requestValidation() {
        typealias Request = (String, [String: JSON])
        let mutations: [Request] = [
            ("feedback", ["videoId": "test-video"]), ("playlist/create", ["videoId": "test-video"]), ("get_answer", ["videoId": "test-video"]),
            ("browse", ["browseId": ["formData": "mock-token"]]), ("next", ["params": "mock-token"]),
        ]
        let homeForm: [String: JSON] = ["selectedValues": ["mock-token"]]
        let forms: [[String: JSON]] = [
            ["selectedValues": ["mock-token"]],
            ["selectedValues": ["JP", "US"]],
            ["selectedValues": ["JP"], "impressionValues": ["mock-token"]],
            ["selectedValues": []],
        ]
        let formRequests: [Request] = [("browse", ["browseId": "FEmusic_home", "formData": .object(homeForm)])]
            + forms.map { form -> Request in ("browse", ["browseId": "FEmusic_charts", "formData": .object(form)]) }
        let indexes: [JSON] = [true, false, .number(1.5), -1, 100_001]
        let indexRequests: [Request] = indexes.map { index -> Request in ("next", ["videoId": "test-video", "index": index]) }
        let flagRequests: [Request] = [JSON.number(1), .number(0)].flatMap { flag -> [Request] in
            [("next", ["videoId": "v", "isAudioOnly": flag]), ("next", ["videoId": "v", "enablePersistentPlaylistPanel": flag])]
        }
        let rejected = mutations + formRequests + indexRequests + flagRequests
        for (endpoint, body) in rejected {
            #expect(throws: DiscoveryError.unsupportedRequest) { try DiscoveryRequest(endpoint: endpoint, body: body) }
        }
        #expect(throws: Never.self) { try DiscoveryRequest(endpoint: "browse", body: ["browseId": "FEmusic_charts", "formData": ["selectedValues": ["JP"]]]) }
        #expect(throws: Never.self) {
            try DiscoveryRequest(endpoint: "next", body: ["videoId": "v", "index": 100_000, "isAudioOnly": true, "enablePersistentPlaylistPanel": false])
        }
    }

    @Test("Session flags, errors, shelves, credits, and speed dial expose counts without values")
    func countsAndRedaction() throws {
        let params = { (values: [JSON]) -> JSON in ["responseContext": ["serviceTrackingParams": [["params": .array(values.map { ["key": "logged_in", "value": $0] })]]]] }
        #expect(try self.audit(params(["0"])).session == .guest && self.audit(params(["1"])).session == .signedIn)
        for values: [JSON] in [["0", "1"], ["private-value"], ["1", "false"], [], ["1", 1], ["1", true], ["1", .null]] {
            #expect(try self.audit(params(values)).session == .unknown)
        }
        try self.expectHidden(self.audit(["responseContext": ["serviceTrackingParams": [["params": [["key": "account", "value": "private-account"]]]]]]), "private-account")
        let header: JSON = ["musicCarouselShelfBasicHeaderRenderer": ["title": ["runs": [["text": "Listen again"]]]]]
        let error: JSON = ["status": "INVALID_ARGUMENT", "message": "Request contains an invalid argument."]
        let shelf = try self.audit(["error": error, "contents": ["musicCarouselShelfRenderer": ["shelfId": "private-shelf-id", "contents": [["title": "Private item"]], "header": header]]])
        #expect(shelf.apiErrorSummary == "INVALID_ARGUMENT; invalid argument" && shelf.homeShelves == ["label=Listen again; items=1"])
        self.expectHidden(shelf, "private-shelf-id", "Private item")
        #expect(try self.audit(["error": ["status": "private-status", "message": "mock-token"]]).apiErrorSummary == "unrecognized status; message hidden")
        let watch: JSON = ["innertubeCommand": ["watchEndpoint": ["videoId": "test-video", "playlistId": "test-radio", "params": "mock-play"]]]
        let feedback: JSON = ["innertubeCommand": ["feedbackEndpoint": ["feedbackToken": "mock-feedback"]]]
        let browse: JSON = ["innertubeCommand": ["browseEndpoint": ["browseId": "VLtest-playlist", "params": "mock-browse"]]]
        let items: JSON = [["title": "Private song", "startPlaybackCommand": ["serialCommand": ["commands": [watch, feedback]]]], ["title": "Private playlist", "navigationCommand": browse], ["isShortcut": true]]
        let model: JSON = ["musicSpeedDialShelfModel": ["data": ["items": items]]]
        let dial = try self.audit(["contents": ["itemSectionRenderer": ["contents": [["elementRenderer": ["newElement": ["type": ["componentType": ["model": model]]]]]]]]])
        #expect(dial.renderers["musicSpeedDialShelfModel"] == 1 && dial.speedDialItemCount == 3 && dial.speedDialShortcutCount == 1)
        #expect(dial.navigation.count == 2 && dial.observedCommands["feedbackEndpoint"] == 1)
        let play = try #require(dial.navigation.first { $0.request.endpoint == "next" })
        #expect(play.request.body["params"] == "mock-play" && play.request.body["playlistId"] == "test-radio")
        #expect(dial.rendered().contains("Speed dial models: 1; items: 3; shortcuts: 1"))
        self.expectHidden(dial, "Private", "test-video", "test-radio", "test-playlist", "mock-")
        let empty = try self.audit(["contents": ["musicSpeedDialShelfModel": ["data": [:]], "musicGridItemCarouselModel": ["data": ["title": "Speed dial", "items": [["title": "Private"]]]]]])
        #expect(empty.renderers["musicGridItemCarouselModel"] == 1 && empty.speedDialItemCount == 0)
        let performed: JSON = ["dismissableDialogContentSectionRenderer": ["title": ["simpleText": "Performed by"], "subtitle": ["runs": [["text": "Test performer"]]]]]
        let credits = try self.audit("browse", ["browseId": "MPTC-test"], ["contents": [performed, ["dismissableDialogContentSectionRenderer": ["title": ["simpleText": "Written by"]]]]])
        #expect(credits.creditSectionCount == 2 && credits.populatedCreditSectionCount == 1)
        self.expectHidden(credits, "Test performer")
    }

    @Test("Chart choices are extracted only from chart responses")
    func chartChoices() throws {
        let choices: [JSON] = [["opaqueToken": "JP", "selected": true], ["opaqueToken": "US"], ["opaqueToken": "JP"], ["opaqueToken": "mock-token"]]
        let response: JSON = ["frameworkUpdates": ["entityBatchUpdate": ["mutations": .array(choices.map { ["payload": ["musicFormBooleanChoice": $0]] })]]]
        let chart = try self.audit("browse", ["browseId": "FEmusic_charts"], response)
        #expect(chart.chartCountryCount == 2 && chart.navigation.count == 2 && chart.selectedChartCountries == ["JP"])
        #expect(chart.navigation.first?.request.body["formData"] == ["selectedValues": ["JP"]])
        #expect(try self.audit(response).navigation.isEmpty)
        self.expectHidden(chart, "mock-token")
    }

    @Test("Navigation preserves issued parameters in priority order without printing them")
    func navigation() throws {
        let commands: JSON = [["getTranscriptEndpoint": ["params": "mock-transcript"]], ["feedbackEndpoint": ["feedbackToken": "mock-feedback"]], ["browseEndpoint": ["browseId": "FEmusic_home"]]]
        let transcript = try self.audit("next", ["videoId": "test-video"], ["serviceEndpoint": ["commandExecutorCommand": ["commands": commands]]])
        #expect(transcript.navigation.map(\.request.endpoint) == ["get_transcript"])
        self.expectHidden(transcript, "mock-")
        let credits: JSON = ["clickTrackingParams": "mock-tracking", "browseEndpoint": ["browseId": "MPTC-private-id", "params": "mock-credits"]]
        let items: JSON = [
            ["chipCloudChipRenderer": ["text": ["runs": [["text": "Albums"]]], "navigationEndpoint": ["searchEndpoint": ["query": "private-query", "params": "mock-filter"]]]],
            ["chipCloudChipRenderer": ["text": ["simpleText": "Focus"], "navigationEndpoint": ["browseSectionListReloadEndpoint": ["browseId": "FEmusic_home", "params": "mock-focus"]]]],
            ["tabRenderer": ["title": "Related", "endpoint": ["browseEndpoint": ["browseId": "MPTR-private-id"]]]],
            ["menuNavigationItemRenderer": ["text": ["runs": [["text": "Song credits"]]], "navigationEndpoint": credits]],
        ]
        let audit = try self.audit("next", ["videoId": "test-video"], ["contents": ["musicQueueRenderer": ["items": items]]])
        #expect(audit.navigation.map(\.request.endpoint) == ["browse", "browse", "search", "browse"])
        #expect(audit.navigation[0].label == "Song credits" && audit.navigation[0].request.body["params"] == "mock-credits")
        #expect(audit.navigation[1].request.body["browseId"] == "MPTR-private-id" && audit.navigation[3].request.body["params"] == "mock-focus")
        #expect(audit.navigation[2].request.body["query"] == "private-query" && audit.rendered().contains("MPTC…"))
        self.expectHidden(audit, "private-id", "mock-", "private-query")
        let endpoint = { (params: String) -> JSON in ["browseEndpoint": ["browseId": "FEmusic_home", "params": .string(params)]] }
        let duplicates = try self.audit(["contents": [endpoint("mock-first"), endpoint("mock-first"), endpoint("mock-second")]])
        #expect(duplicates.navigation.map(\.request.body["params"]) == ["mock-first", "mock-second"])
    }

    @Test("Continuations and queue filters retain next's context", arguments: ["nextContinuationData", "nextRadioContinuationData", "reloadContinuationData"])
    func nextContext(key: String) throws {
        let body: [String: JSON] = ["videoId": "test-video", "playlistId": "test-playlist", "isAudioOnly": true, "enablePersistentPlaylistPanel": true]
        let continuation = try #require(self.audit("next", body, ["continuations": [[key: ["continuation": "mock-continuation"]]]]).navigation.first?.request)
        #expect(continuation.endpoint == "next" && continuation.body == body.merging(["continuation": "mock-continuation"]) { $1 })
        let watch: JSON = ["watchPlaylistEndpoint": ["playlistId": "test-radio", "params": "mock-filter"]]
        let chips = try self.audit("next", body, ["chipCloudChipRenderer": ["text": ["simpleText": "Popular"], "isSelected": true, "navigationEndpoint": watch]])
        let filter = try #require(chips.navigation.first?.request)
        #expect(filter.body == ["playlistId": "test-radio", "params": "mock-filter", "isAudioOnly": true, "enablePersistentPlaylistPanel": true])
        #expect(chips.selectedChips == ["Popular"])
    }
}

extension DiscoveryTests {
    @Test("Library chips and sort menus expose only their browse reads")
    func libraryCommands() throws {
        let commands: JSON = [
            ["browseEndpoint": ["browseId": "FEmusic_library_corpus_track_artists", "params": "mock-filter"]],
            ["musicLibraryPersistLaunchNavigationCommand": ["command": ["browseEndpoint": ["browseId": "private-persisted-route"]]]],
            ["browseEndpoint": ["browseId": "FEmusic_home", "formData": ["selectedValues": ["mock-selection"]]]], ["feedbackEndpoint": ["feedbackTokens": ["mock-feedback"]]],
        ]
        let deselect: JSON = ["commandExecutorCommand": ["commands": [["browseEndpoint": ["browseId": "FEmusic_library_landing"]]]]]
        let chipRenderer: JSON = ["text": ["runs": [["text": "Artists"]]], "navigationEndpoint": ["commandExecutorCommand": ["commands": commands]], "onDeselectedCommand": deselect]
        let chip = try self.audit("browse", ["browseId": "FEmusic_library_landing"], ["contents": ["chipCloudChipRenderer": chipRenderer]])
        let entry = try #require(chip.navigation.first)
        #expect(chip.navigation.count == 1 && entry.label == "Artists" && entry.source == "chipCloudChipRenderer")
        #expect(entry.request.body == ["browseId": "FEmusic_library_corpus_track_artists", "params": "mock-filter"])
        self.expectHidden(chip, "mock-filter", "private-persisted-route", "mock-selection", "mock-feedback")
        let reload: JSON = ["browseSectionListReloadEndpoint": ["continuation": ["reloadContinuationData": ["continuation": "mock-sort-page"]]]]
        let mutate: JSON = ["musicCheckboxFormItemMutatedCommand": ["formItemEntityKey": "mock-choice", "newCheckedState": true]]
        let option: JSON = ["musicMultiSelectMenuItemRenderer": ["title": ["runs": [["text": "A to Z"]]], "selectedCommand": ["commandExecutorCommand": ["commands": [reload, mutate]]]]]
        let body: [String: JSON] = ["browseId": "FEmusic_library_landing", "params": "mock-filter", "continuation": "mock-old-page"]
        let button: JSON = ["title": ["runs": [["text": "Recently played"]]], "menu": ["musicMultiSelectMenuRenderer": ["options": [option]]]]
        let sort = try self.audit("browse", body, ["contents": ["musicSortFilterButtonRenderer": button]])
        let read = try #require(sort.navigation.first)
        #expect(sort.navigation.count == 1 && read.label == "A to Z" && read.source == "musicMultiSelectMenuItemRenderer")
        #expect(read.request.body == body.merging(["continuation": "mock-sort-page"]) { $1 } && sort.sortMenuTitles == ["Recently played"])
        self.expectHidden(sort, "mock-sort-page", "mock-choice")
    }

    @Test("Side-effect commands, deselects, and taste-profile buttons are inspected but never replayable")
    func sideEffects() throws {
        let endpoint: JSON = ["browseEndpoint": ["browseId": "FEmusic_home"]]
        let form: JSON = ["browseEndpoint": ["browseId": "FEmusic_home", "formData": ["selectedValues": ["mock-token"]]]]
        let audit = try self.audit("browse", ["browseId": "FEmusic_radio_builder"], ["serviceEndpoint": endpoint, "commandExecutorCommand": ["commands": [endpoint]], "submitEndpoint": endpoint, "formData": endpoint, "navigationEndpoint": form])
        #expect(audit.navigation.isEmpty && audit.observedCommands["browseEndpoint"] == 5)
        self.expectHidden(audit, "mock-token")
        let accept: JSON = ["buttonRenderer": ["navigationEndpoint": ["browseEndpoint": ["browseId": "FEmusic_home", "params": "mock-submit"]]]]
        let taste = try self.audit("browse", ["browseId": "FEmusic_tastebuilder"], ["contents": ["tastebuilderRenderer": ["acceptButton": accept, "contents": [["tastebuilderItemRenderer": ["selectionFormValue": "mock-selection"]]]]]])
        #expect(taste.navigation.isEmpty && taste.observedCommands["browseEndpoint"] == 1)
        let chip: JSON = ["text": ["simpleText": "Focus"], "navigationEndpoint": ["browseEndpoint": ["browseId": "FEmusic_home", "params": "mock-focus"]], "onDeselectedCommand": ["browseEndpoint": ["browseId": "FEmusic_home", "params": "mock-reset"]]]
        #expect(try self.audit(["chipCloudChipRenderer": chip]).navigation.map(\.request.body["params"]) == ["mock-focus"])
    }

    @Test("Only known UI labels, schema names, and public browse routes appear in a report")
    func reportRedaction() throws {
        let audit = try self.audit("browse", ["browseId": "UC-private-account"], [
            "responseContext": ["visitorData": "mock-visitor", "mainAppWebResponseContext": ["loggedOut": false]],
            "error": ["message": "private-error", "code": 400],
            "contents": ["musicShelfRenderer": [
                "title": ["runs": [["text": "Private playlist title"]]], "accountId": "private-account", "mock-key-123": "mock-token",
                "privateaccount": ["privatetoken": "mock-token"], "privateRenderer": ["privateCommand": ["privateEndpoint": [:]]],
                "musicPrivateModel": ["browseEndpoint": ["browseId": "FEmusic_private_account"]], "pageType": "MUSIC_PRIVATE_ACCOUNT",
                "accessToken": "mock-access", "text": "\u{001B}[31mPrivate text", "browseEndpoint": ["browseId": "UC-private-account"],
            ]],
        ])
        let report = audit.rendered(verbose: true)
        #expect(audit.session == .signedIn && audit.hasAPIError && report.contains("musicShelfRenderer") && report.contains("<key>") && report.contains("UC…"))
        self.expectHidden(audit, "private-account", "privateaccount", "privatetoken", "privateRenderer", "privateCommand", "privateEndpoint", "private_account", "Private", "MUSIC_PRIVATE_ACCOUNT", "private-error", "mock-", "\u{001B}")
        for id in ["FEmusic_private_account", "FEmusic_privatetoken", "FEprivate_destination", "privateaccount", "FEmusic_home", "FEwhat_to_watch", "FElearning_destination"] {
            let isPublic = Discovery.publicBrowseIDs.contains(id)
            let route = try self.audit("browse", ["browseId": .string(id)], ["navigationEndpoint": ["browseEndpoint": ["browseId": .string(id)]]])
            #expect(route.rendered(verbose: true).contains(id) == isPublic && route.navigation.first?.request.summary.contains(id) == isPublic)
        }
        let titles = try self.audit(["contents": [
            "musicCarouselShelfBasicHeaderRenderer": ["title": ["simpleText": "Listen again"], "contents": [["musicTwoRowItemRenderer": [
                "title": ["runs": [["text": "Focus"]]], "navigationEndpoint": ["browseEndpoint": ["browseId": "VLtest-playlist"]],
            ]]]],
            "musicResponsiveListItemRenderer": ["text": "Popular", "navigationEndpoint": ["watchEndpoint": ["videoId": "test-video"]]],
            "musicSpeedDialShelfModel": ["data": ["items": [["title": "Chill", "navigationCommand": ["browseEndpoint": ["browseId": "UCtest-artist"]]]]]],
        ]])
        #expect(titles.labels == ["Listen again": 1] && titles.navigation.count == 3 && titles.navigation.allSatisfy { $0.label == nil })
        self.expectHidden(titles, "Focus", "Popular", "Chill")
    }

    @Test("Content envelopes, continuation commands, and traversal limits are reported honestly")
    func contentAndLimits() throws {
        let empty = try self.audit("browse", ["browseId": "FEmusic_listening_review"], ["responseContext": [:], "trackingParams": "mock-tracking"])
        #expect(!empty.hasContent && empty.session == .unknown && empty.navigation.isEmpty && empty.rendered().contains("no content envelope"))
        let body: [String: JSON] = ["query": "test-query", "continuation": "mock-page"]
        let commands = try self.audit("search", body, ["onResponseReceivedCommands": [["appendContinuationItemsAction": ["continuationItems": [
            ["musicResponsiveListItemRenderer": ["title": "Private result", "navigationEndpoint": ["watchEndpoint": ["videoId": "test-video"]]]],
        ]]]]])
        #expect(commands.hasContent && commands.renderers["musicResponsiveListItemRenderer"] == 1 && commands.navigation.count == 1)
        #expect(commands.rendered().contains("content envelope present") && commands.rendered(verbose: true).contains("onResponseReceivedCommands"))
        self.expectHidden(commands, "Private result", "mock-page")
        #expect(try !self.audit("search", body, ["onResponseReceivedCommands": []]).hasContent)
        let deep = (0 ..< 90).reduce(["browseEndpoint": ["browseId": "FEmusic_charts"]] as JSON) { nested, _ in ["nested": nested] }
        let limited = try self.audit(deep)
        #expect(limited.truncated && limited.navigation.isEmpty)
    }

    private func aliases(of file: URL) throws -> [String] {
        let directory = file.deletingLastPathComponent()
        let (link, directoryLink, hardLink) = (directory.appendingPathComponent("link"), directory.appendingPathComponent("dir-link"), directory.appendingPathComponent("hard"))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        try FileManager.default.createSymbolicLink(at: directoryLink, withDestinationURL: directory)
        try FileManager.default.linkItem(at: file, to: hardLink)
        let relative = String(repeating: "../", count: FileManager.default.currentDirectoryPath.split(separator: "/").count) + file.path.dropFirst()
        return [file.path, directory.path + "/./" + file.lastPathComponent, relative, link.path, directoryLink.appendingPathComponent(file.lastPathComponent).path, hardLink.path]
    }
}
