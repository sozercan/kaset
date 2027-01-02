import Foundation
import Testing
@testable import Kaset

@Suite("Localization catalog parity")
struct LocalizationCatalogParityTests {
    private struct Catalog {
        let entries: [String: [String: String]]
        let keys: Set<String>
        let sourceLanguage: String
    }

    @Test("Every .lproj value matches the string catalog")
    func lprojMatchesCatalog() throws {
        let resources = Self.resourcesDirectory
        let catalogURL = resources.appendingPathComponent("Localizable.xcstrings")
        let catalog = try Catalog(
            entries: Self.loadCatalog(at: catalogURL),
            keys: Self.catalogKeys(at: catalogURL),
            sourceLanguage: Self.sourceLanguage(at: catalogURL)
        )

        let localizationDirectories = try FileManager.default
            .contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "lproj" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        #expect(!localizationDirectories.isEmpty)

        var problems: [String] = []

        let shipped = Set(localizationDirectories.map { $0.deletingPathExtension().lastPathComponent })
        let selectable = Set(SettingsManager.ContentLanguage.allCases.compactMap(\.languageCode))
        #expect(shipped == selectable)
        let bundled = Set(AppLocalization.baseBundle.localizations.map { $0.lowercased() })
        #expect(Set(shipped.map { $0.lowercased() }).isSubset(of: bundled))

        for language in catalog.entries.keys.sorted() where !shipped.contains(language) {
            problems.append("\(language): translated in the catalog but has no .lproj directory")
        }

        for directory in localizationDirectories {
            try problems.append(contentsOf: Self.problems(in: directory, catalog: catalog))
        }

        #expect(
            problems.isEmpty,
            """
            \(problems.count) localization(s) drifted from Localizable.xcstrings. \
            Regenerate the affected .strings entries from the catalog:
            \(problems.joined(separator: "\n"))
            """
        )
    }

    private static func problems(in directory: URL, catalog: Catalog) throws -> [String] {
        let language = directory.deletingPathExtension().lastPathComponent
        let stringsURL = directory.appendingPathComponent("Localizable.strings")
        guard FileManager.default.fileExists(atPath: stringsURL.path) else {
            return ["\(language): \(directory.lastPathComponent) has no Localizable.strings"]
        }

        let shippedStrings = try Self.loadStrings(at: stringsURL)
        let catalogEntries = catalog.entries[language] ?? [:]
        let isSourceLanguage = language == catalog.sourceLanguage
        if catalogEntries.isEmpty, !isSourceLanguage {
            return ["\(language): ships an .lproj but has no localizations in the catalog"]
        }

        let expectedShippedKeys = isSourceLanguage ? catalog.keys : Set(catalogEntries.keys)
        return Self.valueProblems(
            language: language,
            isSourceLanguage: isSourceLanguage,
            shipped: shippedStrings,
            expected: catalogEntries
        ) + shippedStrings.keys.sorted().filter { !expectedShippedKeys.contains($0) }.map { key in
            isSourceLanguage
                ? "\(language): \"\(key)\" is in .lproj but no longer in the catalog"
                : "\(language): \"\(key)\" is in .lproj but missing from that catalog locale"
        }
    }

    private static func valueProblems(
        language: String,
        isSourceLanguage: Bool,
        shipped: [String: String],
        expected: [String: String]
    ) -> [String] {
        expected.sorted(by: { $0.key < $1.key }).compactMap { key, expected in
            guard let actual = shipped[key] else {
                return isSourceLanguage ? nil : "\(language): \"\(key)\" is in the catalog but missing from .lproj"
            }
            guard actual != expected else { return nil }
            return "\(language): \"\(key)\"\n  .lproj:  \"\(actual)\"\n  catalog: \"\(expected)\""
        }
    }

    static var resourcesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Kaset/Resources")
    }

    static func sourceLanguage(at url: URL) throws -> String {
        try JSON(data: Data(contentsOf: url))["sourceLanguage"].string ?? "en"
    }

    static func catalogKeys(at url: URL) throws -> Set<String> {
        try Set(JSON(data: Data(contentsOf: url))["strings"].object.keys)
    }

    static func loadCatalog(at url: URL) throws -> [String: [String: String]] {
        let strings = try JSON(data: Data(contentsOf: url))["strings"].object
        var catalog: [String: [String: String]] = [:]
        for (key, entry) in strings {
            for (language, localization) in entry["localizations"].object {
                guard let value = localization["stringUnit", "value"].string else { continue }
                catalog[language, default: [:]][key] = value
            }
        }
        return catalog
    }

    static func loadStrings(at url: URL) throws -> [String: String] {
        let parsed = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: url),
            options: [],
            format: nil
        )
        return parsed as? [String: String] ?? [:]
    }
}
