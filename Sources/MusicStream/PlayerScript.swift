import Foundation
import JavaScriptCore

actor PlayerScript {
    static let shared = PlayerScript()

    private struct Script {
        let path: String
        var source: String
        var prepared = false
        var expires: ContinuousClock.Instant
    }

    private var script: Script?
    private var loading: Task<Void, Error>?

    private static let solver: String? = {
        guard let url = Bundle.module.url(forResource: "PlayerSolver", withExtension: "js") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }()

    func solve(_ input: StreamURL.Challenge, refreshing: Bool) async throws -> StreamURL.Solution {
        try Task.checkCancellation()
        var script = try await self.current(refreshing: refreshing)
        try Task.checkCancellation()
        let result = try Self.evaluate(source: script.source, prepared: script.prepared, input: input)
        if let prepared = result.prepared {
            script.source = prepared
            script.prepared = true
            self.script = script
        }
        return result.solution
    }

    private func current(refreshing: Bool) async throws -> Script {
        if let script, !refreshing, script.expires > .now {
            return script
        }
        if self.loading == nil {
            self.loading = Task {
                defer { self.loading = nil }
                let html = try await Self.download("/")
                let path = try Self.path(in: html)
                if self.script?.path == path {
                    self.script?.expires = .now + .seconds(3600)
                } else {
                    let source = try await Self.download(path)
                    self.script = Script(path: path, source: source, expires: .now + .seconds(3600))
                }
            }
        }
        try await self.loading?.value
        guard let script else { throw MusicStream.Failure.playerScript }
        return script
    }

    static func path(in html: String) throws -> String {
        guard let match = html.firstMatch(of: #/\/s\/player\/[a-zA-Z0-9_-]+\/(?:[a-zA-Z0-9_-][a-zA-Z0-9_.-]*\/)+base\.js/#) else {
            throw MusicStream.Failure.playerScript
        }
        return String(match.0)
    }

    private static func download(_ path: String) async throws -> String {
        guard let url = URL(string: "https://music.youtube.com" + path) else { throw MusicStream.Failure.playerScript }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.httpShouldHandleCookies = false
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await MusicStream.session.data(for: request)
        guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200,
              data.count <= 6 * 1_048_576, let source = String(data: data, encoding: .utf8)
        else { throw MusicStream.Failure.playerScript }
        return source
    }

    static func evaluate(source: String, prepared: Bool, input: StreamURL.Challenge) throws -> (solution: StreamURL.Solution, prepared: String?) {
        guard let context = JSContext(), let solver else { throw MusicStream.Failure.playerScript }
        context.evaluateScript("globalThis.structuredClone ??= x => JSON.parse(JSON.stringify(x))")
        context.evaluateScript(solver)
        let invoke = context.evaluateScript("""
        (source, prepared, sig, n) => {
            const requests = [];
            if (sig) requests.push({type: "sig", challenges: [sig]});
            if (n) requests.push({type: "n", challenges: [n]});
            const player = prepared ? {type: "preprocessed", preprocessed_player: source}
                                    : {type: "player", player: source, output_preprocessed: true};
            const result = solver.default({...player, requests});
            const take = key => key ? result.responses.shift()?.data?.[key] : null;
            return {sig: take(sig), n: take(n), prepared: result.preprocessed_player};
        }
        """)
        guard let output = invoke?.call(withArguments: [source, prepared, input.signature ?? "", input.n ?? ""]),
              context.exception == nil else { throw MusicStream.Failure.playerScript }
        func string(_ key: String) -> String? {
            guard let value = output.forProperty(key), value.isString else { return nil }
            return value.toString()
        }
        let solution = StreamURL.Solution(signature: string("sig"), n: string("n"))
        guard input.signature == nil || solution.signature != nil, input.n == nil || solution.n != nil else {
            throw MusicStream.Failure.playerScript
        }
        return (solution, string("prepared"))
    }
}
