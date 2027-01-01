import Foundation
import Testing
@testable import BookCore

private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; c.firstWeekday = 2; return c }()
private func day(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date { calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))! }

@Suite struct WhichVersionsStay {
    private func automatic(_ dates: [Date]) -> [BookVersion] { dates.map { BookVersion(date: $0, isAutomatic: true) } }

    @Test func afterAWeekTheLastOfEachDayStays() {
        let now = day(6, 20), old = automatic([day(6, 10, 9), day(6, 10, 18), day(6, 11, 9)]), new = automatic([day(6, 18, 9), day(6, 18, 18), day(6, 20, 8), day(6, 20, 9)])
        #expect(BookVersion.surplus(of: old + new, at: now, calendar: calendar).map(\.date) == [day(6, 10, 9)])
    }

    @Test func oldOnesAreThinnedToOneAWeek() {
        // 1 June 2026 is a Monday.
        let now = day(7, 31), old = automatic([day(6, 1), day(6, 3), day(6, 7), day(6, 8), day(6, 20)]), new = automatic([day(7, 13), day(7, 14), day(7, 15)])
        let byHand = [BookVersion(date: day(6, 2)), BookVersion(date: day(6, 4), name: "First idea")]
        #expect(BookVersion.surplus(of: old + new + byHand, at: now, calendar: calendar).map(\.date) == [day(6, 3), day(6, 1)], "the last of each week stays")
        #expect(BookVersion.surplus(of: new, at: now, calendar: calendar).isEmpty)
        let left = old.filter { ![day(6, 3), day(6, 1)].contains($0.date) }
        #expect(BookVersion.surplus(of: left, at: now, calendar: calendar).isEmpty, "and is still there the next time")
    }
}

@Suite struct VersionsOnDisk {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var store: BookStore { BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) } }
    private func files(_ folder: URL) -> [String: Data] {
        let names = FileManager.default.enumerator(atPath: folder.path)?.allObjects as? [String] ?? []
        return Dictionary(uniqueKeysWithValues: names.compactMap { name in (try? Data(contentsOf: folder.appending(path: name))).map { (name, $0) } })
    }
    private func month(_ year: Int, _ month: Int, _ id: String) -> MonthBook { var book = MonthBook(year: year, month: month); book.pages = [Page(photos: [photo(id)])]; return book }
    private func shown(_ book: YearBook) -> [String] { book.pages.flatMap(\.placed).map(\.id) }

    /// A year beside another one, or a book of its own.
    private func start(_ number: Int) throws -> OwnBook? {
        let own = OwnBook.numbers.contains(number) ? OwnBook(number: number, name: "Trip", chapters: [1, 2].map { OwnBook.Chapter(name: "Part \($0)", album: "\($0)") }) : nil
        if let own { try store.save(own) }
        try store.save(month(number, 1, "a")); try store.savePrevious(month(number, 1, "older")); try store.save(Cover(year: number, name: own?.name, months: []))
        try store.save(month(2024, 1, "other year"))
        return own
    }

    @Test(arguments: [2025, 12345]) func keepListAndGoBack(_ number: Int) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let own = try start(number), before = files(folder), old = store.load(year: number, own: own)
        #expect(store.versions(of: number).isEmpty)
        let first = try #require(try store.keep(old, name: "First", at: day(6, 1)))
        #expect(store.versions(of: number) == [first] && first.pages == old.pages.count && first.name == "First" && first.date == day(6, 1))
        #expect(files(folder).filter { before[$0.key] != nil } == before, "the book itself is not touched")

        try store.save(month(number, 1, "b")); try store.save(month(number, 2, "c"))
        if var own { own.name = "Alps"; try store.save(own) }
        let bold = store.load(year: number, own: store.ownBooks().books.first)
        let second = try #require(try store.keep(bold, at: day(6, 1)))
        #expect(second.id != first.id && Set(store.versions(of: number)) == [first, second], "two at the same moment")

        try store.goBack(to: first, of: bold)
        #expect(files(folder).filter { !$0.key.contains("Versions/") } == before, "every file as it was, and none more")
        let all = store.versions(of: number)
        #expect(all.count == 3)
        let left = try #require(all.first { $0.name == "Before going back" && !$0.isAutomatic })
        try store.goBack(to: left, of: old)
        #expect(store.load(year: number, own: store.ownBooks().books.first) == bold, "nothing is lost")
        #expect(shown(store.load(year: 2024)) == ["other year"] && store.versions(of: 2024).isEmpty)
    }

    @Test(arguments: [2025, 12345]) func renameAndDelete(_ number: Int) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let book = store.load(year: number, own: try start(number))
        let one = try #require(try store.keep(book, isAutomatic: true, at: day(6, 1))), two = try #require(try store.keep(book, at: day(6, 2)))
        #expect(store.versions(of: number) == [two, one], "newest first")
        try store.rename(one, of: number, to: "  Before / after ")
        try store.rename(two, of: number, to: "  ")
        #expect(store.versions(of: number).map(\.name) == [nil, "Before / after"] && store.versions(of: number)[1].isAutomatic == false && store.versions(of: number)[1].id == one.id)
        try store.delete(two, of: number)
        #expect(store.versions(of: number).map(\.name) == ["Before / after"])
    }

    @Test func versionsAreNoBooks() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let own = try #require(try start(12345)); try store.save(month(2025, 7, "a"))
        let before = files(folder)
        try store.keep(store.load(year: 12345, own: own)); try store.keep(store.load(year: 2025))
        #expect(store.saved().map(\.year) == [2024, 2025] && store.ownBooks().books == [own] && store.ownBooks().unreadable.isEmpty)
        #expect(store.load(year: 2025).unreadable.isEmpty && store.load(year: 12345, own: own).unreadable.isEmpty)

        // Another copy of the app takes the books, and their versions beside them.
        let other = BookStore(folder: folder.appending(path: "other")) { try FileManager.default.removeItem(at: $0) }
        let found = other.books(in: folder)
        #expect(found.map(\.name) == ["2025", "2024", "Trip"])
        for book in found { try other.bring(book) }
        #expect(files(other.folder).filter { !$0.key.contains("Versions/") } == before)
        #expect(other.versions(of: 2025) == store.versions(of: 2025) && other.versions(of: 12345) == store.versions(of: 12345) && other.versions(of: 2025).count == 1, "with the versions kept there")
        #expect(other.books(in: folder).allSatisfy { $0.state == .same }, "a version makes no difference")
        try other.keep(other.load(year: 2025), name: "Mine"); try store.save(month(2025, 8, "new"))
        try other.bring(try #require(other.books(in: folder).first))
        #expect(Set(other.versions(of: 2025).map(\.name)) == [nil, "Mine", "Before bringing in"] && shown(other.load(year: 2025)) == ["a", "new"], "a book that is replaced keeps its versions")
    }

    @Test func aDeletedBookTakesItsVersionsAlong() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let own = try #require(try start(12345)), version = try #require(try store.keep(store.load(year: 12345, own: own)))
        let copy = try store.delete(12345)
        #expect(store.ownBooks().books.isEmpty && store.versions(of: 12345).isEmpty)
        try store.bringBack(12345, from: copy)
        #expect(store.versions(of: 12345) == [version])
    }

    @Test func theAppKeepsAndThinsByItself() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // Weeks begin on other days elsewhere, so these lie within one wherever this runs.
        let book = store.load(year: 2025, own: try start(2025)), now = Date.now
        let week = try #require(Calendar.current.dateInterval(of: .weekOfYear, for: now.addingTimeInterval(-60 * 86400)))
        let dates = [1, 2, 3].map { week.start.addingTimeInterval(Double($0) * 86400) }
        for date in dates { try store.keep(book, isAutomatic: true, at: date) }
        try store.keep(book, name: "Mine", at: dates[0])
        try store.save(month(2025, 2, "new"))
        try store.keepByItself(book, at: now); try store.keepByItself(book, at: now)
        let left = store.versions(of: 2025)
        #expect(left.filter(\.isAutomatic).map(\.date) == [now, dates[2]] && left.compactMap(\.name) == ["Mine"])
    }

    /// Twice on one day: the second time what was done since the first is kept too.
    @Test func whatIsNewIsKeptHoweverSoon() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let own = try #require(try start(12345)), now = Date.now
        func book() -> YearBook { store.load(year: 12345, own: own) }
        try store.keepByItself(book(), at: now)
        try store.savePrevious(month(12345, 2, "p"))
        try store.keepByItself(book(), at: now + 60)
        #expect(store.versions(of: 12345).count == 1, "the pages from before the last fill are no other book")
        try store.save(month(12345, 1, "by hand")); try store.keepByItself(book(), at: now + 120)
        try store.save(month(12345, 1, "made again")); try store.keepByItself(book(), at: now + 180)
        let all = store.versions(of: 12345)
        try #require(all.count == 3)
        try store.goBack(to: all[1], of: book())
        #expect(shown(book()).contains("by hand"))
    }

    @Test func eachPrintedBookIsKeptOnce() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let own = try #require(try start(12345))
        func book() -> YearBook { store.load(year: 12345, own: own) }
        let first = try store.keepPrinted(book()), again = try store.keepPrinted(book())
        #expect(first?.name == "Saved for printing" && first?.isAutomatic == false && again == nil)
        try store.save(month(12345, 1, "changed"))
        let second = try #require(try store.keepPrinted(book()))
        #expect(store.versions(of: 12345).count == 2)
        store.takeBack(second, of: 12345)
        #expect(store.versions(of: 12345).count == 1)
    }

    /// Only the name and the chapters are damaged: they come from the newest version, and the damaged file stays beside the new one.
    @Test func aDamagedNameComesFromAVersion() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var own = try #require(try start(12345))
        try store.keep(store.load(year: 12345, own: own))
        let file = folder.appending(path: "Book 12345/book.json"), broken = Data("{broken".utf8)
        try broken.write(to: file)
        #expect(store.ownBooks().books == [own] && store.ownBooks().unreadable.isEmpty)
        #expect(try Data(contentsOf: file) == broken, "listing changes nothing")
        own.name = "Alps"; try store.save(own)
        #expect(store.ownBooks().books.map(\.name) == ["Alps"] && files(folder).values.contains(broken))
    }

    @Test func whatCannotBeReadChangesNothing() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try store.keep(store.load(year: 2025)) == nil, "no files, no version")
        #expect(files(folder).isEmpty)
        let own = try #require(try start(12345)), book = store.load(year: 12345, own: own), version = try #require(try store.keep(book))
        let place = folder.appending(path: "Book 12345/Versions/\(version.id)")
        try Data("{broken".utf8).write(to: place.appending(path: "Book 12345/book.json"))
        let before = files(folder)
        #expect(throws: (any Error).self) { try store.goBack(to: version, of: book) }
        #expect(files(folder) == before)
        try Data("{broken".utf8).write(to: place.appending(path: "version.json"))
        #expect(store.versions(of: 12345).isEmpty && FileManager.default.fileExists(atPath: place.path))
    }
}
