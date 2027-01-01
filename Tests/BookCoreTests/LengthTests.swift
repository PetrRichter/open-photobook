import Foundation
import Testing
@testable import BookCore

private func photo(_ id: String, _ month: Int, _ day: Int, _ minute: Int = 0, wide: Bool = true) -> Photo {
    let date = bookCalendar.date(from: DateComponents(year: 2025, month: month, day: day, hour: 8, minute: minute))!
    return Photo(id: id, width: wide ? 4000 : 3000, height: wide ? 3000 : 4000, date: date)
}
/// Spread over these days, some minutes apart, every fourth one upright. Always the same.
private func photos(_ name: String, _ count: Int, month: Int = 7, days: ClosedRange<Int>) -> [Photo] {
    (0..<count).map { i in photo("\(name)\(i)", month, days.lowerBound + i * days.count / count, (i * 37) % 600, wide: i % 4 != 3) }
}
private func quality(_ sources: [Source]) -> [String: Double] {
    var all: [String: Double] = [:]
    for (i, photo) in sources.flatMap(\.photos).enumerated() { all[photo.id] = Double((i * 7919) % 101) / 100 }
    return all
}
/// Title and photos of every page.
private func words(_ book: MonthBook) -> [String] { book.pages.map { page in "\(page.title)|" + page.placed.map(\.id).joined(separator: " ") } }
private func check(_ words: [String]) -> UInt64 { words.joined(separator: "\n").utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }
private func placed(_ book: MonthBook) -> [String] { book.pages.flatMap(\.placed).map(\.id) }

/// Months of every kind, as they were filled before anybody could wish for a number of pages.
private enum Made: String, CaseIterable {
    case byDate, fewByDate, trips, tripsWithoutOpener, album, day, year
    var sources: [Source] {
        switch self {
        case .byDate: [Source(name: "", photos: photos("a", 130, days: 1...31))]
        case .fewByDate: [Source(name: "", photos: photos("a", 15, days: 4...5))]
        case .trips: [Source(name: "Rome", photos: photos("r", 47, days: 3...9)), Source(name: "Camera Roll", photos: photos("c", 60, days: 1...30)), Source(name: "Lake", photos: photos("l", 9, days: 20...21))]
        case .tripsWithoutOpener: [Source(name: "Zoo", photos: photos("z", 3, days: 6...6)), Source(name: "Camera Roll", photos: photos("c", 3, days: 1...30))]
        case .album: [Source(name: "Alps", photos: photos("p", 83, days: 5...12))]
        case .day: [Source(name: "5 July", photos: photos("d", 11, days: 5...5))]
        case .year: [Source(name: "2025", photos: (1...12).flatMap { photos("y\($0) ", 25 + $0, month: $0, days: 1...28) })]
        }
    }
    var book: YearBook {
        let from = bookCalendar.date(from: DateComponents(year: 2025, month: 1, day: 1))!, to = bookCalendar.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let chapter: OwnBook.Chapter? = switch self {
        case .album: OwnBook.Chapter(name: "Alps", album: "alps")
        case .day: OwnBook.Chapter(name: "5 July", album: nil, from: from, to: to)
        case .year: OwnBook.Chapter(name: "2025", album: nil, from: from, to: to)
        default: nil
        }
        guard let chapter else { return YearBook(cover: Cover(year: 2025)) }
        return YearBook(cover: Cover(year: 12345, name: "Own"), own: OwnBook(number: 12345, name: "Own", chapters: [chapter]))
    }
    var number: Int { book.own == nil ? 7 : 1 }
    /// `length` as wished for; neighbours in a row of nine are the same picture.
    func filled(_ length: Int? = nil) -> MonthBook {
        let sources = sources
        return book.fill(month: number, from: sources, quality: quality(sources), length: length) { a, b in a.id.hasSuffix("8") && b.id == a.id + "1" ? 0 : nil }.book
    }
}

@Suite struct Lengths {
    /// What the app made of these months before there was a wish, taken from it then: how many pages, and their titles and photos in one number.
    @Test func withoutAWishThePagesAreWhatTheyWere() {
        let then: [Made: (pages: Int, all: UInt64)] = [
            .byDate: (14, 6577299796138289943),
            .fewByDate: (4, 12953025635651336515),
            .trips: (16, 6547603212154511234),
            .tripsWithoutOpener: (3, 6042985646332870676),
            .album: (18, 684629886018027964),
            .day: (3, 6944352610143791824),
            .year: (40, 13355721200055379283),
        ]
        // Those are from a Mac on UTC. Where the clocks change in late October, two photos of that month are on other pages.
        let inEurope: UInt64 = 8970184825988746653
        for month in Made.allCases {
            let made = month.filled(), all = words(made)
            #expect(all.count == then[month]?.pages && (check(all) == then[month]?.all || month == .year && check(all) == inEurope), "\(month): \(all.count) \(check(all))")
            #expect(made.length == nil && made.leftOut == nil && made.byHand == nil)
        }
    }

    @Test(arguments: [Made.byDate, .trips, .album, .year]) private func fewerPagesTakeMorePhotosThenLeaveTheWeaker(_ month: Made) {
        let usual = month.filled(), all = Set(placed(usual))
        for length in stride(from: 6, through: usual.pages.count, by: 2) {
            // The year has twelve months, each on a page of its own at least, and one of them opens it.
            let book = month.filled(length), least = month == .year ? 14 : 2, left = Set(book.leftOut?.weaker ?? [])
            #expect(book.pages.count == max(length, least), "\(month), \(length)")
            #expect(Set(placed(book)).union(left) == all && Set(placed(book)).isDisjoint(with: left) && placed(book).count == Set(placed(book)).count)
            #expect(left.isSubset(of: Set(book.aside.map(\.id))))
            #expect(book.pages.allSatisfy { (1...Int(Double(fullestPage) * 1.6)).contains($0.placed.count) })
            // Nobody waits in the tray while there is room.
            if length * 11 > all.count, month != .year { #expect(left.isEmpty, "\(month), \(length): \(left.count)") }
            if length * fullestPage < all.count { #expect(!left.isEmpty) }
        }
    }

    @Test func morePagesHaveFewerPhotosDownToOne() {
        #expect(Made.fewByDate.filled().pages.count <= 6)
        for length in [8, 10, 14, 16] {
            let book = Made.fewByDate.filled(length)
            #expect(book.pages.count == length - (length == 16 ? 1 : 0), "\(length)")
            #expect(placed(book).count == 15 && book.leftOut == nil && book.aside.isEmpty)
        }
        #expect(Made.fewByDate.filled(40).pages.allSatisfy { $0.placed.count == 1 }, "and more there are not")
        #expect(Made.fewByDate.filled(40).pages.count == 15)
        #expect(Made.album.filled(40).pages.count == 40 && Made.trips.filled(60).pages.count == 60)
        #expect(Made.fewByDate.filled(9).pages.count == 10, "a chapter has no odd number of pages")
    }

    /// Trips that need more pages than were wished for, and an odd number of them: the page that comes anyway is for photos that would wait.
    @Test func aPageThatComesAnywayTakesPhotos() {
        let roll = photos("c", 90, days: 1...30)
        let trips = [Source(name: "Rome", photos: photos("r", 10, days: 3...5)), Source(name: "Lake", photos: photos("l", 9, days: 12...13)), Source(name: "Alps", photos: photos("p", 8, days: 20...21))]
        let sources = trips + [Source(name: "Camera Roll", photos: roll)]
        func make(_ sources: [Source], _ length: Int, stay: Set<String> = []) -> MonthBook {
            draft(year: 2025, month: 7, part: nil, sources: sources, aside: [], opener: "r0", wish: Wish(pages: length, stay: stay, quality: quality(sources)))
        }
        for length in [2, 4] {
            let book = make(sources, length), left = book.leftOut?.weaker?.count ?? 0
            #expect(book.pages.count == 6, "the opening page, three trips and two for the rest")
            #expect(left == 90 - 2 * fullestPage && placed(book).count == 117 - left, "\(length): \(left)")
        }
        let loved = Set(roll.prefix(20).map(\.id)), book = make(sources, 4, stay: loved)
        #expect(loved.isSubset(of: Set(placed(book))) && book.pages.count == 6)
        // Where all have a place the fullest page is divided, as ever.
        let few = make(trips + [Source(name: "Camera Roll", photos: Array(roll.prefix(12)))], 4)
        #expect(few.leftOut == nil && few.pages.count == 6 && few.pages.map(\.placed.count).max() == 9)
    }

    @Test func tripsKeepTheirOrderAndTitles() {
        func titles(_ book: MonthBook) -> [String] { book.pages.map(\.title).filter { !$0.isEmpty } }
        for length in [4, 8, 30] { #expect(titles(Made.trips.filled(length)) == titles(Made.trips.filled())) }
    }

    @Test func favouritesAndWhatAHandPutThereStay() throws {
        let source = [Source(name: "Alps", photos: photos("p", 90, days: 1...9))], all = source[0].photos
        // The worst photos of all.
        let worst = Dictionary(uniqueKeysWithValues: all.enumerated().map { ($1.id, $0 % 9 == 4 ? 0.0 : 0.5) }), loved = Set(all.indices.filter { $0 % 9 == 4 }.map { all[$0].id })
        var year = YearBook(cover: Cover(year: 2025))
        func fill(_ length: Int?, _ favourites: Set<String> = []) -> MonthBook { year.fill(month: 7, from: source, quality: worst, favourites: favourites, length: length) { _, _ in nil }.book }
        #expect(!loved.isSubset(of: Set(placed(fill(4)))))
        #expect(loved.isSubset(of: Set(placed(fill(4, loved)))) && fill(4, loved).pages.count == 4)
        #expect(Set(placed(fill(2, Set(all.map(\.id))))).count == 90, "all of them are favourites, so it gets longer")

        year.put(fill(4))
        let left = try #require(year.month(7)?.leftOut?.weaker), photo = try #require(all.first { $0.id == left[0] }), page = try #require(year.month(7)?.pages[1].id)
        year.drop(photo, on: .add(page))
        #expect(year.month(7)?.byHand == [photo.id] && year.month(7)?.leftOut?.weaker?.contains(photo.id) == false)
        #expect(placed(fill(2)).contains(photo.id), "a hand put it there")
        year.drop(photo, on: .loose(7))
        #expect(year.month(7)?.byHand == nil && !placed(fill(2)).contains(photo.id) && !placed(fill(nil)).contains(photo.id), "a hand took it off")
    }

    @Test func everyDayKeepsItsBest() {
        let source = [Source(name: "Alps", photos: photos("p", 200, days: 1...20))], quality = quality(source)
        let book = YearBook(cover: Cover(year: 2025)).fill(month: 7, from: source, quality: quality, length: 6) { _, _ in nil }.book, there = Set(placed(book))
        for (_, day) in Dictionary(grouping: source[0].photos, by: { bookCalendar.startOfDay(for: $0.date) }) {
            let best = day.map { quality[$0.id]! }.max()!
            #expect(day.contains { there.contains($0.id) && quality[$0.id] == best })
        }
    }

    @Test func whatHadNoRoomComesBackWithMorePages() throws {
        let sources = Made.byDate.sources
        var year = YearBook(cover: Cover(year: 2025))
        func make(_ length: Int?) { year.put(year.fill(month: 7, from: sources, quality: quality(sources), length: length) { _, _ in nil }.book) }
        make(nil)
        let usual = words(year.months[0]), byHand = year.months[0].pages[3].placed[0].photo
        year.drop(byHand, on: .loose(7))
        make(4)
        #expect(year.months[0].leftOut?.weaker?.count == 129 - placed(year.months[0]).count && year.months[0].aside.count == 130 - placed(year.months[0]).count)
        make(nil)
        #expect(year.months[0].leftOut == nil && year.months[0].aside.map(\.id) == [byHand.id], "only what a hand took off stays off")
        year.drop(byHand, on: .add(year.months[0].pages[3].id))
        make(nil)
        #expect(words(year.months[0]) == usual)
    }

    // MARK: The whole book

    @Test func theBookIsSharedOutByPhotos() {
        let photos = [1: 400, 2: 100, 3: 100, 5: 3, 7: 0]
        let shares = shares(of: 60, photos: photos)
        #expect(shares.values.reduce(0, +) == 60 && shares[7] == nil && shares[5] == 2 && shares[2] == shares[3])
        #expect((36...42).contains(shares[1]!) && shares.values.allSatisfy { $0 % 2 == 0 })
        #expect(BookCore.shares(of: 60, photos: photos, fixed: [1: 20]).values.reduce(0, +) == 40, "a chapter with a wish of its own keeps it")
        #expect(BookCore.shares(of: 500, photos: [1: 5, 2: 8]) == [1: 6, 2: 8], "more pages than photos there are not")
        #expect(BookCore.shares(of: 2, photos: photos).values.reduce(0, +) == 8, "every chapter begins on a left page")
    }

    @Test func aYearOfFiveThousandPhotosFitsAPrinter() {
        var year = YearBook(cover: Cover(year: 2025)), plain = year
        let months = Dictionary(uniqueKeysWithValues: (1...12).map { ($0, [Source(name: "", photos: photos("m\($0) ", 380 + 6 * $0, month: $0, days: 1...28))]) })
        year.cover.length = 120
        let counts = months.mapValues { $0[0].photos.count }, lengths = year.lengths(photos: counts)
        for n in 1...12 {
            year.put(year.fill(month: n, from: months[n]!, quality: quality(months[n]!), length: lengths[n]) { _, _ in nil }.book)
            plain.put(plain.fill(month: n, from: months[n]!, quality: [:]) { _, _ in nil }.book)
        }
        #expect(plain.pages.count > 400 && year.pages.count == 120)
        #expect((1100...1440).contains(year.pages.flatMap(\.placed).count))
        #expect(PrintProduct.saal28.ownPages.contains(year.pages.count))
    }

    @Test func whatIsSaidBeforehandIsNearWhatIsMade() {
        for month in Made.allCases {
            for length in [nil, 8, 30] {
                let made = month.filled(length), said = month.book.likely(month: month.number, from: month.sources, length: length), pages = made.pages.count + made.pages.count % 2
                #expect(abs(said.pages - pages) <= max(2, pages / 5), "\(month) \(length ?? 0): \(said.pages), made \(pages)")
                #expect(abs(said.left - (made.leftOut?.weaker?.count ?? 0)) <= max(30, month.sources.flatMap(\.photos).count / 10), "\(month) \(length ?? 0): \(said.left)")
            }
        }
        let chapters = [OwnBook.Chapter(name: "Alps", album: "a"), OwnBook.Chapter(name: "Sea", album: "s")]
        let all = [photos("p", 60, days: 1...4), photos("p", 60, days: 1...4) + photos("s", 60, days: 10...13)]
        #expect(likely(chapters, photos: all, length: 30) == Likely(pages: 30, left: 0))
        #expect(likely(chapters, photos: all, length: 4).left > 40)
    }

    // MARK: In the files

    @Test func booksFromBeforeStayAsTheyWere() throws {
        let month = #"{"aside":[{"date":773053200,"height":3000,"id":"tray","width":4000}],"month":2,"pages":[],"year":2025}"#
        let cover = #"{"design":"full","look":"white","spine":"2025","subtitle":"","text":"","title":"2025","year":2025}"#
        func again<Part: Codable>(_ type: Part.Type, _ text: String) throws -> (Part, Bool) {
            let part = try JSONDecoder().decode(type, from: Data(text.utf8))
            let now = try JSONSerialization.jsonObject(with: JSONEncoder().encode(part)) as? NSDictionary, then = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary
            return (part, now == then)
        }
        let (old, isSame) = try again(MonthBook.self, month), (oldCover, coverIsSame) = try again(Cover.self, cover)
        #expect(isSame && old.length == nil && old.leftOut == nil && old.byHand == nil && coverIsSame && oldCover.length == nil)

        // And with everything in it.
        let new = #"{"aside":[{"date":773053200,"height":3000,"id":"tray","width":4000},{"date":773053200,"height":3000,"id":"bill","width":4000}],"byHand":["b"],"leftOut":{"useful":["bill"],"weaker":["tray"]},"length":12,"month":2,"pages":[],"year":2025}"#
        let (later, laterIsSame) = try again(MonthBook.self, new)
        #expect(laterIsSame && later.length == 12 && later.leftOut?.useful == ["bill"] && later.leftOut?.weaker == ["tray"] && later.byHand == ["b"])
        #expect(try again(Cover.self, cover.replacing(#""look""#, with: #""length":120,"look""#)).0.length == 120)
    }

    @Test func aWishIsNoChangeToTheCoverNorToWhatIsPrinted() {
        var year = YearBook(cover: Cover(year: 2025))
        year.cover.length = 60
        year.put(Made.trips.filled(8))
        #expect(year.cover.front != nil, "the cover still takes its photo by itself")
        var other = year
        other.cover.length = nil
        #expect(other.printsLike(year) && other.changes(since: year) == [.cover])
        #expect(other.changedPlaces(since: year).spreads.isEmpty)
        year.startOver()
        #expect(year.cover.length == 60)
    }

    @Test func marksFollowAPhotoThatWasMovedInItsFolder() {
        var year = YearBook(cover: Cover(year: 2025))
        year.put(Made.byDate.filled(4))
        let left = year.months[0].leftOut!.weaker!, photo = year.months[0].aside.first { $0.id == left[0] }!
        year.drop(photo, on: .add(year.months[0].pages[1].id))
        year.move([photo.id: "x/hand", left[1]: "x/left"])
        #expect(year.months[0].byHand == ["x/hand"] && year.months[0].leftOut?.weaker?.first == "x/left" && year.months[0].leftOut?.weaker?.count == left.count - 1)
    }
}

@Suite struct TripsByDate {
    private let year = YearBook(cover: Cover(year: 2025))
    private func fill(_ sources: [Source], useful: Set<String> = [], favourites: Set<String> = []) -> MonthBook {
        year.fill(month: 7, from: sources, quality: quality(sources), favourites: favourites, useful: useful) { _, _ in nil }.book
    }
    private let days = photos("a", 40, days: 1...31)

    @Test func shortAlbumsGetPagesAndTitlesOfTheirOwn() {
        let rome = photos("r", 16, days: 3...6), sea = photos("s", 12, days: 20...24), month = Source(name: "", photos: days + rome + sea)
        let sources = withTrips(month, [("Family", photos("f", 5, month: 1, days: 1...2) + rome), ("Sea", sea), ("Rome", rome), ("Three", Array(days.prefix(3)))])
        #expect(sources.map(\.name) == ["Rome", "Sea", ""] && sources.map(\.photos.count) == [16, 12, 40])
        let book = fill(sources), titles = book.pages.map(\.title).filter { !$0.isEmpty }
        #expect(titles == ["July 2025", "Rome · 3–6 July", "Sea · 20–24 July", "1–31 July"], "what is in no trip does not look like the last one")
        #expect(placed(book).count == 68)
    }

    @Test func aTripOverTheEndOfAMonthIsInBoth() {
        let july = photos("j", 6, days: 29...31), august = photos("k", 7, month: 8, days: 1...3), album = [("Lake", july + august)]
        let first = withTrips(Source(name: "", photos: days + july), album), second = withTrips(Source(name: "", photos: august), album)
        #expect(first.map(\.name) == ["Lake", ""] && first[0].photos == july)
        #expect(second[0].name == "Lake" && second[0].photos == august)
    }

    @Test func whatIsNoTripChangesNothing() {
        let month = Source(name: "", photos: days)
        let long = days + photos("b", 9, month: 9, days: 1...9)
        for (name, photos) in [("Family", long), ("2025-07", days), ("7-July", days), ("Juillet 2025", days), ("Camera Roll", days), ("07", days), ("Elsewhere", photos("x", 9, days: 1...9))] {
            let sources = withTrips(month, [(name, photos)])
            #expect(sources.count == 1 && sources[0].name.isEmpty && sources[0].photos == month.photos, "\(name)")
        }
        #expect(isTrip("Marseille", days) && isTrip("2025-07 Rom", days) && !isTrip("Empty", []))
    }

    @Test func aPhotoIsInOneTripOnly() {
        let italy = photos("i", 20, days: 5...15), rome = Array(italy.prefix(6)), more = Array(italy.suffix(2)) + photos("m", 5, days: 15...16)
        let sources = withTrips(Source(name: "", photos: italy + more.suffix(5) + days), [("Rome", rome), ("Italy", italy), ("More", more)])
        #expect(sources.map(\.name) == ["Italy", "More", ""] && sources[1].photos.count == 5)
        #expect(Set(sources.flatMap(\.photos).map(\.id)).count == sources.flatMap(\.photos).count)
    }

    // MARK: Receipts and documents

    @Test func receiptsWaitInTheTray() {
        let papers = Set(days.indices.filter { $0 % 5 == 2 }.map { days[$0].id }), sources = [Source(name: "", photos: days)]
        let book = fill(sources, useful: papers)
        #expect(Set(book.aside.map(\.id)) == papers && Set(book.leftOut?.useful ?? []) == papers && placed(book).count == 32)
        #expect(words(fill(sources)) == words(fill(sources, useful: ["unknown"])), "and nothing changes where there are none")
        let loved = papers.first!
        #expect(placed(fill(sources, useful: papers, favourites: [loved])).contains(loved))
        #expect(placed(fill(sources, useful: Set(days.map(\.id)))).count == 40, "when there is nothing else, they are what the month is about")
    }
    @Test func whatSomebodyChoseIsNeverLeftOut() {
        let rome = photos("r", 16, days: 3...6), all = Set((rome + days).map(\.id))
        let mixed = fill(withTrips(Source(name: "", photos: days + rome), [("Rome", rome)]), useful: all)
        #expect(Set(placed(mixed)) == Set(rome.map(\.id)), "in the album of a trip they stay")
        #expect(placed(fill([Source(name: "Camera Roll", photos: days)], useful: all)).count == 40, "a folder for the month was sorted by hand")
        let chapters = [OwnBook.Chapter(name: "Rome", album: "rome"), OwnBook.Chapter(name: "July", album: nil)]
        let own = YearBook(cover: Cover(year: 12345, name: "Own"), own: OwnBook(number: 12345, name: "Own", chapters: chapters))
        #expect(own.fill(month: 1, from: [Source(name: "Rome", photos: rome)], quality: [:], useful: [rome[2].id]) { _, _ in nil }.book.leftOut == nil)
        #expect(own.fill(month: 2, from: [Source(name: "July", photos: days)], quality: [:], useful: [days[2].id]) { _, _ in nil }.book.leftOut?.useful == [days[2].id])
    }
    @Test func aReceiptThatWasPutOnAPageStaysThere() {
        let sources = [Source(name: "", photos: days)], bill = days[7]
        var year = year
        func make() { year.put(year.fill(month: 7, from: sources, quality: quality(sources), useful: [bill.id, days[9].id]) { _, _ in nil }.book) }
        make(); make()
        #expect(year.months[0].leftOut?.useful == [bill.id, days[9].id], "why it is there stays known")
        year.drop(bill, on: .add(year.months[0].pages[1].id))
        make()
        #expect(year.page(of: bill.id) != nil && year.months[0].leftOut?.useful == [days[9].id])
        // A heart in Apple Photos brings one back.
        year.put(year.fill(month: 7, from: sources, quality: [:], favourites: [days[9].id], useful: [days[9].id]) { _, _ in nil }.book)
        #expect(year.page(of: days[9].id) != nil && year.months[0].leftOut == nil)
    }
    @Test func theyWaitTooWhenTheyCameLater() {
        let sources = [Source(name: "", photos: days)], new = photos("n", 8, days: 30...31), later = [Source(name: "", photos: days + new)], bill = new[3].id
        var year = year
        year.put(year.fill(month: 7, from: sources, quality: [:]) { _, _ in nil }.book)
        year.add(year.fillMore(month: 7, Set(new.map(\.id)), from: later, quality: [:], useful: [bill]) { _, _ in nil })
        #expect(year.page(of: bill) == nil && year.months[0].aside.map(\.id) == [bill] && year.months[0].leftOut?.useful == [bill])
        #expect(year.pages.flatMap(\.placed).count == 47)
    }
}
