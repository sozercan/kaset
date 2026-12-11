import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
struct AppLocalizationTests {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/Kaset/Resources")

    private static let catalog: [String: JSON] = {
        let data = (try? Data(contentsOf: Self.resources.appendingPathComponent("Localizable.xcstrings"))) ?? Data()
        return ((try? JSON(data: data)) ?? .null)["strings"].object
    }()

    private static func catalogValue(_ key: String, _ locale: String) -> String? {
        self.catalog[key]?["localizations", locale, "stringUnit", "value"].string
    }

    private static func runtimeValue(_ key: String, _ locale: String) -> String {
        AppLocalization.bundle(forLocalization: locale)?.localizedString(forKey: key, value: nil, table: nil) ?? key
    }

    private static func subscribeTitle(_ locale: String) -> String {
        String(format: self.runtimeValue("Subscribe %@", locale), locale: Locale(identifier: locale), "34.6M")
    }

    @Test("Supported localization resources have matching key sets")
    func catalogAndStringsFilesMatch() throws {
        let locales = SettingsManager.ContentLanguage.allCases.compactMap(\.languageCode).filter { $0 != "en" }
        let keysByLocale = Dictionary(uniqueKeysWithValues: locales.map { locale in
            (locale, Set(Self.catalog.compactMap { key, entry in entry["localizations", locale] == .null ? nil : key }))
        })
        let expected = keysByLocale.values.reduce(into: Set<String>()) { $0.formUnion($1) }

        for locale in locales {
            let url = Self.resources.appendingPathComponent("\(locale).lproj/Localizable.strings")
            let strings = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: String])
            #expect(expected.subtracting(keysByLocale[locale] ?? []).isEmpty, "\(locale) catalog is missing keys")
            #expect(Set(strings.keys) == expected, "\(locale) strings file diverges from the catalog")
        }
    }

    @Test(
        "Each runtime bundle localizes artist and subscribe strings",
        arguments: [
            ("ar", "فنان", "اشترك"), ("de", "Interpret", "Abonnieren"), ("es", "Artista", "Suscribirse"),
            ("fr", "Artiste", "S'abonner"), ("id", "Artis", "Berlangganan"), ("it", "Artista", "Iscriviti"),
            ("ja", "アーティスト", "登録"), ("ko", "아티스트", "구독"), ("nl", "Artiest", "Abonneren"),
            ("pl", "Artysta", "Subskrybuj"), ("pt", "Artista", "Subscrever"), ("ru", "Исполнитель", "Подписаться"),
            ("sv", "Artist", "Prenumerera"), ("tr", "Sanatçı", "Abone Ol"), ("uk", "Виконавець", "Підписатися"),
        ]
    )
    func artistAndSubscribe(locale: String, artist: String, subscribePrefix: String) {
        #expect(Self.runtimeValue("Artist", locale) == artist)
        let title = Self.subscribeTitle(locale)
        #expect(title.hasPrefix(subscribePrefix))
        #expect(title.contains("34.6M"))
    }

    @Test(
        "Catalog and runtime bundles agree on representative strings",
        arguments: [
            ("id", "Home", "Beranda"), ("id", "Search", "Cari"), ("id", "Explore", "Jelajah"), ("id", "Library", "Pustaka"),
            ("id", "Hide lyrics explanation", "Sembunyikan penjelasan lirik"), ("id", "Subscribe %@", "Berlangganan %@"),
            ("fr", "Account", "Compte"), ("fr", "Content Language", "Langue du contenu"), ("fr", "About", "À propos"),
            ("fr", "Updates", "Mises à jour"), ("fr", "Command Bar", "Barre de commandes"), ("fr", "Lyrics", "Paroles"),
            ("ja", "Home", "ホーム"), ("ja", "Search", "検索"), ("ja", "Explore", "探索"), ("ja", "Library", "ライブラリ"),
            ("ja", "Playlist", "プレイリスト"), ("ja", "Video", "動画"), ("ja", "Sign In", "サインイン"), ("ja", "Sign Out", "サインアウト"),
            ("ja", "Lyrics", "歌詞"), ("ja", "Hide lyrics explanation", "歌詞の説明を非表示"), ("ja", "Subscribe %@", "登録 %@"),
        ]
    )
    func catalogMatchesRuntime(locale: String, key: String, value: String) {
        #expect(Self.catalogValue(key, locale) == value)
        #expect(Self.runtimeValue(key, locale) == value)
    }

    @Test(
        "Runtime bundles resolve feature strings",
        arguments: [
            ("fr", "Signed in to YouTube", "Connecté à YouTube"), ("id", "Signed in to YouTube", "Sudah masuk ke YouTube"),
            ("ja", "Signed in to YouTube", "YouTube にサインイン済み"), ("ko", "Signed in to YouTube", "YouTube에 로그인됨"),
            ("ar", "Smart Shuffle", "الخلط الذكي"), ("de", "Smart Shuffle", "Intelligentes Mischen"),
            ("es", "Smart Shuffle", "Aleatorio inteligente"), ("fr", "Smart Shuffle", "Lecture aléatoire intelligente"),
            ("id", "Smart Shuffle", "Acak Cerdas"), ("it", "Smart Shuffle", "Shuffle intelligente"), ("ja", "Smart Shuffle", "スマートシャッフル"),
            ("ko", "Smart Shuffle", "스마트 셔플"), ("nl", "Smart Shuffle", "Slimme shuffle"), ("pl", "Smart Shuffle", "Inteligentne losowanie"),
            ("pt", "Smart Shuffle", "Aleatório inteligente"), ("ru", "Smart Shuffle", "Умное перемешивание"),
            ("sv", "Smart Shuffle", "Smart blandning"), ("tr", "Smart Shuffle", "Akıllı Karıştırma"),
            ("uk", "Smart Shuffle", "Розумне перемішування"), ("zh-Hans", "Smart Shuffle", "智能随机播放"), ("zh-Hant", "Smart Shuffle", "智慧隨機播放"),
            ("zh-Hans", "Playlist", "播放列表"), ("zh-Hant", "Playlist", "播放清單"), ("zh-Hans", "Search", "搜索"), ("zh-Hant", "Search", "搜尋"),
            ("zh-Hans", "Video", "视频"), ("zh-Hant", "Video", "影片"), ("zh-Hans", "Sign In", "登录"), ("zh-Hant", "Sign In", "登入"),
            ("de", "Move Up", "Nach oben"), ("de", "Add to Sidebar", "Zur Seitenleiste hinzufügen"),
            ("fr", "Romanize Lyrics", "Romaniser les paroles"),
            ("fr", "Show romanized text (romaji, pinyin, etc.) below non-Latin lyrics", "Afficher le texte romanisé (romaji, pinyin, etc.) sous les paroles non latines"),
            ("ja", "Liked Music", "高く評価した曲"), ("ko", "Explore", "둘러보기"), ("ko", "Library", "보관함"), ("ko", "Listening History", "감상 기록"),
            ("ar", "New Chat", "محادثة جديدة"), ("de", "Ask Gemini", "Gemini fragen"), ("de", "Ask about this video...", "Frag etwas zu diesem Video…"),
            ("de", "Ask anything about this video...", "Frag alles über dieses Video…"), ("fr", "Send", "Envoyer"),
            ("ko", "Try asking:", "이렇게 질문해 보세요:"), ("ko", "YouTube response: %@", "YouTube 응답: %@"), ("tr", "Sending…", "Gönderiliyor…"),
        ]
    )
    func runtimeStrings(locale: String, key: String, value: String) {
        #expect(Self.runtimeValue(key, locale) == value)
    }

    @Test("Interpolated keys resolve with reordered placeholders")
    func interpolation() throws {
        let german = try #require(AppLocalization.bundle(forLocalization: "de"))
        let japanese = try #require(AppLocalization.bundle(forLocalization: "ja"))
        let (de, ja) = (Locale(identifier: "de"), Locale(identifier: "ja"))
        let (shelf, jaShelf) = ("Alben", "アルバム")
        let status: Int32 = -50

        #expect(String(localized: "Scroll \(shelf) left", bundle: german, locale: de) == "Alben nach links scrollen")
        #expect(String(localized: "Scroll \(shelf) right", bundle: german, locale: de) == "Alben nach rechts scrollen")
        #expect(String(localized: "Couldn't install the audio I/O proc (\(status)).", bundle: german, locale: de)
            == "Der Audio-I/O-Proc konnte nicht installiert werden (-50).")
        #expect(String(localized: "Scroll \(jaShelf) left", bundle: japanese, locale: ja) == "アルバム を左にスクロール")
        #expect(String(localized: "Sign in to use \(jaShelf)", bundle: japanese, locale: ja) == "アルバム を使用するにはサインインしてください")
        #expect(String(localized: "Jump to chapter: \(jaShelf)", bundle: japanese, locale: ja) == "チャプターへ移動：アルバム")
        #expect(Self.catalogValue("Scroll %@ left", "de") == "%1$@ nach links scrollen")
        #expect(Self.catalogValue("Scroll %@ right", "ja") == "%1$@ を右にスクロール")
        #expect(Self.catalogValue("Couldn't install the audio I/O proc (%d).", "de")?.contains("%d") == true)

        let arabic = String(format: Self.runtimeValue("You asked: %@", "ar"), locale: Locale(identifier: "ar"), "محتوى تجريبي")
        #expect(arabic.hasPrefix("لقد سألت:"))
    }

    @Test("Language override applies only to Kaset bundles and clears back to the base bundle")
    func languageOverride() throws {
        defer { AppLocalization.setLanguage(nil) }
        let framework = try #require(Bundle.allFrameworks.first { ![AppLocalization.baseBundle.bundleURL, Bundle.main.bundleURL].contains($0.bundleURL) })

        AppLocalization.setLanguage("ko")
        #expect(AppLocalization.localizedString(forKey: "Home") == "홈")
        #expect(AppLocalization.lookupBundle(for: AppLocalization.baseBundle).bundleURL == AppLocalization.bundle.bundleURL)
        #expect(AppLocalization.lookupBundle(for: framework) === framework)

        AppLocalization.setLanguage("en")
        #expect(AppLocalization.localizedString(forKey: "Home") == "Home")
        #expect(AppLocalization.localizedString(forKey: "Listening History") == "Listening History")

        AppLocalization.setLanguage(nil)
        #expect(AppLocalization.bundle.bundleURL == AppLocalization.baseBundle.bundleURL)
    }
}
