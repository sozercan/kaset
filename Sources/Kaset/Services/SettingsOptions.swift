import Foundation

extension SettingsManager {
    enum LaunchPage: String, CaseIterable, Identifiable {
        case home, explore, charts, moodsAndGenres, newReleases, likedMusic, playlists, lastUsed

        var id: String {
            self.rawValue
        }

        var displayName: String {
            switch self {
            case .playlists: String(localized: "Playlists")
            case .lastUsed: String(localized: "Last Used")
            default: self.navigationItem.displayName
            }
        }

        var navigationItem: NavigationItem {
            switch self {
            case .home, .lastUsed: .home
            case .explore: .explore
            case .charts: .charts
            case .moodsAndGenres: .moodsAndGenres
            case .newReleases: .newReleases
            case .likedMusic: .likedMusic
            case .playlists: .library
            }
        }
    }

    enum ContentLanguage: String, CaseIterable, Identifiable {
        case system, arabic, german, english, spanish, french, indonesian, italian, japanese, korean
        case dutch, polish, portuguese, russian, swedish, turkish, ukrainian, simplifiedChinese, traditionalChinese

        var id: String {
            self.rawValue
        }

        var displayName: String {
            self.info.name
        }

        var languageCode: String? {
            self.info.code
        }

        var apiLanguageCode: String {
            self.apiLanguageCode(for: Locale.current)
        }

        var locale: Locale {
            self.languageCode.map(Locale.init(identifier:)) ?? Locale.current
        }

        func apiLanguageCode(for systemLocale: Locale) -> String {
            if let languageCode {
                return languageCode
            }
            let language = systemLocale.language
            guard let code = language.languageCode?.identifier else { return "en" }
            return code == "zh" ? language.script.map { "zh-\($0.identifier)" } ?? code : code
        }

        private var info: (code: String?, name: String) {
            switch self {
            case .system: (nil, String(localized: "System Default"))
            case .arabic: ("ar", "العربية")
            case .german: ("de", "Deutsch")
            case .english: ("en", "English")
            case .spanish: ("es", "Español")
            case .french: ("fr", "Français")
            case .indonesian: ("id", "Bahasa Indonesia")
            case .italian: ("it", "Italiano")
            case .japanese: ("ja", "日本語")
            case .korean: ("ko", "한국어")
            case .dutch: ("nl", "Nederlands")
            case .polish: ("pl", "Polski")
            case .portuguese: ("pt", "Português")
            case .russian: ("ru", "Русский")
            case .swedish: ("sv", "Svenska")
            case .turkish: ("tr", "Türkçe")
            case .ukrainian: ("uk", "Українська")
            case .simplifiedChinese: ("zh-Hans", "简体中文")
            case .traditionalChinese: ("zh-Hant", "繁體中文")
            }
        }
    }

    enum MediaControlStyle: String, CaseIterable, Identifiable {
        case skipForwardBackward, nextPreviousTrack

        var id: String {
            self.rawValue
        }

        var displayName: String {
            self == .skipForwardBackward ? "Skip Forward/Backward" : "Next/Previous Track"
        }
    }

    enum PlaybackAudioQuality: String, CaseIterable, Identifiable {
        case auto, low, normal, high

        var id: String {
            self.rawValue
        }

        var displayName: String {
            switch self {
            case .auto: String(localized: "Auto")
            case .low: String(localized: "Low")
            case .normal: String(localized: "Normal")
            case .high: String(localized: "High")
            }
        }
    }
}
