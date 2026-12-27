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

    @Test func aTemplateTriedOnIsCompleteAndKeepsEveryPhoto() async throws {
        let page = try await page(4)
        for template in LayoutTemplate.all(for: 4) {
            let tried = page.arranged(template)
            #expect(tried.template == template.id && !tried.needsLayout && fits(tried))
            #expect(Set(tried.placed.map(\.id)) == Set(page.placed.map(\.id)))
        }
        #expect(page.arranged(LayoutTemplate.all(for: 4)[0]).arranged(nil).needsLayout, "Automatic has to be worked out")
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
    let font = Look.white.titleFont, slot = Slot(x: 20, y: 30, width: 60, height: 80)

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
