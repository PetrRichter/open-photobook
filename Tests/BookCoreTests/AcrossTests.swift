import CoreGraphics
import Foundation
import Testing
@testable import BookCore

private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.1 }

/// July with four pages of 2, 2, 1 and 1 photos, and one in the tray. The photo "wide" is a panorama on the second page.
private func book() -> YearBook {
    var month = MonthBook(year: 2025, month: 7)
    month.pages = [["a", "b"], ["wide", "c"], ["d"], ["e"]].map { ids in
        var page = Page(photos: ids.map { $0 == "wide" ? photo($0, w: 6000, h: 2000) : photo($0) })
        page.fitAtOnce()
        return page.arranged(LayoutTemplate.plain(for: ids.count)[0])
    }
    month.pages[0].title = "Lake"; month.pages[1].text = "A long day"
    for i in 0..<2 { month.pages[i].fitAtOnce() }
    month.aside = [photo("loose")]
    return YearBook(cover: Cover(year: 2025, months: [month]), months: [month])
}
private func everyPhoto(_ year: YearBook) -> [String] { year.months.flatMap { $0.pages.flatMap(ids) + $0.aside.map(\.id) }.sorted() }

@Suite struct AcrossBothPages {
    /// Which pages show a photo across, and that every page can be drawn.
    func across(_ year: YearBook) -> [Int] {
        let shown = shownPages(year.pages)
        #expect(shown.map(\.id) == year.pages.map(\.id))
        for page in shown where page.isAcross { #expect(!page.needsLayout && page.placed.count == 1) }
        for spread in year.spreads.dropFirst() {
            for page in [spread.left!, spread.right!] { #expect(spread.shown(page) == year.shownPage(page.id) && spread.isAcross == year.isAcross(page.id) && spread.shown(page).isAcross == spread.isAcross) }
        }
        return shown.indices.filter { shown[$0].isAcross }
    }

    // MARK: Making and ending one

    @Test func thePhotoGoesToTheLeftPageAndTheOthersToTheTray() throws {
        var year = book(), history = YearHistory()
        let before = year, left = year.pages[0].id, right = year.pages[1].id
        year.layAcross("wide", of: right)
        #expect(ids(year.pages[0]) == ["wide"] && year.pages[1].placed.isEmpty && year.pages[0].across == "wide")
        #expect(year.months[0].aside.map(\.id) == ["loose", "a", "b", "c"] && everyPhoto(year) == everyPhoto(before))
        #expect(across(year) == [0, 1] && year.isAcross(left) && year.isAcross(right))
        #expect(year.pages[0].title == "Lake" && year.pages[1].text == "A long day", "the words wait in the book")
        history.record(before, year)
        let made = year
        history.undo(&year); #expect(year == before, "one undo brings everything back")
        history.redo(&year); #expect(year == made)
        year.endAcross(right)
        #expect(across(year).isEmpty && ids(year.pages[0]) == ["wide"] && year.pages[0].across == nil && everyPhoto(year) == everyPhoto(before))
        history.record(made, year); history.undo(&year); #expect(year == made)
    }

    @Test func aPhotoAloneOnItsPageKeepsItsPlaceForLater() {
        var year = book()
        let page = year.pages[2]
        year.layAcross("d", of: page.id)
        #expect(year.pages[2].placed == page.placed && year.pages[2].template == page.template && across(year) == [2, 3] && year.months[0].aside.map(\.id) == ["loose", "e"])
        year.endAcross(page.id)
        #expect(year.pages[2] == page)
        #expect(year.layAcross("nobody", of: page.id).isEmpty && year.pages[2] == page && year.endAcross(page.id).isEmpty)
    }

    @Test func theLastPageOfAMonthHasItsEmptyNeighbour() {
        var year = book()
        year.edit(month: 7) { $0.pages.removeLast() }
        year.layAcross("d", of: year.pages[2].id)
        #expect(across(year) == [2, 3] && year.months[0].pages.count == 3, "the page that fills up the month is still only worked out")
    }

    // MARK: What the pages show

    @Test func bothPagesShowOnePictureAndItsWords() throws {
        var year = book()
        year.edit(month: 7) { $0.pages[1].placed[0].caption = "The whole range" }
        for i in 0..<2 { var page = year.pages[i]; page.put(Note(.plain, "Here", x: 100, y: 100)); year.put(page) }
        year.setPageNumbers(true)
        year.layAcross("wide", of: year.pages[1].id)
        let shown = shownPages(year.pages), left = shown[0], right = shown[1], a = left.placed[0], b = right.placed[0]
        #expect(a.slot == Slot(x: -3, y: -3, width: 546, height: 276) && b.slot == Slot(x: -273, y: -3, width: 546, height: 276))
        let one = a.slot.covered(byAspect: 3, focus: a.shown), two = b.slot.covered(byAspect: 3, focus: b.shown)
        #expect(one.x == two.x + 270 && one.y == two.y && one.width == two.width, "the same picture, one page further")
        #expect(left.ground == Slot(x: 0, y: 0, width: 540, height: 270) && right.ground == Slot(x: -270, y: 0, width: 540, height: 270))

        func texts(_ page: Page, _ place: Int) -> [String] { page.words(with: year.pageNumbers![place]).compactMap { if case .text(let string, _, _, _, _) = $0 { string } else { nil } } }
        #expect(texts(left, 0) == ["The whole range"] && texts(right, 1).isEmpty, "no title, no text, no number")
        #expect([left, right].allSatisfy { page in page.words.contains { if case .note = $0 { true } else { false } } })
        let caption = try #require(left.captionArea(0))
        #expect(caption.x >= 5 && caption.x + caption.width <= 265 && caption.y + caption.height < 265 && left.captionLettering.ink == TextStyle.Colour.white.ink)
        #expect(left.captionPoints == 12 && year.pages[0].captionPoints == 9, "larger on the photo, as ever on paper")
    }

    // MARK: When it no longer fits

    @Test func whereItCannotLieAcrossItIsAPhotoOnItsPage() {
        var year = book()
        year.layAcross("wide", of: year.pages[1].id)
        let pages = year.pages.map(\.id), made = year
        func expect(_ wanted: [Int], _ what: String, _ change: (inout YearBook) -> Void) {
            year = made; change(&year)
            #expect(across(year) == wanted, "\(what)")
            #expect(everyPhoto(year) == everyPhoto(made), "\(what)")
        }
        expect([], "moved to the right side") { $0.movePage(pages[0], to: pages[1]) }
        expect([0, 1], "and back again") { $0.movePage(pages[0], to: pages[1]); $0.movePage(pages[0], to: pages[1]) }
        expect([], "a page before it is gone") { $0.movePage(pages[2], to: pages[0]) }
        expect([0, 1], "a new page after it is as empty as the one before") { $0.edit(monthOf: pages[0]) { $0.addPage(after: pages[0]) } }
        expect([], "a full one moves up beside it") { $0.edit(monthOf: pages[1]) { $0.deletePage(pages[1]) } }
        expect([2, 3], "a double page moves with it") { $0.moveSpread(pages[0], to: pages[2]) }
        expect([], "another photo on the right") { $0.drop(photo("loose"), on: .add(pages[1])) }
        expect([], "another photo on the left") { $0.drop(photo("loose"), on: .add(pages[0])) }
        expect([], "to the tray") { $0.drop(photo("wide", w: 6000, h: 2000), on: .loose(7)) }
        expect([], "to the tray, and another one in its place") { $0.drop(photo("wide", w: 6000, h: 2000), on: .loose(7)); $0.drop(photo("a"), on: .add(pages[0])) }
        expect([], "to the tray and back, nothing lies across by itself") { $0.drop(photo("wide", w: 6000, h: 2000), on: .loose(7)); $0.drop(photo("wide", w: 6000, h: 2000), on: .add(pages[0])) }
        expect([], "back in the place of another one") { year in
            year.drop(photo("wide", w: 6000, h: 2000), on: .loose(7)); year.drop(photo("a"), on: .add(pages[0])); year.drop(photo("wide", w: 6000, h: 2000), on: .replace("a"))
        }
        expect([], "more photos asked for") { $0.setCount(2, on: pages[0], from: $0.months[0].aside) }
        #expect(year.pages[0].across == nil)
    }

    /// The crop for both pages goes when the photo shows on one again, whatever the way there.
    @Test func aCropForBothPagesStaysOnBothPages() {
        var year = book()
        year.layAcross("wide", of: year.pages[1].id)
        let pages = year.pages.map(\.id), wide = photo("wide", w: 6000, h: 2000), both = Focus(x: 0.2, y: 0.5, zoom: 2)
        year.edit(month: 7) { $0.setFocus("wide", both) }
        let made = year
        func focus(_ change: (inout YearBook) -> Void) -> Focus? {
            year = made; change(&year); year.forgetCrops(since: made)
            return year.page(of: "wide")?.placed.first { $0.id == "wide" }?.focus
        }
        #expect(focus { _ in } == both, "as long as it lies across it stays")
        #expect(focus { $0.moveSpread(pages[0], to: pages[2]) } == both)
        #expect(focus { $0.movePage(pages[0], to: pages[1]) } == nil)
        #expect(focus { $0.drop(photo("loose"), on: .add(pages[1])) } == nil)
        #expect(focus { $0.drop(wide, on: .add(pages[3])) } == nil)
        #expect(focus { $0.drop(wide, on: .loose(7)); $0.drop(wide, on: .add(pages[3])) } == nil)
        let other = Focus(x: 0.7, y: 0.5, zoom: 1.5)
        #expect(focus { $0.movePage(pages[0], to: pages[1]); $0.edit(month: 7) { $0.setFocus("wide", other) } } == other, "one chosen since is somebody's wish")
    }

    @Test func anotherShapeOfTheBookKeepsIt() {
        var year = book()
        year.layAcross("wide", of: year.pages[1].id)
        year.choose(.saal28x19)
        #expect(across(year) == [0, 1] && near(shownPages(year.pages)[0].placed[0].slot.height, year.pageHeight! + 6))
    }

    @Test func aDroppedPhotoTakesItsPlaceOnEitherPage() {
        var year = book()
        year.layAcross("wide", of: year.pages[1].id)
        let (left, right) = (year.pages[0].id, year.pages[1].id)
        for page in [left, right] {
            for x in [2.0, 135, 268] {
                #expect(year.dropTarget(for: "loose", x: x, y: 100, on: page) == .replace("wide"))
                #expect(year.dropTarget(for: "d", x: x, y: 100, on: page) == .swap("wide"))
                #expect(year.dropTarget(for: "wide", x: x, y: 100, on: page) == nil)
            }
        }
        year.drop(photo("loose"), on: .replace("wide"))
        #expect(across(year) == [0, 1] && ids(year.pages[0]) == ["loose"] && year.months[0].aside.contains { $0.id == "wide" })
        year.drop(photo("d"), on: .swap("loose"))
        #expect(across(year) == [0, 1] && ids(year.pages[0]) == ["d"] && ids(year.pages[2]) == ["loose"])
    }

    @Test func triedOnVersionsShowBothPages() {
        var year = book()
        let before = year, plain = year.pages
        #expect(year.shown(with: [plain[2].id: plain[2]]) == [plain[2].id: plain[2]])
        year.layAcross("wide", of: plain[1].id)
        var ended = year.pages[0]
        ended.endAcross()
        let shown = year.shown(with: [ended.id: ended])
        #expect(shown[ended.id] == ended && shown[plain[1].id] == year.pages[1] && shown.count == 2, "the page beside it gets its words back")
        let made = before.shown(with: [year.pages[0].id: year.pages[0], year.pages[1].id: year.pages[1]])
        #expect(made.count == 2 && made.values.allSatisfy(\.isAcross))
    }

    // MARK: Files

    @Test func booksFromBeforeOpenAndSaveUnchanged() throws {
        let coder = JSONEncoder()
        coder.outputFormatting = .sortedKeys
        #expect(!String(decoding: try coder.encode(book().months[0]), as: UTF8.self).contains("across"))
        let old = Data("""
        {"aside":[],"month":7,"pages":[{"border":"thin","id":"CE9E8D4E-782A-45B5-8F74-5B711C3959A9","placed":[{"photo":{"date":773053740,"height":3000,"id":"a","width":4000},"slot":{"height":187.5,"width":250,"x":10,"y":41.25}}],"style":"normal","text":"","title":""}],"year":2025}
        """.utf8)
        let opened = try JSONDecoder().decode(MonthBook.self, from: old)
        #expect(try coder.encode(opened) == old && shownPages(yearPages([opened])) == yearPages([opened]))
        var year = book()
        year.layAcross("wide", of: year.pages[1].id)
        let month = try JSONDecoder().decode(MonthBook.self, from: coder.encode(year.months[0]))
        #expect(month == year.months[0] && month.pages[0].across == "wide")
        year.endAcross(year.pages[0].id)
        #expect(!String(decoding: try coder.encode(year.months[0]), as: UTF8.self).contains("across"))
    }

    // MARK: The crop

    func placed(_ aspect: Double, _ subject: PhotoSubject?) -> Placed {
        var page = Page(photos: [photo("one", w: Int(3000 * aspect), h: 3000)])
        page.placed[0].subject = subject; page.across = "one"
        return laidAcross(page, Page())!.left.placed[0]
    }
    func subject(_ x: Double, _ width: Double, hasFaces: Bool = true) -> PhotoSubject { PhotoSubject(x: x, y: 0.4, width: width, height: 0.2, hasFaces: hasFaces) }

    @Test func theFirstCropKeepsFacesOffTheFold() {
        for x in stride(from: 0.05, through: 0.85, by: 0.05) {
            let seen = placed(3, subject(x, 0.1))
            #expect(!seen.liesOnFold && !seen.cutsFace(on: Slot(x: 0, y: 0, width: 540, height: 270)), "\(x)")
        }
        let middle = placed(3, subject(0.45, 0.1))
        #expect(middle.shown != .middle && placed(3, nil).shown == nil)
        // No higher than the paper is wide: there is no room to the sides.
        #expect(placed(1.5, subject(0.45, 0.1)).liesOnFold && placed(1.5, subject(0.45, 0.1, hasFaces: false)).liesOnFold)
        #expect(!placed(1.5, subject(0.1, 0.1)).liesOnFold && !placed(1.5, nil).liesOnFold)
        #expect(placed(1.5, subject(0.1, 0.8)).liesOnFold && !placed(1.5, subject(0.1, 0.8, hasFaces: false)).liesOnFold, "a wide landscape has to be there, faces are said")
    }

    @Test func aPhotoLaidAcrossIsLookedAt() {
        // Whole on its own page, as an automatic layout has it.
        var old = book(), single = old.pages[2]
        single.template = nil; single.fitAtOnce(); old.put(single)
        #expect(!old.pages[2].placed[0].isCropped)
        var year = old
        year.layAcross("d", of: old.pages[2].id)
        #expect(year.unseen(since: old) == [.page(photo("d"))])
        #expect(year.cropped([.page(photo("d")), .page(photo("e"))]) == [.page(photo("d"))])
        year.endAcross(old.pages[2].id)
        #expect(year.cropped([.page(photo("d"))]).isEmpty)
    }

    // MARK: The print check

    func printed(_ subject: PhotoSubject?, _ focus: Focus?, w: Int = 6000, h: Int = 2700) async throws -> (year: YearBook, page: UUID) {
        var year = try await PrintChecks.book(), page = Page(title: String(repeating: "far too long ", count: 200), photos: [photo("one", w: w, h: h)])
        page.fitAtOnce()
        year.months[0].pages[4] = page; year.months[0].pages[5].placed = []; year.months[0].pages[5].title = ""; year.months[0].pages[5].text = ""
        year.layAcross("one", of: page.id)
        year.change(page.id) { $0.placed[0].subject = subject; $0.placed[0].focus = focus }
        #expect(year.isAcross(page.id))
        return (year, page.id)
    }
    /// Without the title that waits: all these pages have one.
    func problems(_ year: YearBook) -> [PrintProblem] { PrintCheck.problems(in: year).filter { if case .wordsWait = $0.kind { false } else { true } } }
    func kinds(_ year: YearBook) -> [PrintProblem.Kind] { problems(year).map(\.kind) }
    /// The first problem solved.
    func fixed(_ year: YearBook) -> (fix: PrintFix, year: YearBook, pages: Set<UUID>)? { problems(year).first.flatMap(year.fixing) }

    @Test func wordsThatAreNotPrintedAreSaidOnce() async throws {
        var (year, page) = try await printed(nil, nil)
        let right = try #require(year.openPages(with: page)?.right.id)
        year.change(right) { $0.text = "Nobody would read this." }
        let found = PrintCheck.problems(in: year)
        #expect(found.map(\.kind) == [.wordsWait(page)] && found.first?.isMustFix == false && found.first?.page == 5)
        #expect(found.first.flatMap(year.fixing) == nil, "only the person knows which is wanted")
        year.change(page) { $0.title = "" }
        #expect(PrintCheck.problems(in: year).first?.page == 6, "the page the words belong to")
        year.change(right) { $0.text = "" }
        #expect(PrintCheck.problems(in: year).isEmpty)
    }

    @Test func faceOnTheFoldIsFoundAndMoved() async throws {
        #expect(kinds(try await printed(nil, nil).year).isEmpty, "the title waits, and the right page is not an empty one")
        #expect(kinds(try await printed(subject(0.48, 0.04), nil).year).isEmpty, "the first crop has found room")
        for isFace in [true, false] {
            let (year, page) = try await printed(subject(0.48, 0.04, hasFaces: isFace), .middle), problem = try #require(problems(year).first)
            #expect(kinds(year) == [.onFold("one", page: page, isFace: isFace)] && !problem.isMustFix && problem.photo?.id == "one" && problem.page == 5)
            let done = try #require(year.fixing(problem))
            #expect(done.fix == .moveOffFold && done.pages.isEmpty && kinds(done.year).isEmpty && done.year.page(page)?.placed[0].focus?.zoom == 1)
        }
        // A photo without room to the sides is zoomed in a little, but only as long as it stays sharp.
        let (year, page) = try await printed(subject(0.49, 0.02), nil, w: 6000, h: 4000)
        #expect(kinds(year) == [.onFold("one", page: page, isFace: true)])
        let done = try #require(fixed(year)), zoom = try #require(done.year.page(page)?.placed[0].focus?.zoom)
        #expect(kinds(done.year).isEmpty && zoom > 1 && zoom <= 1.5)
        let small = try await printed(subject(0.49, 0.02), nil, w: 3300, h: 2200).year
        #expect(!kinds(small).isEmpty && fixed(small) == nil)
    }

    @Test func aFaceCutAtTheOuterEdgeComesBack() async throws {
        let (year, page) = try await printed(subject(0.02, 0.05), Focus(x: 1, y: 0.5))
        #expect(kinds(year) == [.cutFace("one", page: page)])
        let done = try #require(fixed(year))
        #expect(done.fix == .showFace && kinds(done.year).isEmpty)
    }

    @Test func itIsSoftAtTheSizeOfBothPages() async throws {
        // 3000 pixels are sharp on one page, not on two.
        let (year, page) = try await printed(nil, nil, w: 3000, h: 2000), problem = try #require(problems(year).first)
        #expect(kinds(year) == [.softPhoto("one", page: page)])
        let shown = try #require(year.shownPage(page)), done = try #require(year.fixing(problem))
        #expect(near(shown.placed[0].dpi, 3000 / (546 / 25.4)))
        #expect(done.fix == .makeSmaller && !done.year.isAcross(page) && ids(done.year.page(page)!) == ["one"])
        #expect(!kinds(done.year).contains(.softPhoto("one", page: page)))
        // Only zoomed in too far.
        let zoomed = try await printed(nil, Focus(x: 0.5, y: 0.5, zoom: 3)), other = try #require(fixed(zoomed.year))
        #expect(other.fix == .makeSmaller && other.year.isAcross(zoomed.page) && kinds(other.year).isEmpty)
        let hopeless = try await printed(nil, nil, w: 200, h: 100), gone = try #require(fixed(hopeless.year))
        #expect(gone.fix == .takeOff && gone.year.page(of: "one") == nil && gone.year.months[0].aside.contains { $0.id == "one" })
    }
}

/// The two halves in the files, read back with `PrintedFile`.
@Suite struct AcrossInPrint {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")

    /// Four pages, a photo across the first two, chosen by hand to lie a little to the side.
    func book(_ product: PrintProduct) -> YearBook {
        var year = YearBook(cover: Cover(year: 2026)), month = MonthBook(year: 2026, month: 7)
        year.cover.choose(product); year.cover.template = Preflight.format(product, pages: 4).sizes
        month.pages = [Page(title: "Waiting", photos: [photo("wide", w: 6000, h: 2000)]), Page(title: "Waiting too"), Page(title: "Lake"), Page()]
        for i in month.pages.indices { month.pages[i].height = year.cover.format.pageHeight; month.pages[i].fitAtOnce() }
        year.months = [month]
        year.setPageNumbers(true)
        year.layAcross("wide", of: month.pages[0].id)
        year.edit(month: 7) { $0.setFocus("wide", Focus(x: 0.2, y: 0.5, zoom: 1.2)) }
        return year
    }

    @Test(arguments: PrintProduct.all) func theHalvesAreOnePictureAndMeetAtTheFold(product: PrintProduct) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let year = book(product), format = year.cover.format, side = try #require(product.page), bleed = product.bleed
        var asked: [Int] = []
        try await writePDF(year.pages, to: url, format: format, numbers: year.pageNumbers) { asked.append($1); return solid(600, $0.id == "wide" ? 200 : 450, red: 1) }
        let file = try PrintedFile(url), slot = shownPages(year.pages)[0].placed[0]
        // The whole picture, wider than both pages, at 300 dpi of its real size. The printer's bleed is a little more or less than the app's.
        let whole = slot.slot.covered(byAspect: 3, focus: slot.focus).width * format.scale
        #expect(asked.allSatisfy { abs(Double($0) / (whole / 25.4 * 300) - 1) < 0.03 }, "\(asked)")
        if product.hasSpreads {
            let sheet = file.sheets[0], picture = try #require(sheet.pictures.first)
            #expect(sheet.pictures.count == 1 && asked.count == 1 && sheet.texts.isEmpty, "drawn once, without words or numbers")
            #expect(near(picture.box.minX, 0) && near(picture.box.width, sheet.width) && near(picture.box.height, sheet.height) && abs(picture.whole.width / whole - 1) < 0.03)
            let ink = try Ink(url, page: 1), fold = bleed + side.width
            for x in [0.5, fold - 0.3, fold, fold + 0.3, sheet.width - 0.5] { #expect(ink.isRed(x, sheet.height / 2), "\(x)") }
            return
        }
        #expect(asked.count == 2 && file.sheets[0].pictures.isEmpty, "the empty page at the start")
        let left = file.sheets[1], right = file.sheets[2], a = try #require(left.pictures.first), b = try #require(right.pictures.first)
        #expect(left.pictures.count == 1 && right.pictures.count == 1 && left.texts.isEmpty && right.texts.isEmpty)
        for (sheet, picture) in [(left, a), (right, b)] { #expect(near(picture.box.minX, 0) && near(picture.box.minY, 0) && near(picture.box.maxX, sheet.width) && near(picture.box.maxY, sheet.height), "\(picture.box)") }
        // Counted from where the finished pages meet, both lie at the same place: no gap, and no strip twice.
        #expect(abs((a.whole.minX - left.trim.maxX) - (b.whole.minX - right.trim.minX)) < 0.01 && abs((a.whole.maxX - left.trim.maxX) - (b.whole.maxX - right.trim.minX)) < 0.01, "\(a.whole), \(b.whole)")
        #expect(abs(a.whole.minY - b.whole.minY) < 0.01 && abs(a.whole.height - b.whole.height) < 0.01 && abs(a.whole.width / whole - 1) < 0.03)
        let over = product.bleedsAtFold ? bleed : 0
        #expect(near(a.box.maxX, left.trim.maxX + over) && near(b.box.minX, right.trim.minX - over), "it goes on into the bleed at the fold only where there is one")
        let first = try Ink(url, page: 2), second = try Ink(url, page: 3)
        #expect(first.isRed(left.trim.maxX - 0.3, left.height / 2) && second.isRed(right.trim.minX + 0.3, right.height / 2))
    }

    @Test(arguments: [PrintProduct.saal28, .saal28x19, .ceweXL, .bookfactoryMaxi]) func aProofShowsItWhole(product: PrintProduct) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let year = book(product), side = try #require(product.page)
        try await writeProof(year, to: url) { _, _ in solid(600, 200, red: 1) }
        let sheet = try PrintedFile(url).sheets[1], picture = try #require(sheet.pictures.first)
        #expect(sheet.pictures.count == 1 && sheet.texts.isEmpty && near(sheet.width, 2 * side.width))
        #expect(near(picture.box.minX, 0) && near(picture.box.maxX, 2 * side.width) && near(picture.box.minY, 0) && near(picture.box.maxY, side.height))
    }
}
