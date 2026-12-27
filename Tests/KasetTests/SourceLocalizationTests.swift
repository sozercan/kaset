import Foundation
import Testing
@testable import Kaset

@Suite("Source strings are in the string catalog")
struct SourceLocalizationTests {
    private static let placeholder = "\u{FFFC}"

    @Test("Every localized literal in Sources/Kaset has a catalog entry")
    func literalsHaveCatalogEntries() throws {
        let resources = LocalizationCatalogParityTests.resourcesDirectory
        let catalog = try LocalizationCatalogParityTests.catalogKeys(at: resources.appendingPathComponent("Localizable.xcstrings"))
        let known = Set(catalog.map(Self.normalized(catalogKey:)))
        let files = try #require(FileManager.default.enumerator(at: resources.deletingLastPathComponent(), includingPropertiesForKeys: nil))
        var missing: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            for key in Self.localizedLiterals(in: source) where key.contains(where: \.isLetter) && !known.contains(key) {
                missing.append("\(file.lastPathComponent): \"\(key.replacingOccurrences(of: Self.placeholder, with: "%@"))\"")
            }
        }
        #expect(
            missing.isEmpty,
            """
            Add these keys, translated for every locale, to Localizable.xcstrings and each .lproj/Localizable.strings:
            \(missing.sorted().joined(separator: "\n"))
            """
        )
    }

    @Test("Every .lproj is a selectable language and a package resource")
    func localesAreRegistered() throws {
        let resources = LocalizationCatalogParityTests.resourcesDirectory
        let shipped = try Set(FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "lproj" }
            .map { $0.deletingPathExtension().lastPathComponent })
        let manifest = resources.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Package.swift")
        let package = try String(contentsOf: manifest, encoding: .utf8)
        #expect(shipped == Set(SettingsManager.ContentLanguage.allCases.compactMap(\.languageCode)))
        #expect(shipped.filter { !package.contains("Resources/\($0).lproj") }.isEmpty)
    }

    @Test("The scanner reads interpolations, escapes, and nested calls", arguments: [
        (#"String(localized: "Next")"#, ["Next"]),
        (#"Text("Watched \(percent)%")"#, ["Watched \u{FFFC}%"]),
        (#"Button(String(localized: "Play \(name(of: item, "x"))"))"#, ["Play \u{FFFC}"]),
        (#"Label("Say \"hi\"", systemImage: "star")"#, [#"Say "hi""#]),
        (#"view.confirmationDialog("Delete?", isPresented: $a) {}.alert("Failed", isPresented: $b)"#, ["Delete?", "Failed"]),
        (#"Text(verbatim: "Skip") + Text(title)"#, []),
    ])
    func scanner(source: String, expected: [String]) {
        #expect(Self.localizedLiterals(in: source) == expected)
    }

    private static func normalized(catalogKey: String) -> String {
        catalogKey
            .replacing(/%(?:\d+\$)?(?:@|lld|ld|d|lf|f)/, with: self.placeholder)
            .replacingOccurrences(of: "%%", with: "%")
    }

    private static func localizedLiterals(in source: String) -> [String] {
        let opening = /(?:String\(\s*localized:|\b(?:LocalizedStringResource|Text|Button|Label|Toggle|Picker|Section|Menu|TextField|LabeledContent|ProgressView|help|navigationTitle|accessibilityLabel|accessibilityHint)\(|(?:[\s)}]|\b[a-z]\w*)\.(?:alert|confirmationDialog)\()\s*"(?!"")/
        return source.matches(of: opening).map { self.literal(in: source[$0.range.upperBound...]) }
    }

    private static func literal(in source: Substring) -> String {
        var rest = source
        var key = ""
        while let character = rest.popFirst(), character != "\"" {
            guard character == "\\" else {
                key.append(character)
                continue
            }
            switch rest.popFirst() {
            case "(":
                self.skipInterpolation(&rest)
                key += self.placeholder
            case "n": key.append("\n")
            case let escaped?: key.append(escaped)
            case nil: break
            }
        }
        return key
    }

    private static func skipInterpolation(_ rest: inout Substring) {
        var depth = 1
        while depth > 0, let character = rest.popFirst() {
            depth += character == "(" ? 1 : character == ")" ? -1 : 0
        }
    }
}
