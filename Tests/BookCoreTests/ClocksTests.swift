import Foundation
import Testing
@testable import BookCore

private let zurich = TimeZone(identifier: "Europe/Zurich")!, auckland = TimeZone(identifier: "Pacific/Auckland")!
private func moment(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
/// The day somebody at home in this zone reads off the date.
private func day(_ time: String, longitude: Double, home: TimeZone) -> [Int] {
    let photo = Photo(id: "x", width: 4, height: 3, date: moment(time))
    var clocks = Clocks(), calendar = Calendar(identifier: .gregorian)
    clocks.set(photo, longitude: longitude, home: home); calendar.timeZone = home
    let parts = calendar.dateComponents([.month, .day], from: clocks.date(photo))
    return [parts.month!, parts.day!]
}

@Suite struct ClockTimes {
    @Test func aPhotoBelongsToTheDayWhereItWasTaken() {
        #expect(day("2025-07-06T03:00:00Z", longitude: -122.4, home: zurich) == [7, 5], "eight in the evening in San Francisco")
        #expect(day("2026-01-01T00:00:00Z", longitude: -74, home: zurich) == [12, 31], "seven in the evening in New York")
        #expect(day("2025-04-10T22:30:00Z", longitude: 139.7, home: TimeZone(identifier: "America/New_York")!) == [4, 11], "half past seven in the morning in Tokyo")
        #expect(day("2025-02-02T04:00:00Z", longitude: -157.8, home: auckland) == [2, 1], "from New Zealand to Hawaii")
    }

    @Test func nearHomeTheMacsOwnTimeIsRight() {
        #expect(day("2025-06-30T22:30:00Z", longitude: 8.5, home: zurich) == [7, 1], "half past midnight at home, though the sun is an hour behind")
        #expect(day("2025-06-30T22:30:00Z", longitude: -9.2, home: zurich) == [7, 1], "western Spain has the same clocks")
        #expect(day("2025-01-01T11:30:00Z", longitude: -172, home: TimeZone(identifier: "Pacific/Apia")!) == [1, 2], "at home in Samoa")
        #expect(Clocks.shift(longitude: -122, at: .distantPast, home: zurich) == 0, "no date is no date")
    }

    @Test func aDayIsNamedByTheClocksThere() {
        // As far from this Mac as can be, wherever that is.
        let here = Double(TimeZone.current.secondsFromGMT(for: t0)) / 3600, noon = bookCalendar.startOfDay(for: t0).addingTimeInterval(12 * 3600)
        let west = here - 9, evening = Photo(id: "far", width: 4000, height: 3000, date: noon.addingTimeInterval(-9 * 3600))  // 3 in the morning here, 6 in the evening there
        guard west > -11 else { return }
        var clocks = Clocks()
        clocks.set(evening, longitude: west * 15)
        #expect(clocks.date(evening) == evening.date.addingTimeInterval(-9 * 3600))
        let near = Photo(id: "near", width: 4000, height: 3000, date: noon)
        #expect(tripTitle("Rome", [near]) == "Rome · 1 July" && tripTitle("Coast", [evening], clocks: clocks) == "Coast · 30 June")
        #expect(OwnBook.chapters(byDate: [near, evening], clocks: clocks).map(\.name) == ["30 June", "1 July"])
        let chapter = OwnBook.Chapter(name: "1 July", album: nil, from: bookCalendar.startOfDay(for: t0), to: nil)
        #expect(chapter.takes(near, clocks: clocks) && !chapter.takes(evening, clocks: clocks) && chapter.takes(evening))
        #expect(PageFacts(.caption, [PhotoFacts(date: evening.date, longitude: west * 15)]).date(in: "en") == "30 June 2025")
    }
}

@Suite struct BookCalendar {
    /// The months of this Mac may be others, and there may be thirteen of them.
    @Test func monthsAreTheTwelveOfTheBook() {
        #expect(bookCalendar.identifier == .gregorian && bookCalendar.firstWeekday == Calendar.current.firstWeekday)
        var hebrew = Calendar(identifier: .hebrew); hebrew.timeZone = .current
        // Day by day through a year with a leap month there.
        let days = (0..<400).map { Date(timeIntervalSince1970: 1_704_110_400 + Double($0) * 86_400) }
        #expect(Set(days.map { hebrew.component(.month, from: $0) }).contains(13))
        let photos = days.enumerated().map { Photo(id: "\($0)", width: 4, height: 3, date: $1) }
        #expect(OwnBook.chapters(byDate: photos.dropLast(40)).map(\.name) == monthNames)
        #expect(monthNames.first == "January" && monthNames.count == 12)
        #expect(format(days[250], "MMMM y") == "September 2024")
    }
}
