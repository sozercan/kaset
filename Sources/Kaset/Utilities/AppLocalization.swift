import Foundation
import SwiftUI
import Synchronization

enum AppLocalization {
    static let baseBundle = PackageResourceLookup.localizationBundle ?? Bundle.main

    private static let override = Mutex<(code: String?, bundle: Bundle?)>((nil, nil))

    private static let appBundleURLs = Set([Self.baseBundle.bundleURL, Bundle.main.bundleURL].map(Self.canonical))

    static var bundle: Bundle {
        self.override.withLock { $0.bundle } ?? self.baseBundle
    }

    static func setLanguage(_ languageCode: String?) {
        let bundle = languageCode.flatMap(Self.bundle(forLocalization:))
        self.override.withLock { $0 = (languageCode, bundle) }
    }

    static func bundle(forLocalization localization: String) -> Bundle? {
        if let path = self.baseBundle.path(forResource: localization, ofType: "lproj"), let bundle = Bundle(path: path) {
            return bundle
        }
        let stringsPath = self.baseBundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: localization)
        return stringsPath.flatMap { Bundle(url: URL(fileURLWithPath: $0).deletingLastPathComponent()) }
    }

    static func localizedString(forKey key: String, value: String? = nil, table: String? = nil) -> String {
        let (code, bundle) = self.override.withLock { $0 }
        if bundle == nil, code == self.baseBundle.developmentLocalization {
            return value ?? key
        }
        return (bundle ?? self.baseBundle).localizedString(forKey: key, value: value, table: table)
    }

    static func lookupBundle(for bundle: Bundle) -> Bundle {
        guard let override = self.override.withLock({ $0.bundle }), self.appBundleURLs.contains(Self.canonical(bundle.bundleURL))
        else { return bundle }
        return override
    }

    private static func canonical(_ url: URL) -> URL {
        url.resolvingSymlinksInPath().standardizedFileURL
    }
}

extension String {
    init(localized key: LocalizationValue) {
        self = String(localized: key, bundle: AppLocalization.bundle)
    }
}

private struct LocalizedNavigationTitle: ViewModifier {
    let key: String
    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        _ = self.locale
        return content.navigationTitle(AppLocalization.localizedString(forKey: self.key))
    }
}

extension View {
    func localizedNavigationTitle(_ key: String) -> some View {
        self.modifier(LocalizedNavigationTitle(key: key))
    }
}

extension Bundle {
    static func enableAppLocalizationOverride() {
        guard let original = class_getInstanceMethod(Bundle.self, #selector(localizedString(forKey:value:table:))),
              let swizzled = class_getInstanceMethod(Bundle.self, #selector(_appOverrideLocalizedString(forKey:value:table:)))
        else { return }
        method_exchangeImplementations(original, swizzled)
    }

    @objc private func _appOverrideLocalizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        AppLocalization.lookupBundle(for: self)._appOverrideLocalizedString(forKey: key, value: value, table: tableName)
    }
}
