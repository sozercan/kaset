import Foundation

enum MixDescriptionParser {
    private struct Line {
        let index: Int
        let startTime: TimeInterval
        let title: String
        let artist: String?
        let hasInlineHeading: Bool
    }

    private struct Block {
        var lines: [Line]
        var hasHeading: Bool

        var artistCount: Int {
            self.lines.count { $0.artist != nil }
        }

        var rank: [Int] {
            [self.hasHeading ? 1 : 0, self.lines.count, self.artistCount, self.lines.first?.index ?? 0]
        }
    }

    private static let presentationWords: Set = [
        "agenda", "conference", "course", "discussion", "interview", "keynote", "lecture", "lesson",
        "panel", "podcast", "seminar", "summit", "talk", "tutorial", "webinar", "workshop",
    ]
    private static let presenterArtists: Set = ["guest", "host", "moderator", "panel", "presenter", "speaker", "sponsor"]
    private static let agendaTitleWords: Set = [
        "agenda", "chapter", "closing", "context", "demo", "discussion", "introduction", "keynote",
        "opening", "panel", "questions", "remarks", "session", "sponsor", "topic", "welcome",
    ]
    private static let headings: Set = [["tracklist"], ["track", "list"], ["setlist"], ["set", "list"]]

    static func tracklist(description: String?, videoTitle: String?, videoId: String) -> MixTracklist? {
        guard let description else { return nil }
        let rawLines = description.components(separatedBy: .newlines)
        let isPresentation = !self.words(in: videoTitle ?? "", separators: .alphanumerics).isDisjoint(with: self.presentationWords)
        let candidates = self.blocks(in: rawLines)
            .flatMap(self.runs(in:))
            .filter { $0.hasHeading || self.hasSongStructure($0.lines, isPresentation: isPresentation) }
        guard let best = candidates.max(by: { $0.rank.lexicographicallyPrecedes($1.rank) }) else { return nil }
        let entries = best.lines.enumerated().map { index, line in
            MixTrackEntry(
                startTime: line.startTime,
                endTime: best.lines.indices.contains(index + 1) ? best.lines[index + 1].startTime : nil,
                title: line.title,
                artist: line.artist
            )
        }
        let tracklist = MixTracklist(
            videoId: videoId,
            entries: entries,
            source: .description,
            hasExplicitTracklistSignal: best.hasHeading
        )
        return tracklist.isMix ? tracklist : nil
    }

    private static func blocks(in rawLines: [String]) -> [Block] {
        var blocks: [Block] = []
        var current: Block?
        for (index, rawLine) in rawLines.enumerated() {
            if let line = self.line(from: rawLine, index: index) {
                if line.hasInlineHeading, let finished = current {
                    blocks.append(finished)
                    current = nil
                }
                let hasHeading = line.hasInlineHeading || self.headingPrecedes(index, in: rawLines)
                current = current ?? Block(lines: [], hasHeading: hasHeading)
                current?.lines.append(line)
            } else if let finished = current, !rawLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                blocks.append(finished)
                current = nil
            }
        }
        return blocks + (current.map { [$0] } ?? [])
    }

    private static func runs(in block: Block) -> [Block] {
        var runs: [[Line]] = []
        for line in block.lines {
            if let previous = runs.last?.last, line.startTime > previous.startTime {
                runs[runs.count - 1].append(line)
            } else {
                runs.append([line])
            }
        }
        let headedRun = block.hasHeading ? runs.firstIndex { $0.count >= MixTracklist.minEntryCount } : nil
        return runs.enumerated().compactMap { index, lines in
            lines.count >= MixTracklist.minEntryCount ? Block(lines: lines, hasHeading: index == headedRun) : nil
        }
    }

    private static func hasSongStructure(_ lines: [Line], isPresentation: Bool) -> Bool {
        let artistCount = lines.count { $0.artist != nil }
        let agendaCount = lines.count(where: self.isAgendaLine)
        let isUnambiguous = artistCount == lines.count && !lines.contains { self.isPresenter($0.artist) }
        let looksLikeAgenda = !isUnambiguous && agendaCount * 2 >= lines.count
        let looksLikePresentation = isPresentation && agendaCount * 4 >= lines.count * 3
        return artistCount * 2 >= lines.count && !looksLikeAgenda && !looksLikePresentation
    }

    private static func line(from rawLine: String, index: Int) -> Line? {
        let matches = rawLine.matches(of: #/(?:\d+:)?\d+:[0-5]\d(?![\d:])/#)
        guard let position = matches.firstIndex(where: { self.isStandalone($0.range, in: rawLine) }),
              let startTime = self.seconds(rawLine[matches[position].range])
        else { return nil }
        let range = matches[position].range
        let isFirst = position == matches.startIndex
        let hasInlineHeading = isFirst && self.isHeading(String(rawLine[..<range.lowerBound]))
        let label = self.label(removing: range, from: rawLine, includePrefix: isFirst && !hasInlineHeading)
        guard !label.isEmpty else { return nil }
        let parsed = MixTrackEntry.parseArtistTitle(from: label)
        return Line(
            index: index,
            startTime: startTime,
            title: parsed.title,
            artist: parsed.artist,
            hasInlineHeading: hasInlineHeading
        )
    }

    private static func isStandalone(_ range: Range<String.Index>, in line: String) -> Bool {
        if range.lowerBound > line.startIndex {
            let before = line[line.index(before: range.lowerBound)]
            guard !before.isNumber, before != ":" else { return false }
        }
        if range.upperBound < line.endIndex, line[range.upperBound].isLetter {
            return false
        }
        return self.seconds(line[range]) != nil
    }

    private static func label(removing range: Range<String.Index>, from line: String, includePrefix: Bool) -> String {
        var lower = range.lowerBound
        var upper = range.upperBound
        if lower > line.startIndex, upper < line.endIndex,
           ["[]", "()"].contains("\(line[line.index(before: lower)])\(line[upper])")
        {
            lower = line.index(before: lower)
            upper = line.index(after: upper)
        }
        let text = includePrefix ? String(line[..<lower] + line[upper...]) : String(line[upper...])
        return text
            .replacingOccurrences(of: #"^\s*\d{1,3}[.)]\s+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-–—−|:•>~ \t"))
    }

    private static func headingPrecedes(_ index: Int, in rawLines: [String]) -> Bool {
        let previous = rawLines[..<index].last { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return previous.map(self.isHeading) ?? false
    }

    private static func isHeading(_ line: String) -> Bool {
        self.headings.contains(line.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty })
    }

    private static func isPresenter(_ artist: String?) -> Bool {
        artist.map { self.presenterArtists.contains($0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)) } ?? false
    }

    private static func isAgendaLine(_ line: Line) -> Bool {
        self.isPresenter(line.artist)
            || !self.words(in: line.title, separators: .alphanumerics).isDisjoint(with: self.agendaTitleWords)
    }

    private static func words(in text: String, separators: CharacterSet) -> Set<String> {
        Set(text.lowercased().components(separatedBy: separators.inverted).filter { !$0.isEmpty })
    }

    private static func seconds(_ timestamp: Substring) -> TimeInterval? {
        let rawParts = timestamp.split(separator: ":", omittingEmptySubsequences: false)
        let parts = rawParts.compactMap { Int64($0) }
        guard parts.count == rawParts.count, (2 ... 3).contains(parts.count), parts.dropFirst().allSatisfy({ $0 < 60 })
        else { return nil }
        var total: Int64 = 0
        for part in parts {
            let scaled = total.multipliedReportingOverflow(by: 60)
            let sum = scaled.partialValue.addingReportingOverflow(part)
            guard !scaled.overflow, !sum.overflow else { return nil }
            total = sum.partialValue
        }
        return TimeInterval(total)
    }
}
