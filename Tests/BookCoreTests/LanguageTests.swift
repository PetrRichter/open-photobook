@testable import BookCore
import Foundation
import Testing

@Suite struct DatesInOtherLanguages {
    private func day(_ month: Int, _ day: Int) -> Date { Calendar.current.date(from: DateComponents(year: 2025, month: month, day: day, hour: 12))! }

    @Test func daysAreWrittenAsPeopleWriteThem() {
        #expect(["en", "de", "cs"].map { days(day(7, 3), day(7, 3), in: $0) } == ["3 July", "3. Juli", "3. července"])
        #expect(["en", "de", "cs"].map { days(day(7, 3), day(7, 9), in: $0) } == ["3–9 July", "3.–9. Juli", "3.–9. července"])
        #expect(["en", "de", "cs"].map { days(day(6, 30), day(7, 2), in: $0) } == ["30 June – 2 July", "30. Juni – 2. Juli", "30. června – 2. července"])
    }
    @Test func frenchDaysBeginWithTheFirst() {
        #expect(days(day(7, 3), day(7, 3), in: "fr") == "3 juillet" && days(day(7, 1), day(7, 1), in: "fr") == "1er juillet" && days(day(8, 21), day(8, 21), in: "fr") == "21 août")
        #expect(days(day(7, 3), day(7, 9), in: "fr") == "3–9 juillet" && days(day(7, 1), day(7, 9), in: "fr") == "1er–9 juillet")
        #expect(days(day(6, 30), day(7, 1), in: "fr") == "30 juin – 1er juillet")
    }
    @Test func italianDays() {
        #expect(days(day(7, 1), day(7, 1), in: "it") == "1 luglio" && days(day(7, 3), day(7, 9), in: "it") == "3–9 luglio" && days(day(6, 30), day(7, 2), in: "it") == "30 giugno – 2 luglio")
    }
    /// "de" stands before the month and before the year.
    @Test func spanishDays() {
        #expect(days(day(7, 1), day(7, 1), in: "es") == "1 de julio" && days(day(7, 3), day(7, 9), in: "es") == "3–9 de julio" && days(day(6, 30), day(7, 2), in: "es") == "30 de junio – 2 de julio")
        #expect(dated("3–9 de julio", "2025", in: "es") == "3–9 de julio de 2025" && dated("3–9 July", "2025") == "3–9 July 2025")
        #expect(["3–9 de julio", "30 de junio – 2 de julio", "Julio", "5 de Mayo", "Viaje de Ana", "3–9 July", "30. června – 2. července"].map(shortDate) == ["3–9 jul", "30 jun – 2 jul", "Jul", "5 May", "Viaje de Ana", "3–9 Jul", "30. čvn – 2. čvc"])
    }
    /// A book keeps the names it was made with, whatever the app speaks today.
    @Test func monthsAreShortInEveryLanguage() {
        #expect(["July", "Juli", "Červenec", "července", "Červen", "June"].map(shortMonth) == ["Jul", "Jul", "Čvc", "čvc", "Čvn", "Jun"])
        #expect(["März", "Květen", "Mai", "Lisbon"].map(shortMonth) == ["Mär", "Kvě", "Mai", "Lisbon"])
        #expect(["juillet", "Juillet", "juin", "Janvier", "Février", "Mars", "Avril", "août", "Septembre", "décembre"].map(shortMonth) == ["juil", "Juil", "juin", "Janv", "Févr", "Mars", "Avr", "août", "Sept", "déc"])
        #expect(["luglio", "Luglio", "giugno", "Gennaio", "agosto", "Novembre"].map(shortMonth) == ["lug", "Lug", "giu", "Gen", "ago", "Nov"])
        #expect(["enero", "Septiembre", "diciembre"].map(shortMonth) == ["ene", "Sep", "dic"])
    }
    @Test func withoutALanguageOfItsOwnItIsEnglish() { #expect(appLanguage == "en" && monthNames[6] == "July" && monthTitle(year: 2025, month: 7) == "July 2025") }
}

/// The strings files themselves: `Languages/check.py` finds what is missing, this reads some of them as the app does.
@Suite struct WordsInOtherLanguages {
    /// A folder of a language is a bundle that speaks only this one.
    private func bundle(_ language: String) throws -> Bundle {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try #require(Bundle(url: root.appending(path: "Languages/\(language).lproj")))
    }
    private func photos(_ count: Int, _ language: String) throws -> String { String(localized: "\(count) photos", bundle: try bundle(language), locale: locale(language)) }
    private func needed(_ count: Int, _ language: String) throws -> String { String(localized: "\(count) more pages needed", bundle: try bundle(language), locale: locale(language)) }
    private func book(_ chapters: Int, _ photos: Int, _ pages: Int, _ language: String) throws -> String { String(localized: "\(chapters) chapters, \(photos) photos, about \(pages) pages", bundle: try bundle(language), locale: locale(language)) }

    /// Only a Mac set to American English gets American spelling; every other English is that of the code.
    @Test func americansGetTheirSpelling() throws {
        let words = try bundle("en-US")
        #expect(String(localized: "Automatic Colour", bundle: words) == "Automatic Color" && String(localized: "Favourite", bundle: words) == "Favorite")
        #expect(String(localized: "Cancel", bundle: words) == "Cancel", "what is spelled the same is taken from the code")
        let all = ["en", "en-US", "de", "cs", "fr", "it", "es"]
        func chosen(_ wishes: [String]) -> String? { Bundle.preferredLocalizations(from: all, forPreferences: wishes).first }
        #expect(chosen(["en-US", "de"]) == "en-US")
        #expect(chosen(["de-CH", "en-US"]) == "de")
        for english in ["en", "en-GB", "en-AU"] { #expect(chosen([english]) == "en", "\(english)") }
    }

    /// Nothing is one thing in French, and a round million needs "de".
    @Test func frenchCounts() throws {
        #expect(try [0, 1, 2, 24].map { try photos($0, "fr") } == ["0 photo", "1 photo", "2 photos", "24 photos"])
        #expect(try photos(1_000_000, "fr").hasSuffix("de photos"))
        #expect(try needed(1, "fr") == "Il manque 1 page" && needed(6, "fr") == "Il manque 6 pages" && book(1, 80, 24, "fr") == "1 chapitre, 80 photos, environ 24 pages")
    }
    @Test func frenchSentences() throws {
        let words = try bundle("fr"), name = "Juillet", page = 1, least = 26
        #expect(String(localized: "Delete “\(name)”?", bundle: words) == "Supprimer «\u{A0}Juillet\u{A0}»\u{A0}?")
        #expect(String(localized: "Make Pages for \(name)", bundle: words) == "Créer les pages\u{A0}: Juillet", "a name stands after a colon")
        #expect(String(localized: "All of \(name)", bundle: words) == "Tout\u{A0}: Juillet")
        #expect(String(localized: "\(page) of \(least) pages", bundle: words) == "1 sur 26 pages", "the noun belongs to the second number")
    }
    @Test func italianCounts() throws {
        #expect(try [0, 1, 2, 24].map { try book($0, 3, 1, "it") } == ["0 capitoli, 3 foto, circa 1 pagina", "1 capitolo, 3 foto, circa 1 pagina", "2 capitoli, 3 foto, circa 1 pagina", "24 capitoli, 3 foto, circa 1 pagina"])
        #expect(try photos(1_000_000, "it").hasSuffix("di foto"))
        #expect(try needed(1, "it") == "Manca 1 pagina" && needed(6, "it") == "Mancano 6 pagine")
    }
    @Test func italianSentences() throws {
        let words = try bundle("it"), name = "Luglio", page = 1, least = 26
        #expect(String(localized: "Delete “\(name)”?", bundle: words) == "Eliminare “Luglio”?")
        #expect(String(localized: "Make Pages for \(name)", bundle: words) == "Crea pagine: Luglio")
        #expect(String(localized: "All of \(name)", bundle: words) == "Tutto: Luglio")
        #expect(String(localized: "\(page) of \(least) pages", bundle: words) == "1 su 26 pagine", "the noun belongs to the second number")
    }
    @Test func spanishCounts() throws {
        #expect(try [0, 1, 2, 24].map { try photos($0, "es") } == ["0 fotos", "1 foto", "2 fotos", "24 fotos"])
        #expect(try photos(1_000_000, "es").hasSuffix("de fotos"))
        #expect(try needed(1, "es") == "Falta 1 página" && needed(6, "es") == "Faltan 6 páginas" && book(1, 80, 24, "es") == "1 capítulo, 80 fotos, aprox. 24 páginas")
    }
    @Test func spanishSentences() throws {
        let words = try bundle("es"), name = "Julio"
        #expect(String(localized: "Delete “\(name)”?", bundle: words) == "¿Eliminar “Julio”?")
        #expect(String(localized: "Make Pages for \(name)", bundle: words) == "Crear páginas: Julio")
        #expect(String(localized: "All of \(name)", bundle: words) == "Todo: Julio")
    }
}
