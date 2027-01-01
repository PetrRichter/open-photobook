import Foundation

/// A book that is not a year: a trip, some albums, a span of days. It has chapters where a year has months; they are numbered from 1,
/// and `number` stands wherever a year's book has its year.
public struct OwnBook: Codable, Hashable, Identifiable, Sendable {
    /// Where the photos of a chapter come from.
    public struct Chapter: Codable, Hashable, Sendable {
        public internal(set) var name: String
        /// nil is the whole library.
        public internal(set) var album: String?
        /// Only photos taken from here on, and before there; nil is no limit.
        public internal(set) var from: Date?, to: Date?
        public init(name: String, album: String?, from: Date? = nil, to: Date? = nil) {
            self.name = name.trimmingCharacters(in: .whitespacesAndNewlines); self.album = album; self.from = from; self.to = to
        }
        /// Everything but its name.
        public var photos: Photos { Photos(album: album, from: from, to: to) }
        public struct Photos: Hashable, Sendable { let album: String?, from, to: Date? }
        public func takes(_ photo: Photo, clocks: Clocks = .home) -> Bool { let date = clocks.date(photo); return date >= from ?? .distantPast && date < to ?? .distantFuture }
    }
    /// Clear of every year, and small enough for `fixedID`.
    public static let numbers = 10_000...65_535

    public let number: Int
    public internal(set) var name: String
    /// Their numbers name files and make ids, so chapters are only added at the end and changed, never taken away or put in another order.
    public internal(set) var chapters: [Chapter]
    public var id: Int { number }

    public init(number: Int, name: String, chapters: [Chapter]) { self.number = number; self.name = name; self.chapters = chapters }

    /// "3–9 July 2025" or "28 December 2025 – 3 January 2026", for a book without a name.
    public static func name(from: Date, to: Date) -> String { format(from, "y") == format(to, "y") ? dated(days(from, to), format(to, "y")) : span(from, to) }

    /// One chapter for each album, in the order they were taken, those without a date last; a single album is divided by its days, when it has several.
    /// Empty albums are left out. `dividesOne`: false for chapters that join others in a book.
    public static func chapters(of albums: [(id: String, name: String, photos: [Photo])], clocks: Clocks = .home, dividesOne: Bool = true) -> [Chapter] {
        func first(_ photos: [Photo]) -> Date { photos.filter { $0.date != .distantPast }.map(clocks.date).min() ?? .distantFuture }
        let full = albums.filter { !$0.photos.isEmpty }.map { ($0, first: first($0.photos)) }.sorted { $0.first < $1.first }.map(\.0)
        if full.count == 1, dividesOne {
            let days = chapters(byDate: full[0].photos, album: full[0].id, clocks: clocks)
            if days.count > 1 { return days }
        }
        return full.map { Chapter(name: $0.name, album: $0.id) }
    }

    /// A chapter for each day with photos. When that makes more than 14, one for each week, then month, then year.
    /// Together they cover all the time from `from` to `to`, so a photo that is added later has its place too.
    public static func chapters(byDate photos: [Photo], album: String? = nil, from: Date? = nil, to: Date? = nil, clocks: Clocks = .home, calendar: Calendar = bookCalendar) -> [Chapter] {
        let dates = photos.filter { $0.date != .distantPast }.map(clocks.date).sorted()  // that is what a photo without a date has
        for unit in [Calendar.Component.day, .weekOfYear, .month, .year] {
            var groups: [(start: Date, end: Date, first: Date, last: Date)] = []
            for date in dates {
                if let last = groups.indices.last, date < groups[last].end { groups[last].last = date; continue }
                let time = calendar.dateInterval(of: unit, for: date) ?? DateInterval(start: date, end: .distantFuture)
                groups.append((time.start, time.end, date, date))
            }
            if groups.count > 14, unit != .year { continue }
            func names(withYear: Bool) -> [String] {
                groups.map { group in
                    let name = switch unit { case .month: monthNames[calendar.component(.month, from: group.first) - 1]; case .year: format(group.first, "y"); default: days(group.first, group.last) }
                    return withYear && unit != .year ? dated(name, format(group.first, "y")) : name
                }
            }
            let short = names(withYear: false), names = Set(short).count == short.count ? short : names(withYear: true)
            return groups.indices.map { i in
                Chapter(name: names[i], album: album, from: i == 0 ? from : groups[i].start, to: i == groups.count - 1 ? to : groups[i + 1].start)
            }
        }
        return []
    }
}

/// Months short, and in Spanish without the "de" after the day. Other words stay as they are.
func shortDate(_ name: String) -> String {
    let words = name.split(separator: " ").map(String.init)
    let isOf = { (i: Int) in words[i] == "de" && i > 0 && i + 1 < words.count && words[i - 1].last!.isNumber && shortMonth(words[i + 1]) != words[i + 1] }
    return words.indices.filter { !isOf($0) }.map { shortMonth(words[$0]) }.joined(separator: " ")
}

extension YearBook {
    /// The year, or the name of a book of its own.
    public var title: String { own?.name ?? String(year) }
    /// The same as a file's name.
    public var fileName: String {
        let name = title.replacing(#/[\/:]/#, with: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return name.isEmpty ? String(localized: "Book") : String(name.prefix(100))
    }
    /// The months, or a book's chapters.
    public var numbers: ClosedRange<Int> { Self.numbers(of: own) }
    public static func numbers(of own: OwnBook?) -> ClosedRange<Int> { 1...max(own?.chapters.count ?? 12, 1) }
    public func name(_ number: Int) -> String {
        guard let own else { return monthNames.indices.contains(number - 1) ? monthNames[number - 1] : "" }
        return own.chapters.indices.contains(number - 1) ? own.chapters[number - 1].name : ""
    }
    /// For where there is little room: "Jul", "3–9 Jul"; also for "3–9 de julio".
    public func shortName(_ number: Int) -> String { shortDate(name(number)) }

    /// The cover's title and spine go along as long as they are the name.
    public mutating func rename(to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let old = own?.name, !name.isEmpty, name != old else { return }
        own?.name = name
        if unreadable.contains(.cover) { return }
        if cover.title == old { cover.title = name }
        if cover.spine == old { cover.spine = name }
    }
    /// The title on its first page goes along as long as it is the name.
    public mutating func renameChapter(_ number: Int, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines), old = self.name(number)
        guard own?.chapters.indices.contains(number - 1) == true, !name.isEmpty, name != old else { return }
        own?.chapters[number - 1].name = name
        guard let at = months.firstIndex(where: { $0.month == number }), let first = months[at].pages.first, first.style == .month, first.title == old else { return }
        months[at].pages[0].title = name
    }
    /// At the end, so that all others keep their numbers.
    public mutating func addChapters(_ new: [OwnBook.Chapter]) { own?.chapters += new }
    /// Takes the photos of a chapter from another album or other days. Its name and its pages stay.
    public mutating func takeChapter(_ number: Int, from new: OwnBook.Chapter) {
        guard let own, own.chapters.indices.contains(number - 1) else { return }
        let chapter = OwnBook.Chapter(name: own.chapters[number - 1].name, album: new.album, from: new.from, to: new.to)
        self.own?.chapters[number - 1] = chapter
    }
}
