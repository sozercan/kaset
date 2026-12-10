import Foundation

struct SearchProbe {
    let api: InnerTube
    let credentials: Credentials?
    let verbose: Bool

    static func run(_ query: String, settings: Settings) async {
        guard settings.target == .music else {
            return print("❌ search-audit currently supports YouTube Music mode only\n   Use 'action search' for regular YouTube response inspection.")
        }
        let credentials = settings.usableCredentials
        print("🔬 Auditing YouTube Music search\n   Query: \(terminalSafe(query))")
        print("   Session: \(credentials == nil ? "guest" : "cookie auth requested (validity unverified)")\n")
        do {
            let api = try await InnerTube.connect(settings, cookies: credentials?.cookies ?? [])
            try await SearchProbe(api: api, credentials: credentials, verbose: settings.verbose).audit(query)
        } catch {
            print("❌ Search audit failed: \(error.localizedDescription)")
        }
    }

    static func failure(_ json: JSON, status: Int) -> String? {
        guard (200 ... 299).contains(status), !json["error"].exists else {
            guard json["error"].kind == "object" else { return "HTTP \(status)" }
            let code = json["error", "code"].exists ? Section.scalar(json["error", "code"]) : "unknown"
            return "HTTP \(status), API \(terminalSafe(code)): \(terminalSafe(json["error", "message"].string ?? "Unknown API error"))"
        }
        return nil
    }

    private func audit(_ query: String) async throws {
        let (base, status) = try await self.api.json("search", ["query": .string(query)], auth: self.credentials)
        let source = self.api.settings.clientVersion != nil ? "override" : (self.api.liveClientVersion != nil ? "live" : "fallback")
        print("   Client version: \(terminalSafe(self.api.clientVersion)) (\(source))\n══ Unfiltered search — HTTP \(status) ══")
        if let failure = Self.failure(base, status: status) {
            return print("  ❌ Unfiltered probe failed: \(failure)")
        }
        Self.show(SearchAudit.summary(base, sampleLimit: self.verbose ? 20 : 8, context: .firstPage), empty: "  ⚠️ No recognized YouTube Music search shape")
        let probes = SearchAudit.filterProbes(base)
        guard !probes.isEmpty else { return print("\n⚠️ The unfiltered response exposed no navigable filter chips.") }
        print("\n🧭 Probing \(probes.count) live filter chip(s): \(probes.map(\.label).joined(separator: ", "))")
        let unsupported = probes.map(\.label).filter { !SearchAudit.kasetFilterLabels.contains($0) }
        if !unsupported.isEmpty {
            print("   Filter chips without a dedicated Kaset filter: \(unsupported.joined(separator: ", "))")
        }
        for probe in probes {
            do {
                try await self.filter(probe)
            } catch {
                print("  ❌ \(probe.label) probe failed: \(error.localizedDescription)")
            }
        }
    }

    private func filter(_ probe: SearchAudit.FilterProbe) async throws {
        let (json, status) = try await self.api.json("search", ["query": .string(probe.query), "params": .string(probe.params)], auth: self.credentials)
        print("\n══ \(probe.label) — HTTP \(status) ══")
        if let failure = Self.failure(json, status: status) {
            return print("  ❌ Filter probe failed: \(failure)")
        }
        if self.verbose {
            print("   Params: \(terminalSafe(probe.params))")
        }
        Self.show(SearchAudit.summary(json, sampleLimit: self.verbose ? 12 : 4, context: .firstPage), empty: "  ⚠️ No recognized YouTube Music search shape")
        if probe.label == "Podcasts" {
            print("  • Kaset uses a dedicated podcast-show parser for this filter.")
        }
        guard let token = SearchAudit.continuationToken(json) else { return print("  • Continuation probe: none offered") }
        let (next, nextStatus) = try await self.api.json("search", ["continuation": .string(token)], auth: self.credentials)
        print("  • Continuation probe via /search: HTTP \(nextStatus)")
        if let failure = Self.failure(next, status: nextStatus) {
            return print("  ❌ Continuation probe failed: \(failure)")
        }
        Self.show(SearchAudit.summary(next, sampleLimit: self.verbose ? 8 : 2, context: .continuation), empty: "  ⚠️ Unrecognized search continuation response shape")
    }

    private static func show(_ summary: String, empty: String) {
        print(summary.isEmpty ? empty : summary)
    }
}
