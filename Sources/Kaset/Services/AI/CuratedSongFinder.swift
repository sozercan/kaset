import Foundation

@MainActor
struct CuratedSongFinder {
    let client: any YTMusicClientProtocol

    private let logger = DiagnosticsLogger.ai

    func moodsAndGenres(matching terms: [String]) async -> [Song] {
        do {
            let landing = try await HomeResponse(sections: self.client.sections(.moodsAndGenres).items)
            let exact = self.candidates(in: landing, matching: terms, exactly: true)
            let songs = try await self.firstSongs(from: exact, terms: terms, visited: [])
            if !songs.isEmpty {
                return songs
            }
            let direct = self.sectionSongs(in: landing, matching: terms)
            if !direct.isEmpty {
                return Array(direct.prefix(25))
            }
            let exactIDs = Set(exact.map(\.id))
            let partial = self.candidates(in: landing, matching: terms, exactly: false).filter { !exactIDs.contains($0.id) }
            return try await self.firstSongs(from: partial, terms: terms, visited: [])
        } catch {
            self.logger.error("Failed to fetch Moods & Genres: \(error.localizedDescription)")
            return []
        }
    }

    func charts() async -> [Song] {
        do {
            let sections = try await self.client.sections(.charts).items
            return sections.lazy.map(Self.songs).first { $0.count >= 5 }.map { Array($0.prefix(25)) } ?? []
        } catch {
            self.logger.error("Failed to fetch Charts: \(error.localizedDescription)")
            return []
        }
    }

    private func firstSongs(from candidates: [HomeSectionItem], terms: [String], visited: Set<BrowseEndpoint>) async throws -> [Song] {
        for candidate in candidates {
            let songs = try await self.songs(from: candidate, terms: terms, visited: visited)
            if !songs.isEmpty {
                return songs
            }
        }
        return []
    }

    private func songs(from candidate: HomeSectionItem, terms: [String], visited: Set<BrowseEndpoint>) async throws -> [Song] {
        switch candidate {
        case let .playlist(playlist):
            try await Array(self.client.getCollection(.playlist(playlist.id)).detail.tracks.prefix(25))
        case let .link(link) where !visited.contains(link.endpoint):
            try await self.songs(at: link.endpoint, terms: terms, visited: visited)
        default:
            []
        }
    }

    private func songs(at endpoint: BrowseEndpoint, terms: [String], visited: Set<BrowseEndpoint>) async throws -> [Song] {
        let response = try await HomeResponse(sections: self.client.sections(.page(endpoint)).items)
        var seen: Set<String> = []
        let direct = response.sections.flatMap(Self.songs).filter { seen.insert($0.videoId).inserted }
        if !direct.isEmpty {
            return Array(direct.prefix(25))
        }
        let candidates = self.candidates(in: response, matching: terms, exactly: true)
            + self.candidates(in: response, matching: terms, exactly: false)
            + response.sections.flatMap(Self.collections)
        return try await self.firstSongs(from: Self.unique(candidates), terms: terms, visited: visited.union([endpoint]))
    }

    private func candidates(in response: HomeResponse, matching terms: [String], exactly: Bool) -> [HomeSectionItem] {
        let byTitle = terms.flatMap { term in
            response.sections.flatMap(Self.collections).filter { Self.title($0.title, matches: term, exactly: exactly) }
        }
        let bySection = terms.flatMap { term in
            response.sections.filter { Self.title($0.title, matches: term, exactly: exactly) }.flatMap(Self.collections)
        }
        return Self.unique(byTitle + bySection)
    }

    private func sectionSongs(in response: HomeResponse, matching terms: [String]) -> [Song] {
        let songs = [true, false].flatMap { exactly in
            terms.flatMap { term in
                response.sections.filter { Self.title($0.title, matches: term, exactly: exactly) }.flatMap(Self.songs)
            }
        }
        var seen: Set<String> = []
        return songs.filter { seen.insert($0.videoId).inserted }
    }

    private static func songs(in section: HomeSection) -> [Song] {
        section.items.compactMap { item in
            guard case let .song(song) = item else { return nil }
            return song
        }
    }

    private static func title(_ title: String, matches term: String, exactly: Bool) -> Bool {
        let title = DiscoveryText.phrase(title)
        let term = DiscoveryText.phrase(term)
        return exactly ? title == term : !term.isEmpty && title.contains(term)
    }

    private static func collections(in section: HomeSection) -> [HomeSectionItem] {
        section.items.filter { item in
            switch item {
            case .playlist, .link: true
            case .song, .album, .artist: false
            }
        }
    }

    private static func unique(_ items: [HomeSectionItem]) -> [HomeSectionItem] {
        var seen: Set<String> = []
        return items.filter { seen.insert($0.id).inserted }
    }
}
