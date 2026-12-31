import Foundation

enum SearchMetadata {
    private static let unitSeconds: [TimeInterval: Set<String>] = [
        1: [
            "s", "sec", "secs", "second", "seconds", "ثانية", "ثوان", "ثواني", "sek", "sekunde", "sekunden", "seg",
            "segundo", "segundos", "seconde", "secondes", "detik", "secondo", "secondi", "초", "seconden", "sekunda",
            "sekundy", "sekund", "сек", "секунда", "секунды", "секунд", "sekunder", "sn", "saniye", "секунди",
        ],
        60: [
            "m", "min", "mins", "minute", "minutes", "دقيقة", "دقائق", "minuten", "minuto", "minutos", "menit", "minuti",
            "분", "minuut", "minuta", "minuty", "minut", "мин", "минута", "минуты", "минут", "minuter", "dk", "dakika",
            "хв", "хвилина", "хвилини", "хвилин",
        ],
        3600: [
            "h", "hr", "hrs", "hour", "hours", "ساعة", "ساعات", "std", "stunde", "stunden", "hora", "horas", "heure",
            "heures", "jam", "ora", "ore", "시간", "uur", "uren", "godzina", "godziny", "godzin", "час", "часа",
            "часов", "timme", "timmar", "saat", "год", "година", "години", "годин",
        ],
    ]

    private static let relativeDatePrefixes = ["منذ ", "قبل ", "vor ", "hace ", "il y a ", "há "]

    private static let relativeDateSuffixes = [" ago", " lalu", " fa", " 전", " geleden", " temu", " назад", " sedan", " önce", " тому"]

    private static let monthNames: Set = [
        "jan", "january", "يناير", "januar", "enero", "janvier", "januari", "gennaio",
        "feb", "february", "فبراير", "februar", "febrero", "février", "fevrier", "februari", "febbraio",
        "mar", "march", "مارس", "märz", "maerz", "marzo", "mars", "maret", "marzec", "março",
        "apr", "april", "أبريل", "ابريل", "abril", "avril", "aprile", "kwiecień", "kwiecien", "апрель", "квітень",
        "may", "مايو", "mai", "mayo", "mei", "maggio", "maj", "май", "mayıs", "mayis", "травень",
        "jun", "june", "يونيو", "juni", "junio", "juin", "giugno", "czerwiec", "junho", "июнь", "haziran", "червень",
        "jul", "july", "يوليو", "juli", "julio", "juillet", "luglio", "lipiec", "julho", "июль", "temmuz", "липень",
        "aug", "august", "أغسطس", "اغسطس", "agosto", "août", "aout", "agustus", "augustus", "sierpień", "sierpien",
        "август", "augusti", "ağustos", "agustos", "серпень",
        "sep", "sept", "september", "سبتمبر", "septiembre", "septembre", "settembre", "wrzesień", "wrzesien",
        "setembro", "сентябрь", "eylül", "eylul", "вересень",
        "oct", "okt", "october", "أكتوبر", "اكتوبر", "oktober", "octubre", "octobre", "ottobre", "październik",
        "pazdziernik", "outubro", "октябрь", "ekim", "жовтень",
        "nov", "november", "نوفمبر", "noviembre", "novembre", "listopad", "ноябрь", "kasım", "kasim", "листопад",
        "dec", "dez", "december", "ديسمبر", "diciembre", "décembre", "decembre", "desember", "dicembre", "grudzień",
        "grudzien", "dezembro", "декабрь", "aralık", "aralik", "грудень", "maart",
        "stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca", "lipca", "sierpnia", "września", "wrzesnia",
        "października", "pazdziernika", "listopada", "grudnia",
        "января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря",
        "січня", "лютого", "березня", "квітня", "травня", "червня", "липня", "серпня", "вересня", "жовтня", "листопада", "грудня",
    ]

    private static let nonArtistPatterns = [
        #"^\s*\d+(?:[.,]\d+)?\s*(?:seconds?|secs?|minutes?|mins?|hours?|hrs?)\s*$"#,
        #"^\s*\d+\s*(?:seconds?|secs?|minutes?|mins?|hours?|hrs?|days?|weeks?|months?|years?|[smhdwy])\s+ago\s*$"#,
        #"^\s*(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?\s+\d{1,2}(?:,\s*\d{4})?\s*$"#,
        #"^\s*(?:\d{4}|\d{4}-\d{1,2}-\d{1,2})\s*$"#,
    ]

    static func components(_ text: String) -> [String] {
        text.replacingOccurrences(of: "·", with: "•")
            .split(separator: "•")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func durationSeconds(_ text: String) -> TimeInterval? {
        if let seconds = ParsingHelpers.parseDuration(text) {
            return seconds
        }
        guard let (number, unit) = Self.leadingNumberAndUnit(text) else { return nil }
        let parts = unit.split(separator: " ", maxSplits: 1).map(String.init)
        guard let name = parts.first, let multiplier = Self.unitSeconds.first(where: { $0.value.contains(name) })?.key else { return nil }
        guard parts.count == 2 else { return number * multiplier }
        return Self.durationSeconds(parts[1]).map { number * multiplier + $0 }
    }

    static func looksLikePublishedDate(_ text: String) -> Bool {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.contains(where: { $0.wholeNumberValue != nil }) else { return false }
        let words = Set(normalized.split { !$0.isLetter }.map(String.init))
        return Self.relativeDatePrefixes.contains(where: normalized.hasPrefix)
            || Self.relativeDateSuffixes.contains(where: normalized.hasSuffix)
            || normalized.split { $0.wholeNumberValue == nil }.contains { ParsingHelpers.isYear($0.compactMap(\.wholeNumberValue).map(String.init).joined()) }
            || normalized.range(of: #"^\s*\d{1,4}[./-]\d{1,2}(?:[./-]\d{1,4})?\s*$"#, options: .regularExpression) != nil
            || (normalized.contains("월") && normalized.contains("일"))
            || !words.isDisjoint(with: Self.monthNames)
    }

    static func isNonArtist(_ text: String) -> Bool {
        SearchContentKind(label: text) != nil
            || ParsingHelpers.parseDuration(text) != nil
            || ParsingHelpers.hasLocalizedCountUnit(text)
            || self.nonArtistPatterns.contains { text.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    static func playbackProgress(_ value: JSON) -> Double {
        guard let raw = value.double else { return 0 }
        return raw > 1 ? min(raw / 100, 1) : max(0, min(raw, 1))
    }

    private static func leadingNumberAndUnit(_ text: String) -> (Double, String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var number = ""
        var index = trimmed.startIndex
        while index < trimmed.endIndex {
            let character = trimmed[index]
            if let digit = character.wholeNumberValue {
                number += String(digit)
            } else if !number.isEmpty, !number.contains("."), ".,٫".contains(character) {
                number += "."
            } else if !(number.isEmpty && character.isWhitespace) {
                break
            }
            index = trimmed.index(after: index)
        }
        let unit = trimmed[index...].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).lowercased()
        guard let value = Double(number), !unit.isEmpty else { return nil }
        return (value, unit)
    }
}
