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
    /// A book keeps the names it was made with, whatever the app speaks today.
    @Test func monthsAreShortInEveryLanguage() {
        #expect(["July", "Juli", "Červenec", "července", "Červen", "June"].map(shortMonth) == ["Jul", "Jul", "Čvc", "čvc", "Čvn", "Jun"])
        #expect(["März", "Květen", "Mai", "Lisbon"].map(shortMonth) == ["Mär", "Kvě", "Mai", "Lisbon"])
    }
    @Test func withoutALanguageOfItsOwnItIsEnglish() { #expect(appLanguage == "en" && monthNames[6] == "July" && monthTitle(year: 2025, month: 7) == "July 2025") }
}
