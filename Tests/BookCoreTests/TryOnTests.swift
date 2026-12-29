import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import BookCore

/// What the tools on the page show before the automatic layout is worked out, and where the letters of a text stand.
@Suite struct TryingOn {
    func page(_ count: Int) async throws -> Page { try await Page(photos: (0..<count).map { photo("p\($0)") }).laidOut(by: RowLayouter()) }
    func fits(_ page: Page) -> Bool {
        let a = page.photoArea
        return page.placed.allSatisfy { $0.slot.width > 1 && $0.slot.x > a.x - 0.01 && $0.slot.y > a.y - 0.01 && $0.slot.x + $0.slot.width < a.x + a.width + 0.01 && $0.slot.y + $0.slot.height < a.y + a.height + 0.01 }
    }

    @Test func aLayoutForAnotherNumberOfPhotosChangesNothing() {
        let page = Page(photos: [photo("a"), photo("b")])
        for count in [1, 3, 12] { for layout in LayoutTemplate.all(for: count) { #expect(page.arranged(layout) == page) } }
    }

    @Test func aTemplateTriedOnIsCompleteAndKeepsEveryPhoto() async throws {
        let page = try await page(4)
        for template in LayoutTemplate.all(for: 4) {
            let tried = page.arranged(template)
            #expect(tried.template == template.id && !tried.needsLayout && (template.isFull || fits(tried)))
            #expect(Set(tried.placed.map(\.id)) == Set(page.placed.map(\.id)))
        }
        #expect(page.arranged(LayoutTemplate.all(for: 4)[0]).arranged(nil).needsLayout, "Automatic has to be worked out")
    }

    @Test func automaticBringsTheSamePageBackAfterAnyLayout() async throws {
        // Of so different shapes that the ready-made layouts put them in another order.
        let shapes = [(4000, 3000), (4000, 1600), (3000, 4000), (4000, 2250), (3000, 3000), (2000, 3000)]
        let photos = shapes.enumerated().map { i, s in Photo(id: "p\(i)", width: s.0, height: s.1, date: Date(timeIntervalSince1970: 1_750_000_000 + Double(i) * 3600)) }
        let before = try await Page(photos: photos).laidOut(by: TreeLayouter())
        var isReordered = false
        for template in LayoutTemplate.all(for: 6) {
            let tried = before.arranged(template), back = try await tried.arranged(nil).laidOut(by: TreeLayouter())
            isReordered = isReordered || tried.placed.map(\.id) != before.placed.map(\.id)
            #expect(back == before, "\(template.id)")
        }
        #expect(isReordered)
    }

    @Test func roomForATextIsMadeAtOnceAndPhotosStayWhole() async throws {
        var page = try await page(3)
        let before = page.placed.map(\.slot)
        page.title = "New"; page.text = "Line\nLine\nLine"
        page.fitAtOnce()
        #expect(page.needsLayout && fits(page))
        for (placed, old) in zip(page.placed, before) {
            #expect(abs(placed.slot.width / placed.slot.height - placed.photo.aspect) < 0.01)
            #expect(placed.slot.width <= old.width + 0.01)
        }
    }

    @Test func fittingTwiceChangesNothing() async throws {
        var page = try await page(5)
        page.text = "One"
        page.fitAtOnce()
        let once = page
        page.fitAtOnce()
        for (a, b) in zip(once.placed, page.placed) { #expect(abs(a.slot.x - b.slot.x) < 0.001 && abs(a.slot.width - b.slot.width) < 0.001) }
    }

    @Test func aPageIsPutBackInItsPlace() async throws {
        var year = YearBook(cover: Cover(year: 2025, months: [])), book = MonthBook(year: 2025, month: 7)
        book.pages = [try await page(1), Page(photos: [photo("x")])]
        year.put(book)
        var changed = year.month(7)!.pages[0]
        changed.title = "Lake"
        year.put(changed)
        #expect(year.month(7)!.pages.map(\.title) == ["Lake", ""])
        year.put(Page(photos: [photo("stranger")]))
        #expect(year.month(7)!.pages.count == 2)
    }
}

@Suite struct LettersOnThePage {
    let font = Lettering(Look.white.titleFont), slot = Slot(x: 20, y: 30, width: 60, height: 80)

    @Test func theCursorMovesAlongTheLineAndToTheNext() {
        let text = "One two three four five six seven eight nine ten eleven twelve"
        let flow = TextFlow(text, font: font, size: 14, in: slot)
        let marks = flow.marks(0..<(text as NSString).length)
        #expect(marks.count > 1, "the text is longer than one line")
        #expect(flow.caret(at: 0).x == 20 && abs(flow.caret(at: 0).y - 30) < 2)
        #expect(flow.caret(at: 3).x > flow.caret(at: 0).x)
        #expect(flow.caret(at: 62).y > flow.caret(at: 0).y)
        #expect(marks.allSatisfy { $0.x >= 20 - 0.01 && $0.x + $0.width <= 80 + 5 })
    }

    @Test func aClickFindsTheLetterItsCursorStandsAt() {
        let text = "Über den Pass\nund hinab", flow = TextFlow(text, font: font, size: 17, in: slot)
        for i in 0..<(text as NSString).length where i != 13 {
            let caret = flow.caret(at: i)
            #expect(flow.index(x: caret.x + 0.05, y: caret.y + caret.height / 2) == i)
        }
        #expect(flow.index(x: 500, y: 31) == 13, "behind the first line")
        #expect(flow.index(x: 500, y: 500) == 23, "behind the last")
    }

    @Test func anEmptyTextAndAnEmptyLastLineHaveACursor() {
        let empty = TextFlow("", font: font, size: 17, in: slot).caret(at: 0)
        #expect(empty.x == 20 && abs(empty.y - 30) < 2 && empty.height > 4)
        let flow = TextFlow("One\n", font: font, size: 17, in: slot)
        #expect(flow.caret(at: 4).y > flow.caret(at: 0).y && flow.caret(at: 4).x == 20)
        #expect(flow.index(x: 25, y: flow.caret(at: 4).y + 1) == 4)
    }

    @Test func onTheSpineTheLineRunsDown() {
        let spine = Slot(x: 2, y: 20, width: 8, height: 200), flow = TextFlow("Our year", font: font, size: 12, in: spine, turned: true)
        #expect(flow.caret(at: 5).y > flow.caret(at: 0).y && flow.caret(at: 0).height == 0)
        #expect(flow.index(x: 6, y: flow.caret(at: 5).y + 0.05) == 5)
    }

    /// The boxes around the letters are where `PageText.draw` puts ink.
    @Test(arguments: [false, true]) func theBoxesLieWhereTheTextIsDrawn(turned: Bool) {
        let slot = turned ? Slot(x: 10, y: 20, width: 12, height: 100) : slot, k = 4.0, side = 480, mm = PageText.mmPerPoint
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
        context.setFillColor(gray: 1, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.scaleBy(x: k * mm, y: k * mm)
        PageText.draw("HAH", font: font, size: 24, ink: Look.white.ink, in: CGRect(x: slot.x / mm, y: (120 - slot.y - slot.height) / mm, width: slot.width / mm, height: slot.height / mm), turned: turned, context)
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        var ink: [(Double, Double)] = []
        for y in 0..<side { for x in 0..<side where pixels[y * side + x] < 128 { ink.append((Double(x) / k, Double(y) / k)) } }
        let box = TextFlow("HAH", font: font, size: 24, in: slot, turned: turned).marks(0..<3)[0]
        #expect(ink.count > 100)
        #expect(ink.allSatisfy { $0.0 > box.x - 0.5 && $0.0 < box.x + box.width + 0.5 && $0.1 > box.y - 0.5 && $0.1 < box.y + box.height + 0.5 })
        let long = turned ? ink.map(\.1).max()! - ink.map(\.1).min()! : ink.map(\.0).max()! - ink.map(\.0).min()!
        #expect(long > (turned ? box.height : box.width) * 0.8)
    }
}

@Suite struct HowManyPhotos {
    /// Six photos on a page, ten minutes apart, and a tray.
    func july(tray: [Photo]) -> (year: YearBook, page: UUID) {
        var year = YearBook(cover: Cover(year: 2025, months: [])), book = MonthBook(year: 2025, month: 7)
        var page = Page(photos: (0..<6).map { photo("p\($0)", minute: $0 * 10) })
        page.template = LayoutTemplate.all(for: 6)[0].id; page.fitAtOnce()
        book.pages = [page]; book.aside = tray
        _ = year.put(book)
        return (year, page.id)
    }
    func photo(_ id: String, minute: Double) -> Photo { Photo(id: id, width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_750_000_000 + minute * 60)) }
    func photo(_ id: String, minute: Int) -> Photo { photo(id, minute: Double(minute)) }

    @Test func theSmallestGoToTheTray() {
        var (year, id) = july(tray: [])
        let page = year.page(id)!, sizes = page.placed.sorted { $0.slot.width * $0.slot.height > $1.slot.width * $1.slot.height }
        year.setCount(4, on: id, from: [])
        let least = sizes[3].slot.width * sizes[3].slot.height
        #expect(year.page(id)!.placed.count == 4 && year.month(7)!.aside.count == 2)
        #expect(year.month(7)!.aside.allSatisfy { gone in let slot = page.placed.first { $0.id == gone.id }!.slot; return slot.width * slot.height <= least + 0.01 })
        #expect(year.page(id)!.template == nil, "it is arranged anew by itself")
    }

    @Test func favouritesGoLast() {
        let (year, id) = july(tray: []), sizes = year.page(id)!.placed.sorted { $0.slot.width * $0.slot.height < $1.slot.width * $1.slot.height }.map(\.id)
        var one = year, all = year
        one.setCount(1, on: id, from: [], favourites: [sizes[0]])
        #expect(one.page(id)!.placed.map(\.id) == [sizes[0]], "it stays although it was the smallest")
        #expect(Set(one.month(7)!.aside.map(\.id)) == Set(sizes[1...]))
        all.setCount(4, on: id, from: [], favourites: Set(sizes))
        #expect(all.page(id)!.placed.count == 4 && all.month(7)!.aside.count == 2, "among favourites only, the number still counts")
    }

    @Test func theNearestJoinButNotTheTwins() {
        let twin = photo("twin", minute: 0.1), near = photo("near", minute: 55), far = photo("far", minute: 9000)
        var (year, id) = july(tray: [twin, far, near]), all = year
        year.setCount(7, on: id, from: [twin, far, near])
        #expect(year.page(id)!.placed.map(\.id).contains("near") && Set(year.month(7)!.aside.map(\.id)) == ["twin", "far"])
        all.setCount(12, on: id, from: [twin, far, near])
        #expect(all.page(id)!.placed.count == 9 && all.month(7)?.aside.isEmpty == true, "as many as there are")
    }

    @Test func nothingHappensForTheSameNumber() {
        var (year, id) = july(tray: [photo("x", minute: 5)]); let before = year
        year.setCount(6, on: id, from: [photo("x", minute: 5)])
        #expect(year == before)
    }
}
