import Foundation
import Testing
@testable import BookCore

@Suite struct PrintChecks {
    /// Arranges pages as the app does.
    static func arranged(_ page: Page) async throws -> Page { try await page.laidOut(by: TreeLayouter()) }

    /// 28 pages in two months, each with a title and one good photo.
    static func book() async throws -> YearBook {
        var months: [MonthBook] = []
        for number in [3, 7] {
            var month = MonthBook(year: 2025, month: number)
            for i in 0..<14 { month.pages.append(try await arranged(Page(title: "Day \(i)", text: "By the lake", photos: [photo("\(number)-\(i)")]))) }
            months.append(month)
        }
        return YearBook(cover: Cover(year: 2025, months: months), months: months)
    }
    func kinds(_ year: YearBook, known: [String: Photo] = [:]) -> [PrintProblem.Kind] { PrintCheck.problems(in: year, known: known).map(\.kind) }
    /// The fix offered solves the problem, brings no new one, and loses no photo.
    func expectFixed(_ year: YearBook, _ fix: PrintFix, sourceLocation: SourceLocation = #_sourceLocation) throws {
        func photos(_ year: YearBook) -> [String] { year.months.flatMap { $0.pages.flatMap(ids) + $0.aside.map(\.id) }.sorted() }
        let problem = try #require(PrintCheck.problems(in: year).first, sourceLocation: sourceLocation)
        let done = try #require(year.fixing(problem), sourceLocation: sourceLocation)
        #expect(done.fix == fix, sourceLocation: sourceLocation)
        #expect(kinds(done.year).isEmpty, sourceLocation: sourceLocation)
        #expect(photos(done.year) == photos(year), sourceLocation: sourceLocation)
    }

    @Test func aGoodBookHasNoProblems() async throws {
        #expect(try await kinds(Self.book()).isEmpty)
        #expect(kinds(YearBook(cover: Cover(year: 2025))).isEmpty, "nothing to print yet")
    }

    @Test func theNumberOfPagesHasToFit() async throws {
        var year = try await Self.book()
        let page = year.months[0].pages[0]
        func pages(_ count: Int) -> [Page] { (0..<count).map { _ in var new = Page(); new.placed = page.placed; new.arrangement = page.arrangement; new.title = page.title; new.text = page.text; return new } }
        year.months.remove(at: 1)
        for (count, expected) in [(24, [.tooFewPages(missing: 2)]), (25, []), (26, []), (160, []), (161, [.tooManyPages(extra: 2)])] as [(Int, [PrintProblem.Kind])] {
            year.months[0].pages = pages(count)
            #expect(kinds(year) == expected, "\(count) pages; an odd month gets an empty one at its end")
        }
        #expect(PrintCheck.problems(in: year).allSatisfy { $0.isMustFix && year.fixing($0) == nil })
    }

    @Test func textThatIsCutOffIsFoundAndShortened() async throws {
        var year = try await Self.book()
        let page = year.months[1].pages[3], long = String(repeating: "Far too much to say about this day. ", count: 200)
        year.months[1].pages[3].text = long
        year.months[1].pages[3] = try await Self.arranged(year.months[1].pages[3])
        let found = try #require(PrintCheck.problems(in: year).first)
        #expect(found.kind == .textIsCut(page.id) && found.isMustFix)
        #expect(found.month == 7 && found.page == 18 && found.spread == year.months[1].pages[2].id)
        try expectFixed(year, .shorten)
        let short = try #require(year.fixing(found)?.year.page(page.id)?.text)
        #expect(short.count > 500 && short.hasSuffix("…") && long.hasPrefix(short.dropLast()))
    }

    @Test func aTitleThatFillsThePageIsFoundAndShortened() async throws {
        var year = try await Self.book()
        let id = year.months[0].pages[0].id
        year.months[0].pages[0].title = String(repeating: "Mountains and lakes ", count: 120)
        #expect(kinds(year) == [.titleIsCut(id)])
        try expectFixed(year, .shorten)
    }

    @Test(arguments: Cover.Side.allCases) func coverTextThatIsTooLongIsFoundAndShortened(side: Cover.Side) async throws {
        var year = try await Self.book()
        let long = String(repeating: "Twelve months and one wet tent ", count: 60)
        switch side { case .front: year.cover.subtitle = long; case .spine: year.cover.spine = long; case .back: year.cover.text = long }
        #expect(kinds(year) == [.coverTextIsCut(side)] && PrintCheck.problems(in: year)[0].isMustFix)
        try expectFixed(year, .shorten)
        #expect(year.fixing(PrintCheck.problems(in: year)[0])?.year.cover.title == "2025", "what fits stays as it is")
    }

    @Test func whatCannotBeReadIsNamed() async throws {
        let good = try await Self.book()
        let year = YearBook(cover: good.cover, months: good.months, unreadable: [.month(5), .cover])
        #expect(kinds(year) == [.unreadable(.cover), .unreadable(.month(5))])
        #expect(PrintCheck.problems(in: year).allSatisfy { $0.isMustFix && year.fixing($0) == nil })
        #expect(kinds(YearBook(cover: Cover(year: 2025), unreadable: [.month(5)])) == [.unreadable(.month(5))])
    }

    @Test func aSoftPhotoIsFoundAndMadeSmaller() async throws {
        var year = try await Self.book()
        let id = year.months[0].pages[4].id
        func put(_ width: Int, zoom: Double = 1) async throws {
            var page = Page(photos: [photo("small", w: width, h: width * 3 / 4)])
            page.placed[0].focus = Focus(x: 0.2, y: 0.4, zoom: zoom)
            page = try await Self.arranged(page)
            year.months[0].pages[4].title = ""; year.months[0].pages[4].text = ""
            year.months[0].pages[4].placed = page.placed; year.months[0].pages[4].arrangement = page.arrangement
        }
        // 250 mm wide: 1477 pixels are 150 on an inch.
        try await put(1480); #expect(kinds(year).isEmpty)
        try await put(1300); #expect(kinds(year) == [.softPhoto("small", page: id)] && !PrintCheck.problems(in: year)[0].isMustFix)
        try expectFixed(year, .makeSmaller)
        // Zoomed in: only the zoom changes, and no more than needed.
        try await put(4000, zoom: 4); try expectFixed(year, .makeSmaller)
        let page = try #require(year.fixing(PrintCheck.problems(in: year)[0])?.year.page(id)), focus = try #require(page.placed[0].focus)
        #expect(page.placed[0].slot == year.page(id)?.placed[0].slot && page.border == .thin)
        #expect(focus.x == 0.2 && page.placed[0].dpi < 160)
        // No layout of this page is small enough.
        try await put(500)
        let tiny = try #require(PrintCheck.problems(in: year).first), done = try #require(year.fixing(tiny))
        #expect(done.fix == .takeOff && done.year.page(of: "small") == nil && done.year.month(3)?.aside.map(\.id) == ["small"])
        // A page that is being arranged says nothing yet.
        year.months[0].pages[4].border = .wide
        #expect(kinds(year).isEmpty)
    }

    @Test func amongOthersTheSoftPhotoGetsASmallerPlace() async throws {
        var year = try await Self.book()
        var page = Page(photos: [photo("small", w: 1000, h: 750), photo("a"), photo("b", w: 3000, h: 4000), photo("c")])
        page.template = LayoutTemplate.all(for: 4).first { $0.id.hasPrefix("r2.0:1.0|") }?.id
        page = try await Self.arranged(page)
        #expect(page.placed[0].isSoft)
        year.months[0].pages[4] = page
        try expectFixed(year, .makeSmaller)
        let new = try #require(year.fixing(PrintCheck.problems(in: year)[0])?.year.page(page.id))
        #expect(!new.needsLayout && new.border == .thin && Set(ids(new)) == Set(ids(page)))
    }

    @Test func theLibraryKnowsBetterHowLargeAPhotoIsNow() async throws {
        let year = try await Self.book(), cropped = photo("3-5", w: 800, h: 600)
        let found = PrintCheck.problems(in: year, known: ["3-5": cropped])
        #expect(found.map(\.kind) == [.softPhoto("3-5", page: year.months[0].pages[5].id)] && found.first?.photo == cropped)
        #expect(year.fixing(found[0])?.fix == .takeOff, "judged by its size now")
    }

    @Test func aSoftCoverPhotoIsFoundAndMadeSmaller() async throws {
        var year = try await Self.book()
        year.cover.setPhoto(photo("small", w: 1800, h: 1350), on: .front)
        #expect(kinds(year) == [.softCover(.front)])
        try expectFixed(year, .makeSmaller)
        year.cover.setPhoto(photo("small", w: 400, h: 300), on: .front)
        #expect(year.fixing(PrintCheck.problems(in: year)[0])?.fix == .takeOff)
        year = try await Self.book()
        year.cover.setPhoto(photo("back", w: 1600, h: 1200), on: .back); year.cover.back?.focus = Focus(x: 0.5, y: 0.5, zoom: 3)
        #expect(kinds(year) == [.softCover(.back)])
        try expectFixed(year, .makeSmaller)
    }

    @Test func emptyPagesAreFoundUnlessTheyFillUpTheMonth() async throws {
        var year = try await Self.book()
        let empty = Page()
        year.months[0].pages[13] = empty
        #expect(kinds(year).isEmpty, "without it the month would get one anyway")
        year.months[0].pages.swapAt(2, 13)
        #expect(kinds(year) == [.emptyPage(empty.id)] && !PrintCheck.problems(in: year)[0].isMustFix)
        try expectFixed(year, .removePage)
    }

    @Test func aCoverWithoutItsPhotoIsFound() async throws {
        var year = try await Self.book()
        year.cover.front = nil
        #expect(kinds(year) == [.coverWithoutPhoto])
        try expectFixed(year, .useFirstPhoto)
        #expect(year.fixing(PrintCheck.problems(in: year)[0])?.year.cover.front?.photo.id == "3-0")
    }

    @Test func whatMustBeFixedComesFirst() async throws {
        var year = try await Self.book()
        year.cover.front = nil
        year.months[1].pages[9].text = String(repeating: "Too much. ", count: 900)
        year.months[1].pages[9] = try await Self.arranged(year.months[1].pages[9])
        #expect(PrintCheck.problems(in: year).map(\.isMustFix) == [true, false])
    }
}
