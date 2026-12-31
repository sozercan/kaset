import Foundation
import os

@MainActor
struct CuratedSongFinder {
    let client: any YTMusicClientProtocol

    private let logger = DiagnosticsLogger.ai

    func moodsAndGenres(matching terms: [String]) async -> [Song] {
        do {
            let landing = try await HomeResponse(sections: self.client.sections(.moodsAndGenres).items)
            let exact = self.playlists(in: landing, matching: terms, exactly: true)
            let songs = try await self.firstSongs(from: exact, terms: terms, visited: [])
            if !songs.isEmpty {
                return songs
            }
            let direct = self.sectionSongs(in: landing, matching: terms)
            if !direct.isEmpty {
                return Array(direct.prefix(25))
            }
            let exactKeys = Set(exact.map(Self.key))
            let partial = self.playlists(in: landing, matching: terms, exactly: false).filter { !exactKeys.contains(Self.key($0)) }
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

    private func firstSongs(from playlists: [Playlist], terms: [String], visited: Set<MoodCategoryEndpoint>) async throws -> [Song] {
        for playlist in playlists {
            let songs = try await self.songs(from: playlist, terms: terms, visited: visited)
            if !songs.isEmpty {
                return songs
            }
        }
        return []
    }

    private func songs(from playlist: Playlist, terms: [String], visited: Set<MoodCategoryEndpoint>) async throws -> [Song] {
        guard let category = playlist.resolvedMoodCategoryEndpoint else {
            let tracks = try await self.client.getPlaylist(id: playlist.id).detail.tracks
            return Array(tracks.prefix(25))
        }
        guard !visited.contains(category) else { return [] }
        let response = try await HomeResponse(
            sections: self.client.sections(.moodCategory(browseId: category.browseId, params: category.params)).items
        )
        var seen: Set<String> = []
        let direct = response.sections.flatMap(Self.songs).filter { seen.insert($0.videoId).inserted }
        if !direct.isEmpty {
            return Array(direct.prefix(25))
        }
        let candidates = self.playlists(in: response, matching: terms, exactly: true)
            + self.playlists(in: response, matching: terms, exactly: false)
            + response.sections.flatMap { $0.items.compactMap(\.playlist) }
        return try await self.firstSongs(from: Self.unique(candidates), terms: terms, visited: visited.union([category]))
    }

    private func playlists(in response: HomeResponse, matching terms: [String], exactly: Bool) -> [Playlist] {
        let byTitle = terms.flatMap { term in
            response.sections.flatMap { $0.items.compactMap(\.playlist) }.filter { Self.title($0.title, matches: term, exactly: exactly) }
        }
        let bySection = terms.flatMap { term in
            response.sections.filter { Self.title($0.title, matches: term, exactly: exactly) }.flatMap { $0.items.compactMap(\.playlist) }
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

    private static func key(_ playlist: Playlist) -> AnyHashable {
        playlist.resolvedMoodCategoryEndpoint.map(AnyHashable.init) ?? AnyHashable(playlist.id)
    }

    private static func unique(_ playlists: [Playlist]) -> [Playlist] {
        var seen: Set<AnyHashable> = []
        return playlists.filter { seen.insert(self.key($0)).inserted }
    }
}
