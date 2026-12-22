import Foundation
import JavaScriptCore

package extension MusicStream {
    actor Solver {
        package static let shared = Solver(session: MusicStream.session)

        private let session: URLSession
        private var loaded: (id: String, solvers: JSValue?)?

        package init(session: URLSession) {
            self.session = session
        }

        package func audio(_ data: Data, videoID: String, player: PlayerScript.Player) async throws -> Audio {
            try Task.checkCancellation()
            let file = try MusicStream.file(data, videoID: videoID) { name, value in
                if self.loaded?.id != player.id {
                    self.loaded = (player.id, Self.solvers(for: player.script))
                }
                guard let result = self.loaded?.solvers?.objectForKeyedSubscript(name)?.call(withArguments: [value]), result.isString,
                      let solved = result.toString(), solved != value else { throw Failure.unavailable }
                return solved
            }
            try Task.checkCancellation()
            var request = URLRequest(url: file.url, timeoutInterval: 3)
            request.setValue("bytes=0-\(file.index)", forHTTPHeaderField: "Range")
            let (bytes, response) = try await self.session.bytes(for: request)
            defer { bytes.task.cancel() }
            let limit = file.index + 1
            guard (response as? HTTPURLResponse)?.statusCode == 206, response.expectedContentLength <= Int64(limit)
            else { throw Failure.unavailable }
            var header = Data(capacity: limit)
            for try await byte in bytes {
                guard header.count < limit else { throw Failure.unavailable }
                header.append(byte)
            }
            guard let playlist = MusicStream.playlist(header, url: file.url),
                  let url = URL(string: "data:application/vnd.apple.mpegurl;base64,\(Data(playlist.utf8).base64EncodedString())")
            else { throw Failure.unavailable }
            return Audio(url: url, bitrate: file.bitrate, requiresAccount: true)
        }

        private static func solvers(for script: String) -> JSValue? {
            guard let library = source("yt.solver.lib.min"), let core = source("yt.solver.core.min"),
                  let parser = JSContext(), let runner = JSContext() else { return nil }
            parser.evaluateScript("var structuredClone = function (value) { return JSON.parse(JSON.stringify(value)); };")
            parser.evaluateScript(library)
            parser.evaluateScript("var require = function (name) { return lib.lib[name]; };")
            parser.evaluateScript(core)
            parser.setObject(script, forKeyedSubscript: "player" as NSString)
            let request = "{type: 'player', player: player, output_preprocessed: true, requests: []}"
            guard let prepared = parser.evaluateScript("(jsc.default || jsc)(\(request)).preprocessed_player"), prepared.isString else { return nil }
            runner.setObject(prepared.toString(), forKeyedSubscript: "code" as NSString)
            let solvers = runner.evaluateScript("var solvers = {n: null, sig: null}; new Function('_result', code)(solvers); code = null; solvers")
            return solvers?.isObject == true ? solvers : nil
        }

        package static func source(_ name: String) -> String? {
            let directories = [Bundle.main, Bundle(for: Solver.self)].flatMap { [$0.resourceURL ?? $0.bundleURL, $0.bundleURL, $0.bundleURL.deletingLastPathComponent()] }
            let bundle = directories.lazy.compactMap { Bundle(url: $0.appending(path: "Kaset_MusicStream.bundle")) }.first
            return bundle?.url(forResource: name, withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
    }
}
