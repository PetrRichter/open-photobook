import CoreText
import Foundation
import PDFKit
import Testing
@testable import BookCore

@Suite struct PageNumbersInPrint {
    private func page(_ border: Page.Border = .thin, look: Look = .white, _ format: PrintFormat = PrintFormat(.saal28)) -> Page {
        var page = Page(photos: [photo("a"), photo("b"), photo("c")])
        page.height = format.pageHeight; page.border = border; page.look = look
        page.template = LayoutTemplate.plain(for: 3)[0].id
        page.fitAtOnce()
        return page
    }
    /// The words that are only there with a number.
    private func printed(_ page: Page, _ number: PageNumber) -> (string: String, font: Lettering, size: Double, slot: Slot)? {
        let plain = page.words, new = page.words(with: number).filter { !plain.contains($0) }
        #expect(new.count == page.words(with: number).count - plain.count && new.count <= 1)
        guard case .text(let string, let font, let size, let slot, false)? = new.first else { return nil }
        return (string, font, size, slot)
    }
    private func book(_ product: PrintProduct = .saal28, _ pages: [Page]) -> YearBook {
        var month = MonthBook(year: 2025, month: 7)
        month.pages = pages
        var year = YearBook(cover: Cover(year: 2025), months: [month])
        year.choose(product)  // the pages get its height
        return year
    }

    // MARK: Where, and how large

    @Test(arguments: PrintProduct.all, [Look.white, .warm]) func itStandsAtTheFootOnTheOuterSide(product: PrintProduct, look: Look) throws {
        let format = PrintFormat(product), numbers = PageNumbers(format), page = page(look: look, format), mm = PageText.mmPerPoint
        for place in [0, 1, 140, 141] {
            let number = try #require(printed(page, numbers[place]), "photos with a border leave the foot free"), isLeft = place % 2 == 0
            #expect(number.string == String(numbers[place].number) && number.font.font == look.textFont && number.font.ink == nil)
            #expect(number.size * format.scale >= ((look.hasSerifs ? product.smallestSerif : product.smallestSans) ?? 0) - 1e-9 && number.size < 15)
            // Where the digits really stand.
            let marks = TextFlow(number.string, font: number.font, size: number.size, in: number.slot).marks(0..<number.string.count)
            #expect(marks.count == 1)
            let box = try #require(marks.first), font = Fonts.named(number.font.font, number.size)
            #expect(isLeft ? abs(box.x - PageSize.margin) < 0.1 : abs(box.x + box.width - PageSize.trim + PageSize.margin) < 0.1)
            let foot = box.y + Double(CTFontGetAscent(font)) * mm, top = foot - Double(CTFontGetCapHeight(font)) * mm
            #expect(abs(foot - (page.tall - 5)) < 0.5, "as far from the cut as notes")
            #expect(page.placed.allSatisfy { $0.slot.y + $0.slot.height < top }, "under the photos")
        }
    }

    @Test func itIsNotOnAnEmptyPageAndNotOnPhotosAndNotes() {
        let numbers = PageNumbers(PrintFormat(.saal28))
        #expect(printed(Page(), numbers[0]) == nil)
        #expect(printed(Page(title: "Only words"), numbers[0]) != nil)
        #expect(printed(page(.wide), numbers[0]) != nil)
        #expect(printed(page(.none), numbers[0]) == nil && printed(page(.none), numbers[1]) == nil)
        var full = page()
        full.template = LayoutTemplate.all(for: 3).first { $0.isFull }!.id; full.fitAtOnce()
        #expect(printed(full, numbers[0]) == nil, "a layout to the edges, whatever the border is")
        var half = page()
        half.placed[0].slot = Slot(x: -3, y: -3, width: 138, height: 276)
        #expect(printed(half, numbers[0]) == nil && printed(half, numbers[1]) != nil, "only the photo's side is taken")
        var noted = page()
        noted.put(Note(.plain, "Hello", x: 0, y: 300))
        #expect(printed(noted, numbers[0]) == nil && printed(noted, numbers[1]) != nil)
        noted = page()
        noted.put(Note(.bubble, "Hello", x: 30, y: 200, tip: Note.Point(x: 12, y: 264)))
        #expect(printed(noted, numbers[0]) == nil && printed(noted, numbers[1]) != nil, "the tail of a bubble")
    }

    @Test func noPhotoMovesForIt() async throws {
        let automatic = try await Page(title: "Lake", text: "A long day.", photos: [photo("x"), photo("y")]).laidOut(by: TreeLayouter())
        var year = book(.saal28, [page(), automatic])
        let before = year.months
        year.setPageNumbers(true)
        #expect(year.months == before && !year.pages.contains(where: \.needsLayout))
        #expect(printed(automatic, year.pageNumbers![1]) != nil)
    }

    // MARK: Which number

    /// The number on a sheet is the page somebody holds: at Saal the first is the inside of the front cover, elsewhere the empty right page is page 1.
    @Test(arguments: PrintProduct.all) func theFileHasTheNumbersOfThePrintedBook(product: PrintProduct) async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let titles = ["Lake", "Snow", "Rain"]
        var year = book(product, titles.map { Page(title: $0) })  // the fourth page fills up the month
        let format = Preflight.format(product, pages: 4)
        func digits() async throws -> [String] {
            try await writePDF(year.pages, to: url, format: format, numbers: year.pageNumbers) { _, _ in solid(4, 3, red: 1) }
            let pdf = try #require(PDFDocument(url: url))
            return (0..<pdf.pageCount).map { String((pdf.page(at: $0)?.string ?? "").filter(\.isNumber).sorted()) }
        }
        #expect(try await digits().allSatisfy(\.isEmpty), "off until someone wants them")
        year.setPageNumbers(true)
        #expect(try await digits() == (product.hasSpreads ? ["12", "3"] : ["", "2", "3", "4", "", ""]))
        // What the app calls them.
        #expect(year.firstNumber == (product.hasSpreads ? 1 : 2) && year.spreads.dropFirst().map(\.leftNumber) == (product.hasSpreads ? [1, 3] : [2, 4]))
        let empty = PrintCheck.problems(in: book(product, [Page(), Page(title: "Lake"), Page(title: "Snow"), Page()])).first { if case .emptyPage = $0.kind { true } else { false } }
        #expect(empty?.page == 1, "without numbers the app counts its own pages")
    }

    // MARK: In the book

    @Test func oldFilesStayAsTheyAre() throws {
        let old = #"{"design":"framed","look":"night","spine":"2025","subtitle":"","text":"Thanks","title":"Our Year","year":2025}"#
        let coder = JSONEncoder(); coder.outputFormatting = .sortedKeys
        var year = YearBook(cover: try JSONDecoder().decode(Cover.self, from: Data(old.utf8)))
        func file() throws -> String { String(decoding: try coder.encode(year.cover), as: UTF8.self) }
        #expect(year.pageNumbers == nil && year.firstNumber == 1)
        #expect(try file() == old)
        year.setPageNumbers(true)
        #expect(try file().contains(#""pageNumbers":true"#) && JSONDecoder().decode(Cover.self, from: Data(file().utf8)) == year.cover)
        year.setPageNumbers(false)
        #expect(try file() == old, "off again it is the same file")
    }

    @Test func aYearAndABookOfItsOwnKeepThem() throws {
        let store = BookStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.folder) }
        for own in [nil, OwnBook(number: 12_345, name: "Alps", chapters: [.init(name: "Days", album: nil)])] {
            var month = MonthBook(year: own?.number ?? 2025, month: 1)
            month.pages = [page()]
            let old = YearBook(cover: Cover(year: month.year, name: own?.name, months: [month]), months: [month], own: own)
            var new = old, history = YearHistory()
            new.setPageNumbers(true)
            var parts = history.record(old, new)
            #expect(parts == [.cover])
            try store.save(new, &parts)
            #expect(store.load(year: month.year, own: own).pageNumbers == new.pageNumbers && new.pageNumbers != nil)
            history.undo(&new)
            #expect(new == old)
        }
    }

    @Test func theSwitchIsNoChangeToTheCover() {
        var year = YearBook(cover: Cover(year: 2025)), month = MonthBook(year: 2025, month: 7)
        year.setPageNumbers(true)
        month.pages = [page()]
        year.put(month)
        #expect(year.cover.front?.photo.id == "a" && year.pageNumbers != nil, "the cover still gets the first photo by itself")
        var broken = YearBook(cover: Cover(year: 2025), unreadable: [.cover])
        broken.setPageNumbers(true)
        #expect(broken.pageNumbers == nil)
    }
}
