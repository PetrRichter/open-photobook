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
        let long = String(repeating: "Twelve months and one wet tent ", count: 200)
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

    @Test func theFirstPhotoForTheCoverIsOneThatIsSharpThere() async throws {
        var year = try await Self.book()
        // Too few pixels for the front, enough for the small places on their pages.
        for (i, width) in [(0, 400), (1, 1500)] {
            var page = Page(title: "Day \(i)", photos: [photo("3-\(i)", w: width, h: width * 3 / 4), photo("big \(i)")])
            page = try await Self.arranged(page); year.months[0].pages[i] = page
        }
        year.cover.setPhoto(year.months[0].pages[0].placed.first { $0.id == "3-0" }?.photo, on: .front)
        let soft = try #require(PrintCheck.problems(in: year).first { $0.kind == .softCover(.front) }), without = try #require(year.fixing(soft))
        #expect(without.fix == .takeOff)
        func front(_ gone: Set<String>) -> Cover? {
            PrintCheck.problems(in: without.year, gone: gone).first { $0.kind == .coverWithoutPhoto }.flatMap(without.year.fixing)?.year.cover
        }
        let first = try #require(front([]))
        #expect(first.front?.photo.id.hasPrefix("big") == true && first.design == .full, "not the same photo again")
        #expect(front(["big 0"])?.front?.photo.id == "big 1", "nor one that is gone")
        // When all photos are small, one that is sharp with paper around it, or none.
        var small = without.year
        small.months = [small.months[0]]
        for i in small.months[0].pages.indices { small.months[0].pages[i].placed.removeAll { $0.id != "3-1" } }
        func only(_ year: YearBook) -> Cover? { PrintCheck.problems(in: year).first { $0.kind == .coverWithoutPhoto }.flatMap(year.fixing)?.year.cover }
        #expect(only(small)?.design == .framed && only(small)?.front?.photo.id == "3-1")
        for i in small.months[0].pages.indices { small.months[0].pages[i].placed = [] }
        #expect(only(small) == nil)
    }

    // MARK: Photos that are gone

    @Test func aPhotoThatIsGoneIsNamedWithItsPage() async throws {
        let year = try await Self.book(), page = year.months[0].pages[5].id
        var found = PrintCheck.problems(in: year, gone: ["3-5", "from another book"])
        #expect(found.map(\.kind) == [.missingPhoto("3-5", page: page)] && found[0].isMustFix && found[0].page == 6 && found[0].photo?.id == "3-5")
        let done = try #require(year.fixing(found[0]))
        #expect(done.fix == .takeOff && done.year.page(of: "3-5") == nil && done.year.months[0].aside.map(\.id) == ["3-5"])
        // On the cover and on its page.
        found = PrintCheck.problems(in: year, gone: ["3-0"])
        #expect(found.map(\.kind) == [.missingCover(.front), .missingPhoto("3-0", page: year.months[0].pages[0].id)])
        #expect(year.fixing(found[0])?.year.cover.front == nil && year.fixing(found[0])?.fix == .takeOff)
        // Also while the page waits for its layout, and nothing is said about how sharp it would be.
        var waiting = year
        waiting.months[0].pages[5].placed[0].photo = photo("3-5", w: 100, h: 75); waiting.months[0].pages[5].border = .wide
        #expect(kinds(waiting) == [])
        #expect(PrintCheck.problems(in: waiting, gone: ["3-5"]).map(\.kind) == [.missingPhoto("3-5", page: page)])
    }

    @Test func whenMostPhotosAreAwayItIsSaidOnce() async throws {
        let year = try await Self.book(), all = year.photoIDs
        #expect(all.count == 28)
        let found = PrintCheck.problems(in: year, gone: all)
        #expect(found.map(\.kind) == [.missingPhotos(count: 28)] && found[0].isMustFix && year.fixing(found[0]) == nil, "nobody should empty the book because a disk is away")
        #expect(PrintCheck.problems(in: year, gone: Set(all.sorted().prefix(15))).map(\.kind) == [.missingPhotos(count: 15)])
        #expect(PrintCheck.problems(in: year, gone: Set(all.sorted().suffix(14))).count == 14)
    }

    // MARK: The cover's title and faces

    /// A book whose cover shows this photo with a face around `y`.
    func cover(_ photo: Photo, faceAt y: Double, _ focus: Focus? = nil) async throws -> YearBook {
        var year = try await Self.book()
        year.cover.setPhoto(photo, on: .front)
        year.cover.see(PhotoSubject(x: 0.45, y: y - 0.05, width: 0.1, height: 0.1, hasFaces: true), on: .front)
        year.cover.front?.focus = focus
        return year
    }

    @Test func aFaceUnderATitleThatMovedIsSaidAgain() async throws {
        var year = try await cover(photo("wide"), faceAt: 0.5)
        year.cover.front?.subject = PhotoSubject(x: 0.45, y: 0.05, width: 0.1, height: 0.9, hasFaces: true)
        func accepted() -> [Bool] { PrintCheck.problems(in: year).filter { $0.kind == .faceUnderTitle }.map(\.isAccepted) }
        let found = try #require(PrintCheck.problems(in: year).first { $0.kind == .faceUnderTitle })
        #expect(found.state?.split(separator: " ").count == 7, "as in books saved before titles could move")
        year.accept(found)
        #expect(accepted() == [true])
        year.cover.place = .top
        #expect(accepted() == [false])
        year.cover.place = nil; year.cover.design = .over
        #expect(accepted() == [false])
        year.cover.design = .full
        #expect(accepted() == [true])
    }
    /// It may be somebody's own design: no fix puts a title and paper around it.
    @Test func onlyThePhotoStaysOnlyThePhoto() async throws {
        var year = try await cover(photo("small", w: 1800, h: 1350), faceAt: 0.02)
        for problem in PrintCheck.problems(in: year) { #expect(problem.kind != .softCover(.front) || year.fixing(problem)?.year.cover.design == .framed) }
        year.cover.design = .photo
        let found = PrintCheck.problems(in: year)
        #expect(found.contains { $0.kind == .softCover(.front) })
        for problem in found { #expect(year.fixing(problem).map { $0.year.cover.design == .photo } != false) }
        year.cover.setPhoto(nil, on: .front)
        for problem in PrintCheck.problems(in: year) { #expect(year.fixing(problem).map { $0.year.cover.design == .photo } != false) }
    }

    @Test func aFaceUnderTheCoversTitleIsFoundAndShown() async throws {
        // A photo as high as this has room to move up.
        let tall = try await cover(photo("tall", w: 3000, h: 5000), faceAt: 0.7, Focus(x: 0.5, y: 0.4))
        #expect(kinds(tall) == [.faceUnderTitle] && !PrintCheck.problems(in: tall)[0].isMustFix)
        try expectFixed(tall, .showFace)
        #expect(tall.fixing(PrintCheck.problems(in: tall)[0])?.year.cover.design == .full)
        // A wide one has none: it gets smaller, with the title under it.
        let wide = try await cover(photo("wide"), faceAt: 0.78)
        #expect(kinds(wide) == [.faceUnderTitle])
        try expectFixed(wide, .framePhoto)
        #expect(wide.fixing(PrintCheck.problems(in: wide)[0])?.year.cover.design == .framed)
        #expect(kinds(try await cover(photo("wide"), faceAt: 0.3)).isEmpty)
        // Without a title there is no strip of paper.
        var bare = wide
        bare.cover.title = ""; #expect(kinds(bare).isEmpty)
        // A face that is cut does not go under the title instead.
        let cut = try await cover(photo("tall", w: 3000, h: 5000), faceAt: 0.9, Focus(x: 0.5, y: 0))
        #expect(kinds(cut) == [.cutCoverFace(.front)])
        let done = try #require(cut.fixing(PrintCheck.problems(in: cut)[0]))
        #expect(kinds(done.year).isEmpty, "\(kinds(done.year))")
    }

    // MARK: Words

    @Test func wordsInTheColourOfTheirPaperAreFoundAndGetTheColourOfTheLook() async throws {
        var year = try await Self.book()
        year.cover.spineStyle = TextStyle(size: 20, colour: .navy); year.cover.textStyle = TextStyle(colour: .black)
        for page in [2, 5] { year.months[0].pages[page].titleStyle = TextStyle(align: .center, colour: .white) }
        year.months[0].pages[2].look = .night
        #expect(kinds(year) == [.faintText] && PrintCheck.problems(in: year)[0].page == 6 && PrintCheck.problems(in: year)[0].pages == 1)
        // Its serifs need another height than the letters of white and night: arranged again as in the app, so that only the colours are left to change.
        for id in year.months[0].setLook(.warm) { let page = try await Self.arranged(try #require(year.page(id))); year.change(id) { $0 = page } }
        year.cover.look = .forest
        let found = PrintCheck.problems(in: year)
        #expect(found.map(\.kind) == [.faintCoverText(.spine), .faintText] && found[1].page == 3 && found[1].pages == 2 && !found[0].isMustFix, "there is no text on the back")
        let cover = try #require(year.fixing(found[0])), pages = try #require(year.fixing(found[1]))
        #expect(cover.fix == .automaticColour && cover.year.cover.spineStyle == TextStyle(size: 20) && cover.year.cover.textStyle?.colour == .black)
        #expect(pages.fix == .automaticColour && pages.pages.isEmpty && pages.year.months[0].pages[5].titleStyle == TextStyle(align: .center))
        #expect(kinds(pages.year) == [.faintCoverText(.spine)])
    }

    @Test func whatLiesOnAPhotoIsNotFaint() async throws {
        var year = try await Self.book(), page = year.months[0].pages[2]
        page.titleStyle = TextStyle(colour: .white); page.titlePlace = .over; page = try await Self.arranged(page)
        let over = page.placed[0].slot
        page.put(Note(.plain, "Hello", x: over.x + 20, y: over.y + 20, style: TextStyle(colour: .white)))
        year.months[0].pages[2] = page
        #expect(kinds(year).isEmpty)
        page.put(Note(.bubble, "Hello", x: over.x + 20, y: over.y + 20, style: TextStyle(colour: .white)))
        year.months[0].pages[2] = page
        #expect(kinds(year) == [.faintText], "a bubble is white itself")
        let done = try #require(year.fixing(PrintCheck.problems(in: year)[0]))
        #expect(kinds(done.year).isEmpty && done.year.page(page.id)?.titleStyle?.colour == .white)
    }

    @Test func noLookIsFaintByItself() {
        for look in Look.allCases { #expect(look.ink.contrast(to: look.paper) > 7) }
        #expect(abs(Look.hex(0xFFFFFF).contrast(to: Look.hex(0x000000)) - 21) < 0.001)
    }

    @Test func smallWordsAreCountedAndGetLargerOnAllPagesAtOnce() async throws {
        var year = try await Self.book()
        // The app's own 9 pt under photos, in the serifs of this look, for which Saal advises 10.
        for page in [1, 4, 9] { year.months[1].pages[page].look = .warm; year.months[1].pages[page].placed[0].caption = "By the lake"; year.months[1].pages[page] = try await Self.arranged(year.months[1].pages[page]) }
        year.months[1].pages[4].put(Note(.plain, "Tiny", x: 20, y: 20, style: TextStyle(size: 6)))
        let problem = try #require(PrintCheck.problems(in: year).first)
        #expect(kinds(year) == [.smallText(points: 9, least: 10)] && problem.pages == 3 && problem.page == 16)
        var done = try #require(year.fixing(problem))
        #expect(done.fix == .makeLarger && done.pages.isSubset(of: [1, 4, 9].map { year.months[1].pages[$0].id }))
        for id in done.pages { let page = try await Self.arranged(try #require(done.year.page(id))); done.year.change(id) { $0 = page } }
        #expect(kinds(done.year).isEmpty, "\(kinds(done.year))")
        #expect(done.year.months[1].pages[4].captionStyle == TextStyle(size: 10) && done.year.months[1].pages[4].notes?[0].style?.size == 10 && done.year.months[1].pages[4].textStyle == nil)
        #expect(done.year.months[0] == year.months[0])
        // In a small book all sizes are counted from its own page.
        year.choose(.saal19)
        for m in year.months.indices { for p in year.months[m].pages.indices { year.months[m].pages[p] = try await Self.arranged(year.months[m].pages[p]) } }
        done = try #require(PrintCheck.problems(in: year).first { if case .smallText = $0.kind { true } else { false } }.flatMap(year.fixing))
        #expect(!kinds(done.year).contains { if case .smallText = $0 { true } else { false } })
    }

    // MARK: Pages the printer needs

    @Test func missingPagesCanBeAddedEmpty() async throws {
        var year = try await Self.book()  // 28 pages
        year.cover.choose(.ceweXL)
        let problem = try #require(PrintCheck.problems(in: year).first)
        #expect(problem.kind == .wrongStep(missing: 4))
        let done = try #require(year.fixing(problem))
        #expect(done.fix == .addPages(4) && done.pages.isEmpty && done.year.pages.count == 32 && done.year.months[0] == year.months[0])
        #expect(kinds(done.year).isEmpty, "they are no empty pages to worry about")
        // A month with an odd number of pages has an empty one at its end by itself.
        year.months[1].pages.removeLast()
        #expect(year.pages.count == 28 && year.fixing(problem)?.year.pages.count == 32)
        // Far too few are no book yet.
        year.months[1].pages = Array(year.months[1].pages.prefix(4)); year.cover.choose(.saal28)
        #expect(kinds(year) == [.tooFewPages(missing: 8)] && year.fixing(PrintCheck.problems(in: year)[0]) == nil)
    }

    // MARK: What is fine as it is

    @Test func aWarningCanBeAccepted() async throws {
        var year = try await Self.book()
        let id = year.months[0].pages[4].id
        func zoom(_ zoom: Double) { year.months[0].pages[4].placed[0].focus = Focus(x: 0.4, y: 0.4, zoom: zoom) }
        zoom(4)
        let soft = try #require(PrintCheck.problems(in: year).first), old = year
        #expect(soft.kind == .softPhoto("3-4", page: id) && !soft.isAccepted)
        year.accept(soft); year.accept(soft)
        #expect(PrintCheck.problems(in: year).map(\.isAccepted) == [true] && year.cover.accepted?.count == 1)
        #expect(year.changes(since: old) == [.cover] && year.printsLike(old) && year.changedPlaces(since: old).spreads.isEmpty, "the book looks as before")
        // Its place in the book and its id in the library may change.
        year.move(["3-4": "new"])
        #expect(PrintCheck.problems(in: year).map(\.isAccepted) == [true])
        // Cropped anew it is another problem.
        year = old; year.accept(soft); zoom(3.2)
        #expect(PrintCheck.problems(in: year).map(\.isAccepted) == [false])
        zoom(4); year.forgetAccepted()
        #expect(year == old)
    }
    @Test func whatMustBeFixedCannotBeAccepted() async throws {
        var year = try await Self.book()
        year.months[0].pages[0].title = String(repeating: "Mountains and lakes ", count: 120)
        let before = year
        year.accept(try #require(PrintCheck.problems(in: year).first))
        #expect(year == before)
    }
    @Test func anOldCoverOpensAndSavesUnchanged() async throws {
        var cover = Cover(year: 2025)
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let old = try encoder.encode(cover)
        #expect(!String(decoding: old, as: UTF8.self).contains("accepted"))
        #expect(try JSONDecoder().decode(Cover.self, from: old).accepted == nil)
        #expect(try encoder.encode(JSONDecoder().decode(Cover.self, from: old)) == old)
        cover.accepted = AcceptedProblem(PrintProblem(kind: .emptyPage(UUID()))).map { [$0] }
        #expect(cover.accepted?.count == 1)
        #expect(try JSONDecoder().decode(Cover.self, from: encoder.encode(cover)) == cover)
        var year = YearBook(cover: cover); year.startOver()
        #expect(year.cover.accepted == nil)
    }
    @Test func smallWordsOfOneKindAreNamed() async throws {
        var year = try await Self.book()
        year.months[1].pages[1].put(Note(.plain, "Tiny", x: 20, y: 20, style: TextStyle(size: 6)))
        #expect(PrintCheck.problems(in: year).map(\.words) == [.notes])
        year.months[1].pages[2].textStyle = TextStyle(size: 6)
        #expect(PrintCheck.problems(in: year).map(\.words) == [nil], "of two kinds")
    }

    @Test func emptyPagesThatTheCountNeedsAreNoMistake() async throws {
        let page = try await Self.arranged(Page(title: "Day", photos: [photo("a")]))
        func book(_ filled: Int, _ empty: Int, _ product: PrintProduct) -> YearBook {
            var month = MonthBook(year: 2025, month: 7)
            month.pages = (0..<filled).map { _ in var new = Page(); new.placed = page.placed; new.arrangement = page.arrangement; new.title = page.title; return new } + (0..<empty).map { _ in Page() }
            var year = YearBook(cover: Cover(year: 2025, months: [month]), months: [month])
            year.cover.choose(product)
            return year
        }
        #expect(kinds(book(26, 0, .ceweXL)) == [.wrongStep(missing: 6)])
        #expect(kinds(book(26, 6, .ceweXL)).isEmpty, "taking them out would bring that back")
        #expect(kinds(book(20, 6, .saal28)).isEmpty, "the fewest pages Saal prints")
        #expect(kinds(book(28, 4, .saal28)).count == 3, "Saal prints 28 pages as well")
        // One in the middle is said all the same. It has no fix when the printer would refuse the shorter book.
        var year = book(26, 6, .ceweXL)
        let first = year.months[0].pages[26].id, second = year.months[0].pages[27].id
        year.months[0].pages.swapAt(3, 26); year.months[0].pages.swapAt(6, 27)
        #expect(kinds(year) == [.emptyPage(first), .emptyPage(second)])
        let done = try #require(year.fixing(PrintCheck.problems(in: year)[0])?.year)
        #expect(done.pages.count == 32 && kinds(done) == [.emptyPage(second)], "the month gets its last page back")
        #expect(done.fixing(PrintCheck.problems(in: done)[0]) == nil)
    }

    @Test func someShopsMayPrintFewerPages() async throws {
        let page = try await Self.arranged(Page(title: "Day", photos: [photo("a")]))
        func kinds(_ count: Int, _ product: PrintProduct, _ region: String?) -> [PrintProblem.Kind] {
            var month = MonthBook(year: 2025, month: 7)
            month.pages = (0..<count).map { _ in var new = Page(); new.placed = page.placed; new.arrangement = page.arrangement; new.title = page.title; return new }
            var year = YearBook(cover: Cover(year: 2025, months: [month]), months: [month])
            year.cover.choose(product)
            return PrintCheck.problems(in: year, region: region).map(\.kind)
        }
        for region in ["CH", "BE", "IT"] { #expect(kinds(160, .ceweSquare, region) == [.manyPagesHere(most: 152)]) }
        #expect(kinds(160, .ceweSquare, "DE").isEmpty && kinds(160, .ceweSquare, nil).isEmpty && kinds(152, .ceweSquare, "CH").isEmpty)
        #expect(kinds(176, .ceweXL, "CH").isEmpty && kinds(184, .ceweXL, "CH") == [.manyPagesHere(most: 176)])
        #expect(kinds(208, .ceweXL, "CH") == [.tooManyPages(extra: 8)] && kinds(160, .saal28, "CH").isEmpty)
    }

    @Test func aPrinterMayAskForMorePixels() async throws {
        var year = try await Self.book()
        let id = year.months[0].pages[4].id
        year.months[0].pages[4] = try await Self.arranged({ var page = year.months[0].pages[4]; page.title = ""; page.text = ""; page.placed[0].photo = photo("small", w: 2000, h: 1500); return page }())
        // 250 mm wide on the app's page, 278 at Bookfactory's Maxi: 203 and 183 dpi.
        #expect(kinds(year).isEmpty)
        year.cover.choose(.bookfactoryMaxi)
        #expect(kinds(year) == [.softPhoto("small", page: id)], "Bookfactory warns below 220")
        try expectFixed(year, .makeSmaller)
        year.cover.choose(.whiteWallGallerySquare)
        #expect(!kinds(year).contains(.softPhoto("small", page: id)) && year.cover.format.sharpness > year.cover.format.scale, "WhiteWall asks for 180")
        year.cover.choose(.saal28)
        #expect(year.cover.format.sharpness == 1)
    }

    @Test func onlyWhatIsPrintedMakesFilesOld() async throws {
        let year = try await Self.book()
        var new = year
        new.months[0].aside.append(photo("spare")); new.edit(month: 9) { $0.aside.append(photo("other")) }
        new.see([.cover(.front, photo("3-0")): PhotoSubject(x: 0.1, y: 0.1, width: 0.2, height: 0.2, hasFaces: true)])
        #expect(new != year && new.printsLike(year) && year.printsLike(year))
        new.months[0].pages[3].title = "Day three"
        #expect(!new.printsLike(year))
        new = year; new.cover.spine = "2025, our year"
        #expect(!new.printsLike(year))
    }

    @Test func whatMustBeFixedComesFirst() async throws {
        var year = try await Self.book()
        year.cover.front = nil
        year.months[1].pages[9].text = String(repeating: "Too much. ", count: 900)
        year.months[1].pages[9] = try await Self.arranged(year.months[1].pages[9])
        #expect(PrintCheck.problems(in: year).map(\.isMustFix) == [true, false])
    }
}
