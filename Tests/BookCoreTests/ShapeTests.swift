import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import BookCore

/// Saved by the app before there were landscape and portrait books: a page with a ready-made layout, one with a caption, an empty one, a cover for CEWE.
private let squareMonth = """
{"aside":[],"month":7,"pages":[{"border":"thin","id":"CE9E8D4E-782A-45B5-8F74-5B711C3959A9","placed":[{"focus":{"x":0.5,"y":0.5},"photo":{"date":773053740,"height":3000,"id":"a","width":4000},"slot":{"height":187.5,"width":250,"x":10,"y":41.25}}],"style":"normal","text":"","title":""},{"border":"thin","id":"0B0B2C3E-66C0-4C62-9B0E-0B7D7C0A3A11","placed":[],"style":"normal","text":"","title":""}],"year":2025}
"""
private let squareCover = """
{"design":"framed","look":"white","product":"cewe-xl","spine":"2025","subtitle":"","template":{"coverBleed":12,"coverHeight":298,"coverWidth":604,"pages":24,"side":292,"spine":14},"text":"","title":"2025","year":2025}
"""

/// Saved while the app knew CEWE's Large Portrait only by its name, 21 x 28: pages as high as that, laid out, and no numbers typed in.
private let oldMonth = """
{"aside":[],"month":7,"pages":[{"arrangement":{"area":{"height":340,"width":250,"x":10,"y":10},"count":1},"border":"thin","height":360,"id":"CE9E8D4E-782A-45B5-8F74-5B711C3959A9","placed":[{"photo":{"date":773053740,"height":3000,"id":"a","width":4000},"slot":{"height":187.5,"width":250,"x":10,"y":86.25}}],"style":"normal","text":"","title":""}],"year":2025}
"""
private let oldCover = """
{"design":"framed","look":"white","product":"cewe-portrait","spine":"2025","subtitle":"","text":"","title":"2025","year":2025}
"""
private let typedCover = """
{"design":"framed","look":"white","product":"cewe-portrait","spine":"2025","subtitle":"","template":{"coverBleed":12,"coverHeight":292,"coverWidth":430,"height":284,"pages":32,"side":206,"spine":14},"text":"","title":"2025","year":2025}
"""

@Suite struct Shapes {
    static let others: [PrintProduct] = [.saal28x19, .saal21x28, .ceweLandscape, .cewePortrait, .bookfactoryJumbo, .bookfactoryA5Hoch, .luluLandscape]
    let mm = 25.4 / 72

    /// Made up, as somebody may have typed it in before the app knew CEWE's sizes.
    static let landscape = TemplateSizes(pages: 26, side: 282, height: 206, coverWidth: 590, coverHeight: 212, spine: 14, coverBleed: 12)

    /// A plain page, one with a title and a text, one with a ready-made layout, borderless ones, an empty one, and a loose photo.
    func book(_ product: PrintProduct = .saal28) async throws -> YearBook {
        var month = MonthBook(year: 2025, month: 7)
        var made = Page(photos: [photo("c"), photo("d"), photo("e", w: 3000, h: 4000)]), wide = Page(photos: [photo("f")])
        made = made.arranged(try #require(LayoutTemplate.all(for: 3).last)); wide.border = .none; wide.look = .night
        month.pages = [Page(title: "By the lake", text: "A long day.", photos: [photo("a"), photo("b", w: 3000, h: 4000)]), made, wide, Page()]
        for i in month.pages.indices where month.pages[i].needsLayout { month.pages[i] = try await month.pages[i].laidOut(by: TreeLayouter()) }
        month.aside = [photo("loose")]
        var year = YearBook(cover: Cover(year: 2025, months: [month]), months: [month])
        try await laidOut(&year, year.choose(product))
        return year
    }
    /// The same as it was chosen before the app knew CEWE's sizes.
    func oldBook(_ product: PrintProduct) async throws -> YearBook {
        var year = try await book()
        year.cover.product = product.id
        try await laidOut(&year, year.fit())
        return year
    }
    func laidOut(_ year: inout YearBook, _ waiting: Set<UUID>) async throws {
        for id in waiting { let page = try #require(year.page(id)); _ = year.take(try await page.laidOut(by: TreeLayouter()), for: page) }
    }

    @Test(arguments: others) func aNoteStaysOnThePageInEveryShape(_ product: PrintProduct) async throws {
        var year = try await book(), page = year.months[0].pages[0]
        page.put(Note(.paper, "Lunch with a view", x: 200, y: 250, turn: 0.2))
        year.put(page)
        try await laidOut(&year, year.choose(product))
        page = try #require(year.page(page.id))
        let note = page.drawn(try #require(page.notes?.first)), around = note.around
        #expect(page.noteArea.height == page.tall - 10 && !note.isCut)
        #expect(around.y > 4.9 && around.y + around.height < page.tall - 4.9 && around.x + around.width < 265.1)
    }

    // MARK: Square books

    @Test func aSquareBookOpensAndIsSavedBackUnchanged() throws {
        let store = BookStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.folder) }
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let files = ["2025-07.json": squareMonth, "2025 cover.json": squareCover]
        for (name, text) in files { try Data(text.utf8).write(to: store.folder.appending(path: name)) }
        let year = store.load(year: 2025)
        #expect(year.pageHeight == nil && year.tall == 1 && year.cover.format.sizes?.height == nil && year.months[0].pages.allSatisfy { $0.tall == 270 })
        var parts: Set<YearPart> = [.cover, .month(7)]
        try store.save(year, &parts)
        for (name, text) in files {
            let old = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary, new = try JSONSerialization.jsonObject(with: Data(contentsOf: store.folder.appending(path: name))) as? NSDictionary
            #expect(old == new, "\(name)")
        }
    }

    // MARK: Books for CEWE from before the app knew its sizes

    func sameJSON(_ a: Data, _ b: Data) throws -> Bool { try JSONSerialization.jsonObject(with: a) as? NSDictionary == JSONSerialization.jsonObject(with: b) as? NSDictionary }

    @Test func anOldLargeBookKeepsItsPagesUntilASizeIsChosenAgain() throws {
        let store = BookStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.folder) }
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let files = ["2025-07.json": oldMonth, "2025 cover.json": oldCover]
        for (name, text) in files { try Data(text.utf8).write(to: store.folder.appending(path: name)) }
        var year = store.load(year: 2025)
        #expect(year.pageHeight == 360 && year.pages.allSatisfy { $0.height == 360 && !$0.needsLayout })
        #expect(year.cover.format.lacksSizes(pages: 24) && !year.cover.format.knowsPage, "its sizes are still asked for")
        var parts: Set<YearPart> = [.cover, .month(7)]
        try store.save(year, &parts)
        for (name, text) in files { #expect(try sameJSON(Data(text.utf8), Data(contentsOf: store.folder.appending(path: name))), "\(name)") }
        // An edit does not change the shape either.
        year.edit(month: 9) { _ = $0.addPage(after: nil) }
        year.edit(month: 7) { _ = $0.addPage(after: nil) }
        #expect(year.pages.allSatisfy { $0.height == 360 && !$0.needsLayout })

        #expect(year.choose(.cewePortrait) == [year.months[0].pages[0].id])
        #expect(abs(year.pageHeight! - 270.0 / 205 * 270) < 1e-9 && year.pages.allSatisfy { $0.height == year.pageHeight } && !year.cover.format.isTyped)
        parts = [.cover, .month(7), .month(9)]
        try store.save(year, &parts)
        #expect(store.load(year: 2025) == year, "and so it opens again")
    }

    @Test func aBookWithTypedSizesKeepsThem() throws {
        let cover = try JSONDecoder().decode(Cover.self, from: Data(typedCover.utf8))
        #expect(try sameJSON(Data(typedCover.utf8), JSONEncoder().encode(cover)))
        #expect(cover.format.sizes?.height == 284 && !cover.format.lacksSizes(pages: 32) && cover.format.lacksSizes(pages: 40))
        #expect(abs(cover.format.pageHeight! - 284.0 / 206 * 270) < 1e-9 && abs(cover.format.scale - 206.0 / 270) < 1e-9)
        // What cannot be right any more keeps the shape, but prints nothing.
        var wrong = cover; wrong.template?.pages = 0
        #expect(wrong.format.pageHeight == cover.format.pageHeight && wrong.format.lacksSizes(pages: 32))
    }

    @Test func anotherSquareProductChangesNoPage() async throws {
        let year = try await book()
        for product in [PrintProduct.saal19, .ceweXL, .ceweSquare] {
            var other = year
            #expect(other.choose(product).isEmpty && other.months == year.months && other.cover.product == product.id)
            other.choose(.saal28)
            #expect(other == year)
        }
    }

    // MARK: The shape

    @Test func thePagesAreAsHighAsThePrinters() {
        let heights = [PrintProduct.saal28x19: 188.0 / 280 * 270, .saal21x28: 270.0 / 210 * 270, .ceweLandscape: 205, .cewePortrait: 270.0 / 205 * 270,
                       .ceweCompact: 148.0 / 190 * 270, .ceweXXLLandscape: 290.0 / 382 * 270, .ceweXXLPortrait: 356,
                       .bookfactoryMaxi: 264.6, .bookfactoryWide: 205, .bookfactoryA4Quer: 210.0 / 297 * 270, .bookfactoryPanorama: 150.0 / 205 * 270, .bookfactoryJumbo: 294.0 / 400 * 270,
                       .bookfactoryStandard: 270.0 / 205 * 270, .bookfactoryA4Hoch: 297.0 / 210 * 270, .bookfactoryA5Hoch: 210.0 / 148 * 270,
                       .whiteWallExhibitionLandscape: 205, .whiteWallPortfolioLandscape: 290.0 / 382 * 270, .whiteWallExhibitionPortrait: 270.0 / 205 * 270, .whiteWallPortfolioPortrait: 356,
                       .luluLandscape: 8.5 / 11 * 270, .luluPortrait: 11 / 8.5 * 270]
        for product in PrintProduct.all {
            #expect(abs((PrintFormat(product).pageHeight ?? 270) - (heights[product] ?? 270)) < 1e-9 && (product.shape == .square) == (heights[product] == nil || product == .bookfactoryMaxi), "\(product.id)")
        }
        #expect(PrintProduct.saal19.other(.square) == .saal19 && PrintProduct.saal19.other(.portrait) == .saal21x28 && PrintProduct.ceweSquare.other(.landscape) == .ceweLandscape)
        #expect(PrintProduct.saal28x19.other(.square) == .saal28)
    }

    @Test(arguments: others) func anotherShapeKeepsPhotosOrderTextsLooksAndLayouts(product: PrintProduct) async throws {
        let square = try await book()
        var year = square
        let waiting = year.choose(product), first = year.months[0].pages
        #expect(waiting == [first[0].id, first[2].id], "ready-made layouts are exact at once")
        #expect(first[0].placed.allSatisfy { $0.slot.y + $0.slot.height <= first[0].tall }, "until it is worked out the page is not cut")
        try await laidOut(&year, waiting)
        let pages = year.months[0].pages
        #expect(year.months[0].aside == square.months[0].aside)
        for (new, old) in zip(pages, square.months[0].pages) {
            #expect(new.id == old.id && new.placed.map(\.photo) == old.placed.map(\.photo) && new.title == old.title && new.text == old.text)
            #expect(new.look == old.look && new.border == old.border && new.template == old.template && new.height == year.pageHeight && !new.needsLayout)
            let over = new.border == .none ? PageSize.bleed : 0
            for slot in new.placed.map(\.slot) { #expect(slot.x >= -over - 1e-9 && slot.y >= -over - 1e-9 && slot.x + slot.width <= 270 + over + 1e-9 && slot.y + slot.height <= new.tall + over + 1e-9) }
        }
        #expect(pages[0].textArea.y + pages[0].textArea.height <= pages[0].tall - PageSize.margin + 1e-9)
        // And back again.
        try await laidOut(&year, year.choose(.saal28))
        #expect(year == square)
    }

    @Test func aNewShapeIsOneUndoStep() async throws {
        let square = try await book()
        var year = square, history = YearHistory()
        let waiting = year.choose(.saal21x28)
        #expect(history.record(square, year) == [.cover, .month(7)])
        try await laidOut(&year, waiting)
        #expect(history.undo(&year) == [.cover, .month(7)])
        #expect(year == square)
        _ = history.redo(&year)
        #expect(year.pageHeight == PrintFormat(.saal21x28).pageHeight && year.months[0].pages.allSatisfy { $0.height == year.pageHeight })
    }

    @Test func pagesThatComeLaterHaveTheShapeToo() async throws {
        var year = try await book(.saal28x19)
        let height = year.pageHeight
        year.edit(month: 9) { _ = $0.addPage(after: nil) }
        year.edit(monthOf: year.months[0].pages[0].id) { _ = $0.addPage(after: $0.pages[0].id) }
        year.drop(photo("new"), on: .loose(3))
        var before = MonthBook(year: 2025, month: 4)
        before.pages = [Page(title: "Snow", photos: [photo("x"), photo("y")])]
        #expect(year.put(before) == [before.pages[0].id])
        let filled = year.fill(month: 5, from: [Source(name: "Trip", photos: (0..<9).map { photo("t\($0)", minutes: Double($0)) })], quality: [:], distance: { _, _ in nil }).book
        #expect(filled.pages.count > 0)
        #expect((year.months.flatMap(\.pages) + filled.pages).allSatisfy { $0.height == height })
    }

    @Test func aCoverThatCannotBeReadLeavesTheShapeToThePages() async throws {
        let year = try await book(.saal28x19)
        var newer = year; newer.cover.product = "a product of a later version"
        #expect(newer.pageHeight == year.pageHeight)
        newer.edit(month: 9) { _ = $0.addPage(after: nil) }
        #expect(newer.month(9)?.pages.first?.height == year.pageHeight)
        let damaged = YearBook(cover: Cover(year: 2025), months: year.months, unreadable: [.cover])
        #expect(damaged.pageHeight == year.pageHeight)
    }

    @Test func filesSavedHalfwayOpenInTheShapeOfTheCover() async throws {
        let store = BookStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.folder) }
        var year = try await book(), parts: Set<YearPart> = [.month(7)]
        try store.save(year, &parts)
        year.choose(.saal28x19); parts = [.cover]
        try store.save(year, &parts)
        let again = store.load(year: 2025)
        #expect(again == year && again.months[0].pages[0].needsLayout)
        parts = [.month(7)]; try store.save(year, &parts)
        #expect(store.load(year: 2025) == year)
    }

    // MARK: The printers' numbers

    /// Rows copied from Saal's tables: pages, width, spine and fold-over in pixels, at 302 dpi for 28 x 19 and at 300 dpi for 21 x 28.
    @Test(arguments: [[26, 7115, 143, 107], [32, 7117, 155, 107], [56, 7174, 214, 131], [86, 7222, 285, 155], [116, 7275, 345, 178], [146, 7355, 404, 202], [160, 7405, 428, 202]])
    func theLandscapeCoverMatchesSaalsTable(row: [Int]) { expect(.saal28x19, row, dpi: 302, height: 2449, bleed: (121, 83)) }
    @Test(arguments: [[26, 5415, 142, 106], [42, 5451, 177, 106], [56, 5463, 213, 130], [86, 5520, 283, 154], [116, 5574, 343, 177], [160, 5702, 425, 201]])
    func thePortraitCoverMatchesSaalsTable(row: [Int]) { expect(.saal21x28, row, dpi: 300, height: 3402, bleed: (110, 83)) }

    func expect(_ product: PrintProduct, _ row: [Int], dpi: Double, height: Double, bleed: (Double, Double)) {
        let format = PrintFormat(product), sheet = CoverSheet(pages: row[0], format), k = format.scale, pixel = 25.4 / dpi
        #expect(abs(sheet.width * k - Double(row[1]) * pixel) < 0.1 && abs(sheet.height * k - height * pixel) < 0.1)
        #expect(abs(sheet.spine * k - Double(row[2]) * pixel) < 0.1 && abs(sheet.fold * k - Double(row[3]) * pixel) < 0.1)
        #expect(abs(sheet.bleedX * k - bleed.0 * pixel) < 0.1 && abs(sheet.bleedY * k - bleed.1 * pixel) < 0.1)
        #expect((0...8).contains(sheet.trimmedFront.height * k - (product.high ?? 0)), "a little higher than the pages")
    }

    @Test func cewesNumbersNeedAPageHeight() {
        #expect(PrintProduct.ceweLandscape.takes(Self.landscape) && !PrintProduct.cewePortrait.takes(Self.landscape) && !PrintProduct.ceweXL.takes(Self.landscape))
        var without = Self.landscape; without.height = nil
        #expect(!PrintProduct.ceweLandscape.takes(without))
        var square = Printers.template(24); #expect(PrintProduct.ceweXL.takes(square)); square.height = 292; #expect(!PrintProduct.ceweXL.takes(square))
    }

    @Test func typedNumbersSetTheHeight() async throws {
        var year = try await oldBook(.ceweLandscape)
        #expect(year.pageHeight == 202.5)
        try await laidOut(&year, year.setSizes(Self.landscape))
        #expect(abs((year.pageHeight ?? 0) - 206.0 / 282 * 270) < 1e-9 && year.months[0].pages.allSatisfy { $0.height == year.pageHeight && !$0.needsLayout })
        let again = try JSONDecoder().decode(Cover.self, from: JSONEncoder().encode(year.cover))
        #expect(again.format.sizes == Self.landscape)
    }

    // MARK: The files

    @Test(arguments: [(PrintProduct.saal28x19, 566.0, 194.0), (.saal21x28, 426, 276)]) func saalsPagesHaveSaalsSize(product: PrintProduct, width: Double, height: Double) async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let year = try await book(product)
        var pages = year.months[0].pages
        pages[2].placed[0].slot = pages[2].photoArea
        try await writePDF(pages, to: url, format: year.cover.format) { _, _ in solid(400, 300, red: 1) }
        let pdf = try #require(PDFDocument(url: url)), page = try #require(pdf.page(at: 0)), media = page.bounds(for: .mediaBox), trim = page.bounds(for: .trimBox)
        #expect(pdf.pageCount == 2)
        #expect(abs(media.width * mm - width) < 0.01 && abs(media.height * mm - height) < 0.01)
        #expect(abs(trim.width * mm - width + 6) < 0.01 && abs(trim.height * mm - height + 6) < 0.01 && abs(trim.minY * mm - 3) < 0.01)
        #expect(page.string?.contains("A long day.") == true)
        let ink = try Ink(url, page: 2)
        #expect(ink.isRed(0.4, 0.4) && ink.isRed(0.4, height - 0.4) && ink.isRed(width / 2 - 0.6, height / 2) && !ink.isRed(width / 2 + 0.6, height / 2), "into the bleed, and up to the fold")
    }

    @Test func cewesPagesAreSingleAndAsHighAsTyped() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var year = try await oldBook(.ceweLandscape)
        await #expect(throws: LayoutError.self) { try await writePDF(year.pages, to: url, format: year.cover.format) { _, _ in solid(4, 3, red: 1) } }
        try await laidOut(&year, year.setSizes(Self.landscape))
        try await writePDF(year.pages, to: url, format: year.cover.format) { _, _ in solid(400, 300, red: 1) }
        let box = try #require(PDFDocument(url: url)?.page(at: 1)).bounds(for: .mediaBox)
        #expect(abs(box.width * mm - 285) < 0.01 && abs(box.height * mm - 212) < 0.01)
        try await writeCover(year.cover, pages: 26, to: url) { _, _ in solid(400, 300, red: 1) }
        let cover = try #require(PDFDocument(url: url)?.page(at: 0)).bounds(for: .mediaBox)
        #expect(abs(cover.width * mm - (590 + 24)) < 0.01 && abs(cover.height * mm - (212 + 24)) < 0.01)
    }

    // MARK: What is on a page

    @Test(arguments: others) func coversKeepPhotosAndWordsApartAndOnTheBoards(product: PrintProduct) {
        for design in Cover.Design.allCases {
            var cover = Cover(year: 2025, name: "By the lake")
            cover.choose(product); cover.design = design; cover.front = .init(photo("front")); cover.back = .init(photo("back"))
            cover.subtitle = "Our summer"; cover.text = String(repeating: "A long day by the lake. ", count: 30)
            let sheet = CoverSheet(pages: 26, cover.format), front = sheet.trimmedFront, back = sheet.trimmedBack
            var photos: [Slot] = [], words: [Slot] = []
            for item in cover.items(on: sheet) {
                switch item {
                case .photo(let placed): photos.append(placed.slot)
                case .text(_, _, _, let slot, let turned): if !turned { words.append(slot) }
                default: break
                }
            }
            for slot in words {
                let board = slot.x > front.x ? front : back
                #expect(slot.x >= board.x && slot.x + slot.width <= board.x + board.width && slot.y > board.y + 5 && slot.y + slot.height < board.y + board.height - 5, "\(design) \(slot)")
                for photo in photos where design == .framed || slot.x < front.x {
                    #expect(slot.y >= photo.y + photo.height || slot.y + slot.height <= photo.y || slot.x >= photo.x + photo.width || slot.x + slot.width <= photo.x, "\(design) \(slot) \(photo)")
                }
            }
        }
    }

    @Test(arguments: others) func automaticPagesFillTheirRoom(product: PrintProduct) async throws {
        let height = (PrintFormat(product).pageHeight ?? 0) - 20
        var covered = 0.0
        for start in [0, 3, 6, 9] { for count in 2...11 {
            let slots = try await TreeLayouter().slots(aspects: AutomaticLayout.aspects(count, from: start), width: 250, height: height)
            #expect(slots.allSatisfy { $0.x > -1e-6 && $0.y > -1e-6 && $0.x + $0.width < 250 + 1e-6 && $0.y + $0.height < height + 1e-6 })
            covered += slots.map { $0.width * $0.height }.reduce(0, +) / (250 * height) / 40
        } }
        #expect(covered > 0.78, "\(covered)")
    }
}
