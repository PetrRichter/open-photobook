import Foundation
import Testing
@testable import BookCore

/// A calendar that does not depend on this Mac.
private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .current; c.firstWeekday = 2; return c }()
private func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))! }
private func shot(_ id: String, _ date: Date) -> Photo { Photo(id: id, width: 4000, height: 3000, date: date) }
private func shots(_ dates: [Date]) -> [Photo] { dates.enumerated().map { shot("p\($0)", $1) } }

/// Saved by the app on 27 December 2026, when books of their own were new.
private let savedBook = """
{"chapters":[{"album":"A1/L0/040","name":"Lake"},{"from":773100000,"name":"3 July","to":773186400}],"name":"Summer","number":12345}
"""

@Suite struct Chapters {
    private func chapters(_ dates: [Date]) -> [OwnBook.Chapter] { OwnBook.chapters(byDate: shots(dates), calendar: calendar) }

    @Test func aShortTripHasAChapterForEachDay() {
        #expect(chapters([day(2025, 7, 5, 23), day(2025, 7, 3), day(2025, 7, 3, 18), day(2025, 7, 4)]).map(\.name) == ["3 July", "4 July", "5 July"])
        #expect(chapters([day(2025, 7, 3)]).map(\.name) == ["3 July"])
        #expect(chapters((1...14).map { day(2025, 7, $0) }).count == 14)
        #expect(chapters([]).isEmpty)
    }

    @Test func longerTimesHaveWeeksMonthsOrYears() {
        #expect(chapters((1...20).map { day(2025, 7, $0) }).map(\.name) == ["1–6 July", "7–13 July", "14–20 July"])
        let baby = chapters((0..<366).map { day(2024, 7, 10).addingTimeInterval(Double($0) * 86400) })
        #expect(baby.count == 13 && baby.first?.name == "July 2024" && baby.last?.name == "July 2025", "names that would come twice have their year")
        #expect(chapters((0..<200).map { day(2025, 1, 5).addingTimeInterval(Double($0) * 86400) }).map(\.name) == ["January", "February", "March", "April", "May", "June", "July"])
        #expect(chapters((2010...2025).flatMap { [day($0, 3, 1), day($0, 9, 1)] }).map(\.name) == (2010...2025).map(String.init))
    }

    @Test func everyMomentBelongsToOneChapter() {
        let days = OwnBook.chapters(byDate: shots([day(2025, 7, 3), day(2025, 7, 6)]), from: day(2025, 7, 1, 0), to: day(2025, 7, 9, 0), calendar: calendar)
        func home(_ date: Date) -> [String] { days.filter { $0.takes(shot("x", date)) }.map(\.name) }
        #expect(home(day(2025, 7, 1)) == ["3 July"] && home(day(2025, 7, 5, 23)) == ["3 July"] && home(day(2025, 7, 6, 0)) == ["6 July"] && home(day(2025, 7, 8)) == ["6 July"])
        #expect(home(day(2025, 6, 30)).isEmpty && home(day(2025, 7, 9, 0)).isEmpty)
    }

    @Test func albumsInTheOrderTheyWereTaken() {
        let sea = ("s", " Sea ", shots([day(2025, 8, 1), day(2025, 8, 2)])), alps = ("a", "Alps", shots([day(2025, 7, 1)])), empty = ("e", "Empty", [Photo]())
        #expect(OwnBook.chapters(of: [sea, empty, alps]).map(\.name) == ["Alps", "Sea"])
        let one = OwnBook.chapters(of: [sea, empty])
        #expect(one.map(\.name) == ["1 August", "2 August"] && one.allSatisfy { $0.album == "s" }, "a single album has its days")
        #expect(OwnBook.chapters(of: [("u", "Scans", [shot("x", .distantPast)])]) == [OwnBook.Chapter(name: "Scans", album: "u")], "photos without a date")
        #expect(one[0].takes(shot("x", .distantPast)))
        // A wedding has one day, and scans that of the scanner.
        #expect(OwnBook.chapters(of: [("w", "Anna & Tom", shots([day(2025, 6, 14), day(2025, 6, 14, 18)]))]) == [OwnBook.Chapter(name: "Anna & Tom", album: "w")])
        let mixed = ("m", "Mixed", [shot("x", .distantPast), shot("y", day(2025, 9, 1))]), scans = ("u", "Scans", [shot("z", .distantPast)])
        #expect(OwnBook.chapters(of: [scans, mixed, sea, alps]).map(\.name) == ["Alps", "Sea", "Mixed", "Scans"], "no date stands for no time, not for long ago")
    }

    @Test func theNameOfASpanHasBothYears() {
        #expect(OwnBook.name(from: day(2025, 7, 3), to: day(2025, 7, 9)) == "3–9 July 2025")
        #expect(OwnBook.name(from: day(2024, 7, 3), to: day(2025, 7, 9)) == "3 July 2024 – 9 July 2025")
        #expect(OwnBook.name(from: day(2023, 1, 1), to: day(2025, 1, 1)) == "1 January 2023 – 1 January 2025")
        #expect(OwnBook.name(from: day(2025, 12, 28), to: day(2026, 1, 3)) == "28 December 2025 – 3 January 2026")
    }
}

private func trip(_ chapters: Int, number: Int = 12345) -> OwnBook {
    OwnBook(number: number, name: "Trip", chapters: (1...chapters).map { OwnBook.Chapter(name: "\($0) July", album: nil, from: day(2025, 7, $0, 0), to: day(2025, 7, $0 + 1, 0)) })
}
private func open(_ own: OwnBook) -> YearBook { YearBook(cover: Cover(year: own.number, name: own.name), own: own) }

@Suite struct BooksOfTheirOwn {
    @Test func aChapterIsFilledLikeAMonth() {
        var book = open(trip(14))
        let photos = (0..<9).map { shot("p\($0)", day(2025, 7, 14, 8 + $0)) }
        let new = book.fill(month: 14, from: [Source(name: "14 July", photos: photos)], quality: [:]) { _, _ in nil }.book
        book.put(new)
        #expect(book.month(14)?.pages.map(\.title).filter { !$0.isEmpty } == ["14 July"], "the day stands on the first page and is not said twice")
        #expect(book.cover.front?.photo == book.pages[0].placed.first?.photo && book.cover.title == "Trip")
        #expect(book.edit(month: 15) { $0.addPage(after: nil) } == nil, "there is no such chapter")
        let sources = [Source(name: "Alps", photos: photos)]
        #expect(draft(year: 12345, month: 1, chapter: "Alps", sources: sources, aside: [], opener: nil).pages.map(\.title).prefix(2) == ["Alps", "14 July"], "an album says its days on the next page")
    }

    @Test func namesOfMonthsAndChapters() {
        let year = YearBook(cover: Cover(year: 2025)), book = open(trip(3))
        #expect(year.numbers == 1...12 && year.name(7) == "July" && year.shortName(7) == "Jul" && year.title == "2025" && year.fileName == "2025")
        #expect(book.numbers == 1...3 && book.name(3) == "3 July" && book.shortName(3) == "3 Jul" && book.title == "Trip")
        #expect(open(OwnBook(number: 10_000, name: "Alps 7/25: day 1", chapters: [])).fileName == "Alps 7-25- day 1")
    }

    @Test func renamingIsAnEditAndTakesTheCoverAlong() {
        let old = open(trip(3))
        var book = old, history = YearHistory()
        book.rename(to: "  Alps ")
        #expect(book.title == "Alps" && book.cover.title == "Alps" && book.cover.spine == "Alps")
        #expect(history.record(old, book) == [.name, .cover])
        history.undo(&book)
        #expect(book == old)
        book.cover.title = "By hand"; book.rename(to: "Alps"); book.rename(to: " ")
        #expect(book.title == "Alps" && book.cover.title == "By hand" && book.cover.spine == "Alps")
        var year = YearBook(cover: Cover(year: 2025))
        year.rename(to: "x")
        #expect(year == YearBook(cover: Cover(year: 2025)))
    }

    /// Their numbers name files, so nothing that is there may move.
    @Test func chaptersAreAddedAtTheEndAndRenamed() {
        var book = open(trip(2)), history = YearHistory()
        var first = MonthBook(year: 12345, month: 1); first.pages = [Page(style: .month, title: "1 July", photos: [shot("a", day(2025, 7, 1))]), Page(title: "1 July")]
        book.put(first)
        let before = book
        book.renameChapter(1, to: " The Lake "); book.renameChapter(1, to: " "); book.renameChapter(7, to: "x")
        #expect(book.own?.chapters.map(\.name) == ["The Lake", "2 July"] && book.own?.chapters[0].from == before.own?.chapters[0].from)
        #expect(book.month(1)?.pages.map(\.title) == ["The Lake", "1 July"], "only the opening page has the chapter's name")
        #expect(history.record(before, book) == [.name, .month(1)])
        #expect(history.undo(&book) == [.name, .month(1)] && book == before)
        book.edit(month: 1) { $0.pages[0].title = "By hand" }; book.renameChapter(1, to: "Lake")
        #expect(book.month(1)?.pages[0].title == "By hand")

        book.addChapters([OwnBook.Chapter(name: "Sea", album: "sea")])
        #expect(book.numbers == 1...3 && book.name(3) == "Sea" && book.name(2) == "2 July")
        book.takeChapter(2, from: OwnBook.Chapter(name: "Hike", album: "hike")); book.takeChapter(9, from: OwnBook.Chapter(name: "Hike", album: "hike"))
        #expect(book.own?.chapters[1] == OwnBook.Chapter(name: "2 July", album: "hike"), "the name is the person's affair")
        var year = YearBook(cover: Cover(year: 2025))
        year.renameChapter(1, to: "x"); year.addChapters([OwnBook.Chapter(name: "Sea", album: "sea")])
        #expect(year == YearBook(cover: Cover(year: 2025)), "a year has its months")
    }

    /// Going back to a version from before a chapter was added is undone with that chapter's pages.
    @Test func aBookWithFewerChaptersHasLostTheOthersPages() {
        let short = open(trip(2)); var long = open(trip(3)), history = YearHistory()
        var last = MonthBook(year: 12345, month: 3); last.pages = [Page(title: "Late")]
        long.put(last)
        let full = long
        #expect(short.changes(since: long) == [.name, .month(3)])
        history.record(long, short); long = short
        history.undo(&long)
        #expect(long == full)
    }

    @Test func aYearIsStartedOver() {
        var book = YearBook(cover: Cover(year: 2025))
        book.choose(.ceweCompact); book.cover.pageNumbers = true; book.cover.title = "Mine"; book.cover.look = .night
        var july = MonthBook(year: 2025, month: 7); july.pages = [Page(photos: [shot("a", day(2025, 7, 1))])]; july.aside = [shot("b", day(2025, 7, 2))]
        book.put(july)
        book.startOver()
        var plain = Cover(year: 2025); plain.choose(.ceweCompact); plain.pageNumbers = true
        #expect(book == YearBook(cover: plain), "printer, size and page numbers stay")
        let broken = YearBook(cover: Cover(year: 2025, name: "?"), months: [july], unreadable: [.cover])
        var other = broken; other.startOver()
        #expect(other.cover == broken.cover && other.pages.isEmpty)
    }

    /// Said in the form before a photo was looked at, so it only has to be near.
    @Test func aboutAsManyPagesAsWillBeMade() {
        func near(_ chapters: [OwnBook.Chapter], _ photos: [[Photo]]) -> Bool {
            var book = open(OwnBook(number: 12345, name: "Trip", chapters: chapters))
            for i in chapters.indices {
                // One in twelve is left out, as `likelyPages` counts on.
                let kept = photos[i].enumerated().filter { $0.offset % 12 != 5 }.map(\.element)
                book.put(book.fill(month: i + 1, from: [Source(name: chapters[i].name, photos: kept)], quality: [:]) { _, _ in nil }.book)
            }
            let made = book.pages.count, said = likelyPages(chapters, photos: photos)
            return abs(made - said) <= max(2 * chapters.count, made / 5)
        }
        func many(_ name: String, _ count: Int, from start: Date, over days: Double) -> [Photo] { (0..<count).map { shot("\(name)\($0)", start.addingTimeInterval(Double($0) * days * 86_400 / Double(count))) } }
        let days = (1...14).map { many("d\($0)-", 7, from: day(2025, 7, $0, 8), over: 0.4) }
        #expect(near(trip(14).chapters, days))
        #expect(near([OwnBook.Chapter(name: "Hike", album: "h")], [many("h", 120, from: day(2025, 7, 1), over: 9)]))
        #expect(near([OwnBook.Chapter(name: "Camera Roll", album: "c")], [many("c", 300, from: day(2025, 7, 1), over: 28)]))
        let months = (1...12).map { OwnBook.Chapter(name: monthNames[$0 - 1], album: nil, from: day(2025, $0, 1, 0), to: day(2025 + $0 / 12, $0 % 12 + 1, 1, 0)) }
        #expect(near(months, (1...12).map { many("m\($0)-", 400, from: day(2025, $0, 1), over: 27) }))
        #expect(likelyPages(trip(2).chapters, photos: [[], []]) == 0 && likelyPages(trip(1).chapters, photos: [[shot("a", day(2025, 7, 1))]]) == 2)
        let shared = [shot("a", day(2025, 7, 1))]
        #expect(likelyPages(trip(2).chapters, photos: [shared, shared]) == 2, "a photo is only on one page")
    }

    @Test func aMonthByDateHasNoTitleForItsPhotos() {
        let photos = (0..<20).map { shot("p\($0)", day(2025, 7, 14, 1 + $0)) }
        let book = draft(year: 2025, month: 7, sources: [Source(name: "", photos: photos)], aside: [], opener: nil)
        #expect(book.pages.map(\.title).filter { !$0.isEmpty } == ["July 2025"] && book.pages.count == 4 && book.pages.allSatisfy { $0.placed.count <= 9 }, "a quiet month is not crowded")
        #expect(book.pages.flatMap(\.placed).map(\.id) == photos.map(\.id))
        let many = (0..<110).map { shot("p\($0)", day(2025, 7, 1).addingTimeInterval(Double($0) * 3600)) }
        #expect((10...12).contains(draft(year: 2025, month: 7, sources: [Source(name: "", photos: many)], aside: [], opener: nil).pages.count), "about 11 photos on a page")
    }

    /// The same photos in a book of dates as in a year.
    @Test func aMonthIsAsLongInABookOfDatesAsInAYear() {
        let photos = (0..<200).map { shot("p\($0)", day(2025, 7, 1).addingTimeInterval(Double($0) * 3 * 3600)) }
        func pages(_ chapter: OwnBook.Chapter, _ photos: [Photo]) -> Int {
            open(OwnBook(number: 12345, name: "Book", chapters: [chapter])).fill(month: 1, from: [Source(name: chapter.name, photos: photos)], quality: [:]) { _, _ in nil }.book.pages.count
        }
        let year = YearBook(cover: Cover(year: 2025)).fill(month: 7, from: [Source(name: "", photos: photos)], quality: [:]) { _, _ in nil }.book.pages.count
        let july = OwnBook.Chapter(name: "July", album: nil, from: day(2025, 7, 1, 0), to: day(2025, 8, 1, 0))
        #expect(pages(july, photos) == year && year <= 22)
        #expect(pages(OwnBook.Chapter(name: "Hike", album: "h"), photos) > 28, "an album keeps its room")
        #expect(pages(july, Array(photos[..<100])) > 14, "and so do two weeks")
    }

    @Test func aChapterOfAYearHasItsMonths() {
        let own = OwnBook(number: 12345, name: "Two Years", chapters: [2024, 2025].map { OwnBook.Chapter(name: "\($0)", album: nil, from: day($0, 1, 1, 0), to: day($0 + 1, 1, 1, 0)) })
        let photos = [2, 3, 7].flatMap { month in (0..<30).map { shot("\(month)-\($0)", day(2024, month, 1 + $0 % 28)) } }
        let book = open(own).fill(month: 1, from: [Source(name: "2024", photos: photos)], quality: [:]) { _, _ in nil }.book
        #expect(book.pages.map(\.title).filter { !$0.isEmpty } == ["2024", "February", "March", "July"])
        for page in book.pages { #expect(Set(page.placed.map { $0.id.prefix { $0 != "-" } }).count <= 1, "no page holds two months") }
        #expect(book.pages.flatMap(\.placed).count == photos.count && book.aside.isEmpty)
    }

    /// "March", and on the next page "2–30 March".
    @Test func aChapterByDatesDoesNotSayItsDaysAgain() {
        func titles(_ chapter: OwnBook.Chapter) -> [String] {
            let photos = (0..<20).map { shot("p\($0)", day(2025, 3, 2 + $0)) }
            return open(OwnBook(number: 12345, name: "Book", chapters: [chapter])).fill(month: 1, from: [Source(name: chapter.name, photos: photos)], quality: [:]) { _, _ in nil }.book.pages.map(\.title).filter { !$0.isEmpty }
        }
        #expect(titles(OwnBook.Chapter(name: "March", album: nil, from: day(2025, 3, 1), to: day(2025, 4, 1))) == ["March"])
        #expect(titles(OwnBook.Chapter(name: "Alps", album: "a")) == ["Alps", "2–21 March"])
    }

    @Test func aDayWithFewPhotosHasNoEmptyOpeningPage() {
        func pages(_ count: Int, chapter: String?, _ name: String = "14 July") -> [Int] {
            let photos = (0..<count).map { shot("p\($0)", day(2025, 7, 14, 8 + $0)) }
            return draft(year: 12345, month: 1, chapter: chapter, sources: [Source(name: name, photos: photos)], aside: [], opener: nil).pages.map(\.placed.count)
        }
        #expect(pages(1, chapter: "14 July") == [1] && pages(3, chapter: "14 July") == [2, 1] && pages(12, chapter: "14 July") == [6, 6])
        #expect(pages(3, chapter: nil) == [0, 3], "months from folders stay as they were")
    }
}

@Suite struct OwnBooksOnDisk {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var store: BookStore { BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) } }
    private func files() -> [String] { (FileManager.default.enumerator(atPath: folder.path)?.allObjects as? [String] ?? []).sorted() }

    @Test func theyLieBesideTheYears() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let own = trip(14)
        try store.save(own)
        var book = store.load(year: own.number, own: own)
        #expect(book.cover.title == "Trip" && book.own == own)
        var page = MonthBook(year: own.number, month: 14); page.pages = [Page(photos: [shot("a", day(2025, 7, 14))])]
        book.put(page); book.rename(to: "Alps")
        var parts: Set<YearPart> = [.cover, .month(14), .name]
        try store.save(book, &parts)
        try store.savePrevious(page)
        #expect(files() == ["Book 12345", "Book 12345/12345 cover.json", "Book 12345/12345-14 before last fill.json", "Book 12345/12345-14.json", "Book 12345/book.json"])
        #expect(store.saved().isEmpty && store.ownBooks().books == [book.own], "they are no years")
        #expect(store.load(year: own.number, own: book.own) == book)
    }

    @Test func aSavedBookKeepsOpening() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, text) in [("Book 12345", savedBook), ("Book 12346", "{broken"), ("Book 12347", savedBook), ("Book 123", savedBook)] {
            try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: folder.appending(path: name + "/book.json"))
        }
        let found = store.ownBooks()
        #expect(found.books == [OwnBook(number: 12345, name: "Summer", chapters: [
            OwnBook.Chapter(name: "Lake", album: "A1/L0/040"),
            OwnBook.Chapter(name: "3 July", album: nil, from: Date(timeIntervalSinceReferenceDate: 773100000), to: Date(timeIntervalSinceReferenceDate: 773186400))])])
        #expect(found.unreadable == ["Book 12346", "Book 12347"])
    }

    /// What a later version of the app writes is left alone, instead of losing what this one does not know.
    @Test func aFileOfALaterVersionIsNotRead() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var page = MonthBook(year: 2025, month: 7); page.pages = [Page(photos: [shot("a", day(2025, 7, 14))])]
        try store.save(page); try store.save(Cover(year: 2025)); try store.save(trip(2))
        func stamp(_ name: String, _ format: Int) throws {
            let url = folder.appending(path: name)
            var file = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            #expect(file["format"] == nil || format > 1, "this app writes no number")
            file["format"] = format
            try JSONSerialization.data(withJSONObject: file).write(to: url)
        }
        let names = ["2025-07.json", "2025 cover.json", "Book 12345/book.json"]
        for name in names { try stamp(name, 1) }
        #expect(store.load(year: 2025).unreadable.isEmpty && store.load(year: 2025).pages.count == 2 && store.ownBooks().books == [trip(2)])
        for name in names { try stamp(name, 2) }
        #expect(store.load(year: 2025).unreadable == [.month(7), .cover])
        #expect(store.ownBooks().books.isEmpty && store.ownBooks().unreadable == ["Book 12345"])
    }

    @Test func aYearThatWasEmptiedHasNoPages() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var july = MonthBook(year: 2025, month: 7)
        try store.save(MonthBook(year: 2025, month: 6)); try store.save(july)
        #expect(store.saved().count == 2 && !store.hasPages(2025))
        july.pages = [Page(title: "July")]; try store.save(july)
        #expect(store.hasPages(2025) && !store.hasPages(2024))
        try Data("{broken".utf8).write(to: folder.appending(path: "2025-07.json"))
        #expect(store.hasPages(2025), "what cannot be read may hold some")
    }

    @Test func aBookThatWasNeverWrittenIsNoBook() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appending(path: "Book 31877"), withIntermediateDirectories: true)
        #expect(store.ownBooks().books.isEmpty && store.ownBooks().unreadable.isEmpty)
        try store.save(Cover(year: 31_877, name: "Alps"))
        #expect(store.ownBooks().unreadable == ["Alps (Book 31877)"], "with a cover there was one")
    }

    @Test func onlyWhatIsThereCountsAsBefore() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(!store.hasPrevious(year: 2025, month: 7) && !store.isLocked)
        try store.savePrevious(MonthBook(year: 2025, month: 7))
        #expect(store.hasPrevious(year: 2025, month: 7) && !store.hasPrevious(year: 2025, month: 8) && !store.isLocked)
        #expect(BookStore(folder: folder.appending(path: "2025-07 before last fill.json")).isLocked, "something is there, but no folder to look into")
    }

    @Test func aDeletedBookComesBackWithAllItsFiles() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let own = trip(2)
        try store.save(own); try store.savePrevious(MonthBook(year: own.number, month: 1))
        let before = files(), copy = try store.delete(own.number)
        #expect(store.ownBooks().books.isEmpty)
        try store.bringBack(own.number, from: copy)
        #expect(files() == before && store.ownBooks().books == [own])
        let stuck = BookStore(folder: folder) { _ in throw LayoutError("no Trash here") }
        #expect(throws: (any Error).self) { try stuck.delete(own.number) }
        #expect(files() == before)
    }
}

@Suite struct BooksFromAnotherFolder {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var trash: URL { root.appending(path: "Trash") }
    private var here: BookStore {
        BookStore(folder: root.appending(path: "here")) { [trash] in
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: $0, to: trash.appending(path: $0.lastPathComponent))
        }
    }
    private var there: BookStore { BookStore(folder: root.appending(path: "there")) { _ in Issue.record("the other folder must stay as it is") } }
    /// Every file with what is in it.
    private func files(_ folder: URL) -> [String: Data] {
        let names = FileManager.default.enumerator(atPath: folder.path)?.allObjects as? [String] ?? []
        return Dictionary(uniqueKeysWithValues: names.compactMap { name in (try? Data(contentsOf: folder.appending(path: name))).map { (name, $0) } })
    }
    private func month(_ year: Int, _ month: Int, _ photo: String) -> MonthBook {
        var book = MonthBook(year: year, month: month); book.pages = [Page(photos: [shot(photo, day(2025, 7, 14))])]; return book
    }

    @Test func yearsAndBooksComeOverWhole() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let own = trip(2)
        try there.save(month(2025, 7, "a")); try there.savePrevious(month(2025, 7, "old")); try there.save(Cover(year: 2025, months: []))
        try there.save(month(2024, 1, "b"))
        try there.save(own); try there.save(month(own.number, 1, "c"))
        try Data("mine".utf8).write(to: there.folder.appending(path: "notes.txt"))
        try here.save(month(2023, 3, "z"))
        let before = files(there.folder), found = here.books(in: there.folder)
        #expect(found.map(\.name) == ["2025", "2024", "Trip"] && found.allSatisfy { $0.state == .new })
        for book in found { try here.bring(book) }
        #expect(files(there.folder) == before, "the other folder is only read")
        var expected = before; expected["notes.txt"] = nil
        #expect(files(here.folder).filter { $0.key != "2023-03.json" } == expected)
        #expect(here.load(year: 2023).pages.count == there.load(year: 2024).pages.count && here.ownBooks().books == [own])
        #expect(here.books(in: there.folder).allSatisfy { $0.state == .same })
        #expect(!FileManager.default.fileExists(atPath: trash.path))
    }

    @Test func whatIsHereIsNeverLost() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try there.save(month(2025, 7, "theirs"))
        try here.save(month(2025, 7, "mine")); try here.save(month(2025, 8, "mine too")); try here.save(month(2024, 1, "other"))
        let mine = files(here.folder), found = here.books(in: there.folder)
        #expect(found.map(\.state) == [.differs])
        try here.bring(found[0])
        #expect(here.load(year: 2025).pages.flatMap(\.placed).map(\.id) == ["theirs"], "August belonged to the book that was replaced")
        #expect(here.load(year: 2024).pages.flatMap(\.placed).map(\.id) == ["other"])
        let gone = files(trash)
        #expect(Set(gone.values) == Set(mine.filter { $0.key.hasPrefix("2025") }.values) && gone.count == 2)
    }

    /// Chosen in the Trash: the folder of a deleted book itself, and the one with a book that was replaced.
    @Test func booksComeBackFromTheTrash() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let own = trip(2)
        try there.save(own); try there.save(month(own.number, 1, "theirs"))
        try here.save(own); try here.save(month(own.number, 1, "mine"))
        let found = here.books(in: there.folder)
        #expect(found.map(\.state) == [.differs] && found[0].here?.pages == 2 && found[0].there?.pages == 2)
        try here.bring(found[0])
        func shown() -> [String] { here.load(year: own.number, own: own).pages.flatMap(\.placed).map(\.id) }
        #expect(shown() == ["theirs"])
        #expect(here.versions(of: own.number).map(\.name) == ["Before bringing in"], "one click leads back")
        let replaced = trash.appending(path: try #require(try FileManager.default.contentsOfDirectory(atPath: trash.path).first))
        let old = try #require(here.books(in: replaced).first)
        #expect(old.number == own.number && old.state == .differs)
        try here.bring(old)
        #expect(shown() == ["mine"])

        _ = try here.delete(own.number)
        #expect(here.ownBooks().books.isEmpty)
        let deleted = try #require(here.books(in: trash.appending(path: "Book 12345")).first)
        #expect(deleted.name == own.name && deleted.state == .new)
        try here.bring(deleted)
        #expect(shown() == ["mine"] && here.versions(of: own.number).count == 2)
    }

    @Test func damagedBooksAreNamed() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try there.save(trip(2)); try Data("{broken".utf8).write(to: there.folder.appending(path: "Book 12345/book.json"))
        let found = here.look(in: there.folder)
        #expect(found.books.isEmpty && found.unreadable == ["Book 12345"])
        #expect(here.look(in: there.folder.appending(path: "Book 12345")).unreadable == ["Book 12345"])
        try there.save(month(2025, 7, "a"))
        #expect(here.look(in: there.folder).books.map(\.name) == ["2025"] && here.look(in: there.folder).unreadable == ["Book 12345"])
    }

    /// The order of the names in a file changes from one save to the next, and a month that was undone away is saved empty.
    @Test func howAFileIsWrittenMakesNoDifference() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try there.save(month(2025, 7, "a"))
        try here.bring(here.books(in: there.folder)[0])
        let file = here.folder.appending(path: "2025-07.json")
        let same = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        try JSONSerialization.data(withJSONObject: same, options: .prettyPrinted).write(to: file)
        try here.save(MonthBook(year: 2025, month: 9))
        #expect(here.books(in: there.folder).map(\.state) == [.same])
        try here.save(month(2025, 9, "b"))
        #expect(here.books(in: there.folder).map(\.state) == [.differs])
    }

    @Test func withoutATrashNothingChanges() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try there.save(month(2025, 7, "theirs")); try here.save(month(2025, 7, "mine"))
        let mine = files(here.folder), stuck = BookStore(folder: here.folder) { _ in throw LayoutError("no Trash here") }
        #expect(throws: (any Error).self) { try stuck.bring(stuck.books(in: there.folder)[0]) }
        #expect(files(here.folder) == mine)
    }

    @Test func emptyMonthsAreNoBook() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try there.save(MonthBook(year: 2022, month: 2)); try there.save(month(2025, 7, "theirs")); try here.save(MonthBook(year: 2025, month: 7))
        let found = here.books(in: there.folder)
        #expect(found.map(\.name) == ["2025"] && found[0].state == .new, "an undone month is not worth a question")
        try here.bring(found[0])
        #expect(here.load(year: 2025).pages.count == there.load(year: 2025).pages.count)
    }

    @Test func aFolderCanBeWrong() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try there.save(month(2025, 7, "a"))
        try Data("{broken".utf8).write(to: there.folder.appending(path: "2025-08.json"))
        #expect(here.books(in: root.appending(path: "nothing")).isEmpty)
        #expect(there.books(in: there.folder).allSatisfy { $0.state == .same }, "one's own folder")
        let around = root.appending(path: "Application Support"); try FileManager.default.createDirectory(at: around, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: there.folder, to: around.appending(path: "PhotoBook"))
        let found = here.books(in: around)
        #expect(found.map(\.name) == ["2025"], "the folder around it will do")
        try here.bring(found[0])
        #expect(here.load(year: 2025).unreadable == [.month(8)], "a file that cannot be read comes along as it is")
    }
}
