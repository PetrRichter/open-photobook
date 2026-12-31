import CoreGraphics
import Foundation
import Testing
@testable import BookCore

/// Saved by the app on 27 December 2026, before there was a year model.
private let savedMonth = """
{"aside":[{"date":773053740,"height":3000,"id":"z","width":4000}],"month":7,"pages":[{"arrangement":{"area":{"height":222.775,"width":250,"x":10,"y":37.224999999999994},"count":1},"border":"thin","id":"CE9E8D4E-782A-45B5-8F74-5B711C3959A9","placed":[{"photo":{"date":773053230,"height":3000,"id":"o","width":4000},"slot":{"height":187.5,"width":250,"x":10,"y":37.224999999999994}}],"style":"month","text":"","title":"July 2025"},{"arrangement":{"area":{"height":251.65,"width":276,"x":-3,"y":-3},"count":2,"template":"r1.0:1.0,1.0"},"border":"none","id":"97E58188-D625-4834-9BC9-88EBBBE314FD","look":"night","placed":[{"photo":{"date":773053200,"height":3000,"id":"A1B2/L0/001","width":4000},"slot":{"height":251.65,"width":136,"x":-3,"y":-3}},{"focus":{"x":0.25,"y":1},"photo":{"date":773053380,"height":4000,"id":"tall","width":3000},"slot":{"height":251.65,"width":136,"x":137,"y":-3}}],"style":"normal","template":"r1.0:1.0,1.0","text":"Žluté kajaky","title":""},{"border":"thin","id":"DECE8BE9-8A7D-4D94-8E81-61F8B07F1509","placed":[],"style":"normal","text":"","title":""}],"year":2025}
"""
private let savedCover = """
{"design":"full","front":{"focus":{"x":0,"y":0.5},"photo":{"date":773053230,"height":3000,"id":"o","width":4000}},"look":"white","spine":"2025","subtitle":"","text":"","title":"2025","year":2025}
"""

private func tall(_ id: String) -> Photo { photo(id, w: 3000, h: 4000) }

private func arranged(_ title: String = "", _ photos: [Photo]) async throws -> Page { try await Page(title: title, photos: photos).laidOut(by: RowLayouter()) }

/// February: a b tall | c | d e; March: f g. All arranged.
private func sampleYear() async throws -> YearBook {
    var february = MonthBook(year: 2025, month: 2), march = MonthBook(year: 2025, month: 3)
    february.pages = [try await arranged("", [photo("a"), photo("b"), tall("tall")]), try await arranged("Ski · 3 February", [photo("c")]),
                      try await arranged("", [photo("d"), photo("e")])]
    february.aside = [photo("loose")]
    march.pages = [try await arranged("", [photo("f"), photo("g")])]
    return YearBook(cover: Cover(year: 2025, months: [february, march]), months: [february, march])
}

private func everywhere(_ year: YearBook) -> [String] { year.months.flatMap { $0.pages.flatMap(ids) + $0.aside.map(\.id) }.sorted() }

private func temporaryStore() -> BookStore { BookStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)) }

@Suite struct YearOnDisk {
    let store = temporaryStore()

    func write(_ text: String, _ name: String) throws {
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: store.folder.appending(path: name))
    }
    func json(_ name: String) throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: store.folder.appending(path: name))) as? NSDictionary)
    }

    @Test func todaysFilesOpenAndAreSavedBackUnchanged() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        try write(savedMonth, "2025-07.json"); try write(savedCover, "2025 cover.json")
        let month = try json("2025-07.json"), cover = try json("2025 cover.json")
        let year = store.load(year: 2025)
        #expect(year.months.count == 1 && year.unreadable.isEmpty && year.cover.front?.focus == Focus(x: 0, y: 0.5))
        #expect(year.month(7)?.pages.allSatisfy { !$0.needsLayout } == true)
        var parts: Set<YearPart> = [.cover, .month(7)]
        try store.save(year, &parts)
        #expect(parts.isEmpty)
        #expect(try json("2025-07.json") == month)
        #expect(try json("2025 cover.json") == cover)
    }

    @Test func onlyChangedPartsAreWritten() async throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let old = try await sampleYear()
        var year = old
        year.drop(photo("a"), on: .loose(3))
        var parts = year.changes(since: old)
        #expect(parts == [.month(2), .month(3)])
        try store.save(year, &parts)
        #expect(store.saved().map(\.month) == [2, 3])
        #expect(try store.cover(year: 2025) == nil)
        #expect(store.load(year: 2025).months == year.months)
    }

    @Test func damagedFilesAreNamedAndNeverReplaced() async throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        try write("{broken", "2025-03.json"); try write("{broken", "2025 cover.json"); try write(savedMonth, "2025-07.json")
        var year = store.load(year: 2025)
        #expect(year.unreadable == [.month(3), .cover] && year.months.map(\.month) == [7])
        let before = year
        year.drop(photo("z"), on: .loose(3)); year.drop(photo("z"), on: .cover(.front))
        year.put(MonthBook(year: 2025, month: 3))
        #expect(year == before)
        year.cover.title = "x"
        year.edit(month: 7) { $0.aside = [] }
        var parts = year.changes(since: before)
        #expect(throws: (any Error).self) { try store.save(year, &parts) }
        #expect(parts == [.cover], "the rest is saved, this is tried again next time")
        #expect(try String(contentsOf: store.folder.appending(path: "2025 cover.json"), encoding: .utf8) == "{broken")
        #expect(try store.load(year: 2025, month: 7)?.aside == [])
    }

    @Test func aMonthUndoneAwayIsSavedEmptyAndNotLoaded() async throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let empty = YearBook(cover: Cover(year: 2025))
        var year = empty, history = YearHistory(), book = MonthBook(year: 2025, month: 5)
        book.pages = [Page(photos: [photo("m")])]
        year.put(book)
        var parts = history.record(empty, year)
        #expect(year.cover.front?.photo.id == "m", "an untouched cover takes the first photo")
        try store.save(year, &parts)
        parts = history.undo(&year)
        #expect(year == empty)
        try store.save(year, &parts)
        #expect(store.load(year: 2025) == empty)
    }
}

@Suite struct Spreads {
    @Test func coverFirstThenEveryMonthOnALeftPage() async throws {
        let year = try await sampleYear(), spreads = year.spreads
        #expect(spreads.map(\.month) == [nil, 2, 2, 3])
        #expect(spreads.map(\.number) == [0, 1, 2, 3])
        #expect(spreads.map(\.trip) == [nil, "Ski · 3 February", "Ski · 3 February", nil], "a trip goes on until the next one or the month's end")
        #expect(spreads[0].left == nil && spreads[2].left.map(ids) == ["d", "e"] && spreads[2].right?.placed.isEmpty == true)
        #expect(year.pages.count == 6)
    }

    @Test func idsStayWhilePagesAreEdited() async throws {
        var year = try await sampleYear()
        let before = year.spreads, pages = year.pages.map(\.id)
        #expect(year.spreads == before, "also the page that is not saved")
        #expect(Set(before.map(\.id)).count == 4 && Set(pages).count == 6)
        year.drop(photo("a"), on: .add(before[2].left!.id))
        year.setLook(.night, on: .month(2))
        year.edit(monthOf: before[1].id) { $0.setText(before[1].id, title: "Snow") }
        #expect(year.spreads.map(\.id) == before.map(\.id) && year.pages.map(\.id) == pages)
        year.moveSpread(before[2].id, to: before[1].id)
        #expect(year.spreads.map(\.id) == [0, 2, 1, 3].map { before[$0].id })
    }

    @Test func theEmptyPageBecomesRealOnceSomethingIsOnIt() async throws {
        var year = try await sampleYear()
        let blank = try #require(year.spreads[2].right)
        #expect(year.edit(monthOf: blank.id) { $0.setText(blank.id, title: "") }?.isEmpty == true)
        #expect(year.month(2)?.pages.count == 3, "nothing was put on it")
        let shown = year.preview(dropping: photo("loose"), on: .add(blank.id))
        year.drop(photo("loose"), on: .add(blank.id))
        #expect(shown == [year.page(blank.id)])
        #expect(year.month(2)?.pages.count == 4 && year.month(2)?.pages.last?.id == blank.id)
        // The next empty page is another one.
        year.edit(monthOf: blank.id) { $0.addPage(after: nil) }
        #expect(Set(year.pages.map(\.id)).count == year.pages.count)
    }

    @Test func pagesAndSpreadsMoveWithinTheirMonth() async throws {
        var year = try await sampleYear()
        let p = year.month(2)!.pages.map(\.id), blank = year.spreads[2].right!.id, start = year
        year.moveSpread(p[2], to: p[0])
        #expect(year.month(2)!.pages.map(\.id) == [p[2], blank, p[0], p[1]], "the empty page stays beside its page")
        year.moveSpread(p[2], to: p[0])
        #expect(year == start, "and is not saved at the end")
        year.movePage(p[0], to: blank)
        #expect(year.month(2)!.pages.map(\.id) == [p[1], p[2], p[0]])
        year = start
        year.movePage(p[0], to: year.month(3)!.pages[0].id); year.moveSpread(p[0], to: year.spreads[3].id)
        #expect(year == start, "never into another month")
    }
}

@Suite struct Dropping {
    @Test func aPhotoIsInOnePlaceWhateverHappens() async throws {
        let year = try await sampleYear(), all = everywhere(year), pages = year.months.flatMap(\.pages).map(\.id)
        var targets: [DropTarget] = pages.map { .add($0) } + [.loose(2), .loose(3), .loose(9), .add(UUID()), .swap("?"), .replace("?"), .cover(.back)]
        for id in all { targets += [.swap(id), .replace(id)] }
        for id in all { for target in targets {
            var after = year
            let photo = year.page(of: id)?.placed.first { $0.id == id }?.photo ?? year.months[0].aside[0]
            let shown = year.preview(dropping: photo, on: target), waiting = after.drop(photo, on: target)
            #expect(everywhere(after) == all, "\(id) \(target)")
            #expect(shown == shown.map { after.page($0.id) }, "the drop is what the preview showed")
            #expect(waiting == Set(after.months.flatMap(\.pages).filter(\.needsLayout).map(\.id)))
        } }
    }

    @Test func toAnotherMonthAndBackInOneUndoStep() async throws {
        let start = try await sampleYear()
        var year = start, history = YearHistory()
        let march = year.month(3)!.pages[0].id, february = year.month(2)!.pages[0].id
        #expect(year.drop(photo("a"), on: .add(march)) == [february], "the page it left waits for its new layout")
        #expect(Set(ids(year.page(march)!)) == ["a", "f", "g"] && year.page(march)!.template != nil)
        #expect(history.record(start, year) == [.month(2), .month(3)])
        let moved = year
        #expect(history.undo(&year) == [.month(2), .month(3)])
        #expect(year == start && !history.canUndo)
        #expect(history.redo(&year) == [.month(2), .month(3)] && year == moved)
    }

    @Test func swappingKeepsTheSlotsWhenShapesAllow() async throws {
        var year = try await sampleYear()
        year.edit(month: 2) { $0.setFocus("a", Focus(x: 0, y: 0, zoom: 2)) }
        let slots = year.month(2)!.pages[0].placed.map(\.slot)
        #expect(year.drop(photo("a"), on: .swap("f")).isEmpty)
        #expect(ids(year.month(2)!.pages[0]) == ["f", "b", "tall"] && year.month(2)!.pages[0].placed.map(\.slot) == slots)
        #expect(year.month(2)!.pages[0].template == nil, "still automatic")
        #expect(year.month(3)!.pages[0].placed[0].focus?.zoom == 2)
        year.drop(photo("b"), on: .swap("tall"))
        #expect(ids(year.month(2)!.pages[0]) == ["f", "tall", "b"], "other shapes get a ready-made layout in the order that was asked for")
        #expect(year.month(2)!.pages[0].template != nil)
    }

    @Test func aLoosePhotoReplacesAndTheOldOneBecomesLoose() async throws {
        var year = try await sampleYear()
        year.drop(photo("loose"), on: .replace("f"))
        #expect(ids(year.month(3)!.pages[0]) == ["loose", "g"])
        #expect(year.month(2)!.aside.isEmpty && year.month(3)!.aside.map(\.id) == ["f"])
        year.drop(photo("library"), on: .swap("g"))
        #expect(ids(year.month(3)!.pages[0]) == ["loose", "library"], "a photo from no page can only replace")
        year.drop(photo("g"), on: .loose(8))
        #expect(year.months.map(\.month) == [2, 3, 8] && year.month(8)?.aside.map(\.id) == ["g"], "a month that was not filled yet")
    }

    @Test func aChosenLayoutStaysOnASwap() async throws {
        var year = try await sampleYear()
        let page = year.month(2)!.pages[0], chosen = LayoutTemplate.all(for: 3)[4].id
        year.edit(monthOf: page.id) { $0.setLayout(page.id, template: chosen, border: .wide) }  // not arranged yet
        #expect(year.drop(photo("tall"), on: .swap("a")).isEmpty)
        #expect(year.page(page.id)?.template == chosen && ids(year.page(page.id)!) == ["tall", "b", "a"])
    }

    @Test func aPhotoTwoOldMonthsShareEndsUpInOnePlace() async throws {
        let start = try await sampleYear()
        for target in [DropTarget.swap("g"), .swap("b"), .replace("g"), .loose(3), .add(start.month(2)!.pages[2].id)] {
            var year = start
            year.months[1].pages[0].placed.append(Placed(photo: photo("a"), slot: .none))
            year.months[1].aside.append(photo("a"))
            year.drop(photo("a"), on: target)
            #expect(everywhere(year) == everywhere(start), "\(target)")
        }
    }

    @Test func theCoverTakesAPhotoWithoutMovingIt() async throws {
        let start = try await sampleYear()
        var year = start
        year.drop(photo("g"), on: .cover(.back)); year.drop(photo("g"), on: .cover(.spine))
        #expect(year.cover.back?.photo.id == "g" && year.months == start.months)
        #expect(year.changes(since: start) == [.cover])
    }

    @Test func thePlaceOnThePageDecides() async throws {
        let year = try await sampleYear(), page = year.month(2)!.pages[2]  // d and e side by side, each 125 x 93.75 mm from 10, 10
        func target(_ id: String, _ x: Double, _ y: Double) -> DropTarget? { year.dropTarget(for: id, x: x, y: y, on: page.id) }
        #expect(target("a", 70, 60) == .swap("d") && target("a", 200, 60) == .swap("e"))
        #expect(target("loose", 70, 60) == .replace("d") && target("from the library", 70, 60) == .replace("d"))
        #expect(target("a", 12, 60) == .add(page.id) && target("a", 70, 100) == .add(page.id), "near an edge")
        #expect(target("a", 70, 250) == .add(page.id), "free paper")
        #expect(target("e", 12, 60) == .swap("d"), "on its own page there is nothing to add")
        #expect(target("e", 200, 60) == nil && target("e", 70, 250) == nil)
        let blank = year.spreads[2].right!.id
        #expect(year.dropTarget(for: "a", x: 5, y: 5, on: blank) == .add(blank))
        #expect(year.dropTarget(for: "a", x: 5, y: 5, on: UUID()) == nil)
    }

    /// 160 pages with 1500 photos; it runs on every move of the pointer. In a debug build one takes about a millisecond.
    @Test func previewsAreFast() {
        var year = YearBook(cover: Cover(year: 2025))
        for month in 1...12 {
            var book = MonthBook(year: 2025, month: month)
            book.pages = (0..<14).map { p in Page(title: "Trip \(p)", photos: (0..<9).map { photo("\(month)-\(p)-\($0)", w: $0 % 3 == 0 ? 3000 : 4000) }) }
            year.put(book)
        }
        let target = year.month(12)!.pages[13].id
        let time = ContinuousClock().measure {
            for i in 0..<100 {
                let photo = year.months[i % 11].pages[i % 14].placed[0].photo
                #expect(year.dropTarget(for: photo.id, x: 100, y: 100, on: target) != nil)
                #expect(year.preview(dropping: photo, on: .add(target)).count == 2)
            }
        }
        print("100 previews:", time)
        #expect(time < .seconds(5))
    }
}

@Suite struct BestLayout {
    let square = Slot(x: 0, y: 0, width: 250, height: 250)

    @Test func itHidesLessThanAnyOtherLayoutAndOrder() {
        func hidden(_ photos: [Photo], _ slots: [Slot]) -> Double { zip(photos, slots).reduce(0) { $0 + abs(log($1.0.aspect / ($1.1.width / $1.1.height))) } }
        func orders(_ n: Int) -> [[Int]] { n == 0 ? [[]] : orders(n - 1).flatMap { o in (0...o.count).map { var o = o; o.insert(n - 1, at: $0); return o } } }
        for photos in [[tall("1"), photo("2"), photo("3")], [photo("1"), tall("2"), photo("3", w: 9000), photo("4"), tall("5")]] {
            let best = LayoutTemplate.best(for: photos, in: square)!
            #expect(best.order.sorted() == Array(photos.indices))
            let cost = hidden(best.order.map { photos[$0] }, best.template.slots(in: square, gap: PageSize.gap))
            for template in LayoutTemplate.plain(for: photos.count) { for order in orders(photos.count) {
                #expect(cost <= hidden(order.map { photos[$0] }, template.slots(in: square, gap: PageSize.gap)) + 0.000001)
            } }
        }
    }

    @Test func photosOfOneShapeKeepTheirOrder() {
        #expect(LayoutTemplate.best(for: (0..<7).map { photo("\($0)") }, in: square)?.order == Array(0..<7))
        let mixed = LayoutTemplate.best(for: [tall("a"), photo("b"), tall("c"), photo("d")], in: Slot(x: 0, y: 0, width: 200, height: 200))
        #expect(mixed?.order == [1, 0, 2, 3], "a wide, a tall, a tall and a wide cell: each shape in its own order")
        #expect(LayoutTemplate.best(for: [tall("a"), photo("b"), tall("c")], in: square, keepingOrder: true)?.order == [0, 1, 2])
    }

    @Test func noPhotosOrTooManyHaveNone() async throws {
        #expect(LayoutTemplate.best(for: [], in: square) == nil)
        #expect(LayoutTemplate.best(for: (0..<26).map { photo("\($0)") }, in: square) == nil)
        var year = try await sampleYear()
        let page = year.month(3)!.pages[0].id
        year.edit(monthOf: page) { $0.pages[0].placed = (0..<25).map { Placed(photo: photo("\($0)"), slot: .none) } }
        #expect(year.drop(photo("one more"), on: .add(page)) == [page], "the automatic layout has to do it")
    }

    @Test func eightPhotosTakeNoTime() {
        let photos = (0..<8).map { photo("\($0)", w: 2000 + $0 * 700) }
        let time = ContinuousClock().measure { for _ in 0..<100 { _ = LayoutTemplate.best(for: photos, in: square) } }
        print("100 best layouts:", time)
        #expect(time < .seconds(2))
    }
}

@Suite struct ZoomAndSharpness {
    let slot = Slot(x: 50, y: 50, width: 100, height: 100)

    @Test func zoomMakesThePhotoLargerAroundTheChosenPart() {
        #expect(slot.covered(byAspect: 2, focus: Focus(x: 0.5, y: 0.5, zoom: 2)) == Slot(x: -100, y: 0, width: 400, height: 200))
        #expect(slot.covered(byAspect: 2, focus: Focus(x: 0, y: 1, zoom: 2)) == Slot(x: 50, y: -50, width: 400, height: 200))
        #expect(Focus(x: 0, y: 0, zoom: 9).zoom == 4 && Focus(x: 0, y: 0, zoom: 0.2).zoom == 1)
    }

    @Test func aZoomIsSavedOnlyWhenThereIsOne() throws {
        func text(_ focus: Focus) throws -> String { String(decoding: try JSONEncoder().encode(focus), as: UTF8.self) }
        #expect(try !text(Focus(x: 0.2, y: 0.3, zoom: 1)).contains("zoom"))
        let zoomed = Focus(x: 0.2, y: 0.3, zoom: 2.5)
        #expect(try JSONDecoder().decode(Focus.self, from: Data(text(zoomed).utf8)) == zoomed)
    }

    @Test func softPhotosAreFound() {
        var placed = Placed(photo: photo("a", w: 1200, h: 1200), slot: slot, focus: nil)
        #expect(abs(placed.dpi - 304.8) < 0.001 && !placed.isSoft && !placed.isCropped)
        placed.focus = Focus(x: 0.5, y: 0.5, zoom: 2.1)
        #expect(placed.isSoft && placed.isCropped, "zooming in spreads the pixels")
        #expect(!Placed(photo: photo("a"), slot: .none, focus: nil).isSoft, "not placed yet")
    }

    @Test func thePDFZoomsLikeTheScreenAndAsksForEnoughPixels() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var page = Page(photos: [photo("a", w: 3000, h: 3000)]), asked = 0
        page.placed[0].slot = slot
        page.placed[0].focus = Focus(x: 0, y: 0.5, zoom: 3)  // only the left third
        try await writePDF([page], to: url) { _, pixels in
            asked = pixels
            let c = CGContext(data: nil, width: 300, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
            c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 100, height: 300))
            return c.makeImage()!
        }
        #expect(asked == 3544, "300 mm at 300 dpi")
        let sheet = try #require(CGPDFDocument(url as CFURL)?.page(at: 1))
        var pixels = [UInt8](repeating: 0, count: 546 * 276 * 4)
        pixels.withUnsafeMutableBytes { raw in
            let c = CGContext(data: raw.baseAddress, width: 546, height: 276, bitsPerComponent: 8, bytesPerRow: 546 * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.scaleBy(x: 546 / sheet.getBoxRect(.mediaBox).width, y: 276 / sheet.getBoxRect(.mediaBox).height)
            c.drawPDFPage(sheet)
        }
        for x in [56, 100, 148] { #expect(pixels[(103 * 546 + x) * 4] > 200 && pixels[(103 * 546 + x) * 4 + 2] < 60) }
    }
}

@Suite struct YearEditing {
    @Test func aLookForOnePageOrOneMonth() async throws {
        var year = try await sampleYear()
        let page = year.month(2)!.pages[1].id
        #expect(year.setLook(.sky, on: .page(page)).isEmpty)
        let sky = year.pages.filter { $0.look == .sky }.map(\.id)
        #expect(sky == [page])
        year.setLook(.night, on: .month(2))
        let night = year.months.map { month in month.pages.allSatisfy { $0.look == .night } }
        #expect(night == [true, false])
        #expect(year.setLook(.night, on: .month(10)).isEmpty && year.month(10) == nil)
    }

    @Test func typingInOneFieldIsOneStep() async throws {
        let start = try await sampleYear()
        var year = start, history = YearHistory()
        let page = year.month(2)!.pages[0].id
        func type(_ title: String, field: String) {
            let old = year
            year.edit(monthOf: page) { $0.setText(page, title: title) }
            history.record(old, year, typing: field)
        }
        type("S", field: "title"); type("Sn", field: "title")
        #expect(history.record(year, year).isEmpty, "nothing changed")
        type("Sno", field: "title")
        let typed = year
        history.endTyping()
        type("Snow", field: "title"); type("Snowy", field: "other")
        history.undo(&year); history.undo(&year)
        #expect(year == typed)
        #expect(history.undo(&year) == [.month(2)] && year == start)
        #expect(history.undo(&year).isEmpty)
        history.redo(&year)
        #expect(year == typed && history.canRedo)
        type("New", field: "title")
        #expect(!history.canRedo)
    }

    /// While pages are made for one month, only steps that touch it have to wait.
    @Test func theHistorySaysWhatItsNextStepsChange() async throws {
        let start = try await sampleYear()
        var year = start, history = YearHistory()
        #expect(history.undoParts.isEmpty && history.redoParts.isEmpty)
        year.drop(photo("a"), on: .loose(3)); history.record(start, year)
        let moved = year
        year.cover.title = "x"; history.record(moved, year)
        #expect(history.undoParts == [.cover])
        history.undo(&year)
        #expect(history.undoParts == [.month(2), .month(3)] && history.redoParts == [.cover])
    }

    @Test func undoLeavesOtherMonthsAlone() async throws {
        let start = try await sampleYear()
        var year = start, history = YearHistory()
        year.months[1].pages[0].border = .wide  // waits for its layout, not a step of its own
        let waiting = year, asked = year.months[1].pages[0]
        year.cover.title = "Our year"
        #expect(history.record(waiting, year) == [.cover])
        #expect(year.take(try await asked.laidOut(by: RowLayouter()), for: asked) == 3)
        #expect(history.undo(&year) == [.cover])
        #expect(!year.months[1].pages[0].needsLayout, "what was worked out meanwhile stays")
    }

    @Test func aLateAnswerNeverUndoesNewerWork() async throws {
        var year = try await sampleYear()
        let id = year.month(2)!.pages[0].id
        year.edit(monthOf: id) { $0.setLayout(id, template: nil, border: .wide) }
        let asked = year.page(id)!, answer = try await asked.laidOut(by: RowLayouter())
        var changed = year
        changed.drop(photo("a"), on: .add(year.month(3)!.pages[0].id))
        let before = changed
        #expect(changed.take(answer, for: asked) == nil && changed == before, "a photo left")
        changed = year
        changed.edit(monthOf: id) { $0.setLayout(id, template: LayoutTemplate.all(for: 3)[0].id, border: .wide) }
        #expect(changed.take(answer, for: asked) == nil, "another layout was chosen")
        year.edit(monthOf: id) { $0.setFocus("a", Focus(x: 1, y: 1)); $0.movePage(id, to: $0.pages[2].id) }
        #expect(year.take(answer, for: asked) == 2)
        #expect(year.page(id)?.needsLayout == false && year.page(id)?.placed[0].focus == Focus(x: 1, y: 1))
    }
}

@Suite struct Filling {
    let trip = Source(name: "Ski", photos: (0..<5).map { photo("s\($0)", minutes: Double($0) * 60) } + [photo("s1 again", minutes: 60.1)])

    @Test func theEventsTellWhatHappenedInOrder() throws {
        let year = YearBook(cover: Cover(year: 2025))
        let (book, events) = year.fill(month: 2, from: [trip, trip], quality: ["s1": 1]) { a, b in Set([a.id, b.id]) == ["s1", "s1 again"] ? 0 : 1 }
        let looked = [0, 1].map { photo("s\($0)", minutes: Double($0) * 60) } + [trip.photos[2]] + trip.photos[3...]
        #expect(Array(events[..<6]) == looked.map { .lookedAt($0) }, "each once, by date")
        #expect(events[6] == .leftOut(photo("s1 again", minutes: 60.1), twinOf: photo("s1", minutes: 60)))
        #expect(Array(events[7...]) == book.pages.flatMap { page in page.placed.map { .placed($0.photo, page: page.id) } })
        #expect(events.count == 12 && book.aside.map(\.id) == ["s1 again"])
        #expect(year.months.isEmpty, "nothing is in the book before `put`")
    }

    @Test func favouritesAreInTheFirstVersion() {
        let year = YearBook(cover: Cover(year: 2025)), quality = ["s1": 1, "s0": 0.9]
        let twins = { (a: Photo, b: Photo) -> Double? in Set([a.id, b.id]) == ["s1", "s1 again"] ? 0 : 1 }
        let book = year.fill(month: 2, from: [trip], quality: quality, favourites: ["s1 again", "s4"], distance: twins).book
        #expect(book.aside.map(\.id) == ["s1"], "the favourite stays, its better twin goes")
        #expect(book.pages[0].placed.map(\.id) == ["s1 again"], "and opens the month")
        #expect(Set(book.pages.flatMap(ids)) == ["s0", "s1 again", "s2", "s3", "s4"])
    }

    @Test func photosOfAnotherMonthStayThere() async throws {
        var year = try await sampleYear()
        year.drop(photo("a"), on: .loose(4))  // moved into April by hand
        year.edit(month: 4) { $0.pages = [Page()]; $0.setLook(.forest) }
        year.drop(photo("f"), on: .add(year.month(4)!.pages[0].id))  // and onto its page
        let album = Source(name: "Both", photos: [photo("b"), photo("loose"), photo("new"), photo("late")])
        let (book, events) = year.fill(month: 4, from: [album], quality: [:]) { _, _ in nil }
        #expect(Set(book.pages.flatMap(ids)) == ["new", "late"] && book.aside.isEmpty)
        #expect(!events.contains(.lookedAt(photo("b"))))
        #expect(book.pages.allSatisfy { $0.look == .forest }, "the month keeps its look")
        year.drop(photo("late"), on: .loose(3))  // while the pages were being arranged
        #expect(year.put(book) == Set(year.month(4)!.pages.filter { !$0.placed.isEmpty }.map(\.id)))
        #expect(year.months.map(\.month) == [2, 3, 4] && year.month(4)!.aside.map(\.id) == ["a", "f"], "what was moved in by hand is still there")
        #expect(everywhere(year).count == Set(everywhere(year)).count && year.month(3)!.aside.map(\.id) == ["late"])
    }

    @Test func bringingBackPagesLosesNoPhotoEither() async throws {
        var year = try await sampleYear()
        let before = year.month(3)!
        year.drop(photo("a"), on: .add(before.pages[0].id))
        let all = everywhere(year)
        year.put(before)
        #expect(everywhere(year) == all && year.month(3)?.aside.map(\.id) == ["a"] && year.month(3)?.pages.map(ids) == before.pages.map(ids))
    }

    @Test func whatWasTakenOffStaysOffWhenPagesAreMadeAgain() {
        var year = YearBook(cover: Cover(year: 2025))
        let twins = { (a: Photo, b: Photo) -> Double? in Set([a.id, b.id]) == ["s1", "s1 again"] ? 0 : 1 }
        func fill(_ favourites: Set<String> = []) { year.put(year.fill(month: 2, from: [trip], quality: ["s1": 1], favourites: favourites, distance: twins).book) }
        fill()
        #expect(year.month(2)?.aside.map(\.id) == ["s1 again"])
        year.edit(month: 2) { $0.remove("s3") }
        fill()
        #expect(Set(year.pages.flatMap(ids)) == ["s0", "s1", "s2", "s4"] && Set(year.month(2)!.aside.map(\.id)) == ["s1 again", "s3"])
        fill(["s1 again", "s3"])
        #expect(Set(year.pages.flatMap(ids)) == ["s0", "s1 again", "s2", "s4"], "the new favourite takes the place of its twin; what a hand took off stays off")
        year.edit(month: 2) { for page in $0.pages { $0.deletePage(page.id) } }
        fill()
        #expect(year.pages.flatMap(ids).count == 5, "without pages all photos are asked again")
    }

    @Test func aTitleTypedFirstDoesNotCostTheCoverItsPhoto() {
        var year = YearBook(cover: Cover(year: 2025))
        year.cover.title = "Our year"; year.cover.look = .night
        func month(_ number: Int, _ id: String) -> MonthBook { var month = MonthBook(year: 2025, month: number); month.pages = [Page(photos: [photo(id)])]; return month }
        year.put(month(7, "first"))
        #expect(year.cover.front?.photo.id == "first" && year.cover.title == "Our year" && year.cover.look == .night)
        year.cover.front = nil
        year.put(month(8, "second"))
        #expect(year.cover.front == nil, "taken off later it stays off")
    }

    /// Nobody chose the photo on the cover, and it stays all the same when a hand changes the page it came from. Only whoever asks is told.
    @Test func theCoverKeepsItsPhotoWhenThePagesAreChangedByHand() throws {
        func month(_ number: Int, _ ids: [String]) -> MonthBook { var month = MonthBook(year: 2025, month: number); month.pages = [Page(photos: ids.map { photo($0) })]; return month }
        var filled = YearBook(cover: Cover(year: 2025))
        filled.put(month(7, ["a", "b", "c"]))
        #expect(filled.cover.front?.photo.id == "a" && !filled.keepsOnCover(since: YearBook(cover: Cover(year: 2025))))
        let page = try #require(filled.pages.first).id

        var off = filled; off.drop(photo("a"), on: .loose(7))
        var replaced = filled; replaced.drop(photo("x"), on: .replace("a"))
        var without = filled; without.edit(month: 7) { $0.deletePage(page) }
        for year in [off, replaced, without] {
            #expect(year.cover == filled.cover && year.keepsOnCover(since: filled) && !year.keepsOnCover(since: year))
            #expect(!filled.keepsOnCover(since: year), "undone")
        }
        var other = filled; other.drop(photo("b"), on: .loose(7))
        #expect(!other.keepsOnCover(since: filled), "another photo is nobody's business")
        off.put(month(1, ["january"]))
        #expect(off.cover.front?.photo.id == "a", "nor does it change much later, with the pages of another month")
    }

    @Test func newPagesLookLikeTheBook() async throws {
        var year = try await sampleYear()
        year.setLook(.night, on: .month(2)); year.setLook(.sky, on: .month(3))
        year.edit(month: 2) { book in for i in book.pages.indices { book.pages[i].border = i == 0 ? .none : .wide } }
        func filled(_ number: Int) -> [Page] { year.fill(month: number, from: [Source(name: "Trip", photos: (0..<9).map { photo("n\($0)") })], quality: [:]) { _, _ in nil }.book.pages }
        #expect(filled(1).allSatisfy { $0.look == .night && $0.border == .wide }, "the nearest month, and what most of its pages have")
        #expect(filled(2).allSatisfy { $0.look == .night && $0.border == .wide }, "its own")
        #expect(filled(12).allSatisfy { $0.look == .sky && $0.border == .thin })
    }

    @Test func photosThatComeLaterGetPagesOfTheirOwn() {
        var year = YearBook(cover: Cover(year: 2025))
        year.put(year.fill(month: 2, from: [trip], quality: [:]) { _, _ in nil }.book)
        year.edit(month: 2) { $0.setText($0.pages[0].id, title: "Mine"); $0.setLook(.night) }
        let before = year, late = (0..<7).map { photo("late\($0)", minutes: 1440 * 4 + Double($0)) } + [photo("s2 by Ann", minutes: 120.5)]
        let all = Source(name: "Ski", photos: trip.photos + late), distance = { (a: Photo, b: Photo) -> Double? in Set([a.id, b.id]) == ["s2", "s2 by Ann"] ? 0 : 1 }
        let more = year.fillMore(month: 2, Set(late.map(\.id)), from: [all], quality: ["s2 by Ann": 5], distance: distance)
        #expect(more.aside.map(\.id) == ["s2 by Ann"], "what is on a page stays there")
        #expect(year.countLate(late, in: 2) == late.count && year.countLate(late, in: 3) == 0 && year.countLate(year.month(2)!.aside, in: 2) == 0)
        #expect(more.pages.first?.title == "Ski · 5 July" && more.pages.allSatisfy { $0.look == .night && $0.style == .normal })
        year.drop(late[0], on: .loose(3))  // while the pages were being arranged
        let old = year
        year.add(more)
        #expect(year.changes(since: old) == [.month(2)])
        #expect(Array(year.month(2)!.pages.prefix(before.month(2)!.pages.count)) == before.month(2)!.pages && everywhere(year).count == Set(everywhere(year)).count)
        #expect(Set(year.month(2)!.pages.dropFirst(before.month(2)!.pages.count).flatMap(ids)) == Set(late[1..<7].map(\.id)) && year.month(3)?.aside.map(\.id) == ["late0"])
    }

    @Test func aChosenCoverStays() async throws {
        var year = try await sampleYear()
        year.cover.title = "Our year"
        var january = MonthBook(year: 2025, month: 1)
        january.pages = [Page(photos: [photo("first")])]
        year.put(january)
        #expect(year.cover.front?.photo.id == "a")
    }
}
