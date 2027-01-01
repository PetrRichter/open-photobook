import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import BookCore

@Suite struct Printers {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    let mm = 25.4 / 72

    /// Made up for these tests: as somebody typed them in before the app knew CEWE's own sizes.
    static func template(_ pages: Int, side: Double = 292, spine: Double = 14) -> TemplateSizes {
        TemplateSizes(pages: pages, side: side, coverWidth: 2 * side + 6 + spine, coverHeight: side + 6, spine: spine, coverBleed: 12)
    }
    func cewe(_ pages: Int) -> Cover {
        var cover = Cover(year: 2026)
        cover.product = PrintProduct.ceweXL.id; cover.template = Self.template(pages)
        return cover
    }

    // MARK: Which book

    @Test func aBookSavedBeforeThereWasAChoiceStaysSaals28AndItsFileStaysTheSame() throws {
        let old = #"{"design":"framed","look":"night","spine":"2025","subtitle":"","text":"Thanks","title":"Our Year","year":2025}"#
        let cover = try JSONDecoder().decode(Cover.self, from: Data(old.utf8))
        #expect(cover.format.product == .saal28 && cover.format.scale == 1)
        let coder = JSONEncoder(); coder.outputFormatting = .sortedKeys
        #expect(String(decoding: try coder.encode(cover), as: UTF8.self) == old)
    }

    @Test func theChoiceIsKeptWithTheBook() throws {
        let cover = cewe(26), again = try JSONDecoder().decode(Cover.self, from: JSONEncoder().encode(cover))
        #expect(again == cover && again.format.product == .ceweXL && again.format.sizes == Self.template(26))
        var newer = cover; newer.product = "a printer of a later version"
        #expect(newer.format.product == .saal28)
    }

    @Test func everyProductIsWhole() {
        #expect(Set(PrintProduct.all.map(\.id)).count == PrintProduct.all.count && PrintProduct.all.first == .saal28)
        for product in PrintProduct.all {
            #expect((product.pageCounts.upperBound - product.pageCounts.lowerBound) % product.step == 0, "the largest book can be reached")
            #expect(product.side == nil || product.covers != nil, "what is not published is asked for")
        }
        #expect(PrintProduct.ceweXL.shop(in: "CH").upload.host() == "www.cewe.ch" && PrintProduct.ceweXL.shop(in: "FR").upload.host() == "www.cewe.de")
        #expect(PrintProduct.saal28.shop(in: "FR").upload.host() == "www.saal-digital.fr" && PrintProduct.saal28.shop(in: "CH").upload.host() == "www.saal-digital.eu")
        for product in [PrintProduct.saal28, .ceweXL, .whiteWallStorySquare] { #expect(product.shop(in: "IT").upload.absoluteString.contains(#/\.it/|\/it\//#), "\(product.id) has an Italian page") }
        for product in [PrintProduct.saal28, .whiteWallStorySquare] { #expect(product.shop(in: "ES").upload.absoluteString.contains(#/\.es/|\/es\//#), "\(product.id) has a Spanish page") }
        // Switzerland has two languages at WhiteWall.
        #expect(["fr", "de"].map { PrintProduct.whiteWallStorySquare.shop(in: "CH", language: $0).upload.path() } == ["/ch-fr/beau-livre/telechargement-pdf", "/ch/bildband/pdf-upload"])
    }

    // MARK: Saal 19 x 19

    /// Rows copied from Saal's table: pages, width, spine and fold-over in pixels at 302 dpi.
    @Test(arguments: [[26, 4927, 143, 107], [34, 4944, 155, 107], [54, 4971, 190, 107], [56, 4987, 202, 131], [84, 5034, 250, 131], [86, 5034, 285, 155],
                      [114, 5079, 333, 155], [116, 5088, 345, 178], [130, 5104, 369, 178]])
    func theSmallCoverMatchesSaalsTable(row: [Int]) {
        let format = PrintFormat(.saal19), sheet = CoverSheet(pages: row[0], format), k = format.scale, pixel = 25.4 / 302
        #expect(abs(sheet.width * k - Double(row[1]) * pixel) < 0.1 && abs(sheet.height * k - 2449 * pixel) < 0.1)
        #expect(abs(sheet.spine * k - Double(row[2]) * pixel) < 0.1 && abs(sheet.fold * k - Double(row[3]) * pixel) < 0.1)
        #expect(abs(sheet.bleedX * k - 121 * pixel) < 0.1 && abs(sheet.bleedY * k - 83 * pixel) < 0.1)
        #expect(abs(sheet.trimmedFront.height - CoverSheet(pages: row[0]).trimmedFront.height) < 3, "on the screen it is as large as the other")
    }

    @Test func aSmallBookIsTheSameBookScaled() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var left = Page(photos: [photo("a")]), right = Page(title: "By the lake", text: "A long day.", photos: [photo("b")])
        left.border = .none; left.placed[0].slot = left.photoArea
        right = try await right.laidOut(by: RowLayouter())
        var asked: [String: Int] = [:]
        try await writePDF([left, right], to: url, format: PrintFormat(.saal19)) { photo, pixels in asked[photo.id] = pixels; return solid(400, 300, red: 1) }
        let page = try #require(PDFDocument(url: url)?.page(at: 0)), media = page.bounds(for: .mediaBox), trim = page.bounds(for: .trimBox)
        #expect(abs(media.width * mm - 382) < 0.01 && abs(media.height * mm - 194) < 0.01, "4527 x 2299 pixels at 301 dpi")
        #expect(abs(trim.width * mm - 376) < 0.01 && abs(trim.minX * mm - 3) < 0.01)
        #expect(page.string?.contains("By the lake") == true)
        // 250 of 270 mm, on a page of 188
        #expect(abs(Double(try #require(asked["b"])) - 250 * 188 / 270 / 25.4 * 300) < 2)
        let ink = try Ink(url, page: 1)
        #expect(ink.isRed(0.3, 0.3) && ink.isRed(0.3, 193.7) && ink.isRed(190.7, 97), "the photo fills the whole bleed and ends at the fold")
        #expect(!ink.isRed(191.5, 97))
    }

    @Test func textsOnASmallCoverStayLargeEnough() {
        var cover = Cover(year: 2026)
        cover.product = PrintProduct.saal19.id; cover.text = String(repeating: "A long day by the lake. ", count: 30); cover.subtitle = "A year"; cover.spine = "2026 by the lake"
        for case .text(_, _, let size, _, _) in cover.items(on: CoverSheet(pages: 26, cover.format)) { #expect(size * cover.format.scale > 9.99) }
    }

    // MARK: CEWE

    @Test func cewesPagesAreSingleAndBeginOnTheRight() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var pages = (0..<24).map { _ in Page() }
        pages[0].look = .night; pages[1].look = .night
        pages[1].border = .none; pages[1].placed = [Placed(photo: photo("a"), slot: .none)]; pages[1].placed[0].slot = pages[1].photoArea
        pages[23].title = "The last one"
        try await writePDF(pages, to: url, format: cewe(24).format) { _, _ in solid(400, 300, red: 1) }
        let pdf = try #require(PDFDocument(url: url))
        #expect(pdf.pageCount == 26, "an empty page before the first and one after the last")
        for i in [0, 1, 25] {
            let page = try #require(pdf.page(at: i))
            #expect(abs(page.bounds(for: .mediaBox).width * mm - 295) < 0.01 && abs(page.bounds(for: .mediaBox).height * mm - 298) < 0.01)
            // Bleed at the top, the bottom and outside, none at the fold: so are the pages of CEWE's own InDesign templates (docs/printers-to-add.md).
            #expect(abs(page.bounds(for: .trimBox).width * mm - 292) < 0.01 && abs(page.bounds(for: .trimBox).minX * mm - (i % 2 == 0 ? 0 : 3)) < 0.01)
        }
        #expect(pdf.page(at: 24)?.string?.contains("The last one") == true && pdf.page(at: 25)?.string?.isEmpty != false)
        let photo = try Ink(url, page: 3), empty = try Ink(url, page: 1)
        #expect([0.4, 294.6].allSatisfy { x in [0.4, 297.6].allSatisfy { photo.isRed(x, $0) } }, "from the fold into the bleed on the other three sides")
        #expect(abs(empty.red(100, 100) - Look.night.paper.red) < 0.02, "it looks like the page beside it")
        let file = String(decoding: try Data(contentsOf: url).prefix(8), as: UTF8.self)
        #expect(file == "%PDF-1.3", "the version CEWE's own export has")
    }

    @Test func cewesCoverHasTheSizesOfItsTemplate() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var cover = cewe(24)
        cover.front = .init(photo("front")); cover.look = .night
        try await writeCover(cover, pages: 24, to: url) { _, _ in solid(400, 300, red: 1) }
        let page = try #require(PDFDocument(url: url)?.page(at: 0)), media = page.bounds(for: .mediaBox), trim = page.bounds(for: .trimBox)
        #expect(abs(media.width * mm - (604 + 24)) < 0.01 && abs(media.height * mm - (298 + 24)) < 0.01)
        #expect(abs(trim.width * mm - 604) < 0.01 && abs(trim.minX * mm - 12) < 0.01)
        let ink = try Ink(url, page: 1)
        #expect(ink.isRed(628 / 2 + 7.5, 60) && ink.isRed(627.5, 0.5) && !ink.isRed(628 / 2 + 6.5, 60), "the front begins where the spine of 14 mm ends")
    }

    @Test func withoutTheRightSizesNoFileIsWritten() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: LayoutError.self) { try await writeCover(cewe(24), pages: 32, to: url) { _, _ in solid(4, 3, red: 1) } }
        var none = cewe(24); none.product = PrintProduct.cewePortrait.id; none.template = nil  // an older book
        await #expect(throws: LayoutError.self) { try await writePDF([Page(), Page()], to: url, format: none.format) { _, _ in solid(4, 3, red: 1) } }
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let shown = CoverSheet(pages: 24, none.format), saals = CoverSheet(pages: 24)
        #expect(shown.width == saals.width && shown.spine == saals.spine && shown.fold == saals.fold && shown.height == saals.height + 90, "until then the screen shows a cover like Saal's")
    }

    @Test func sizesThatCannotBeRightAreNotTaken() {
        let xl = PrintProduct.ceweXL, good = Self.template(24)
        #expect(xl.takes(good) && !PrintProduct.ceweSquare.takes(good) && PrintProduct.ceweSquare.takes(Self.template(24, side: 205)))
        for wrong: WritableKeyPath<TemplateSizes, Double> in [\.side, \.coverWidth, \.coverHeight, \.spine, \.coverBleed] {
            for factor in [0, 0.1, 10, .nan] { var bad = good; bad[keyPath: wrong] *= factor; #expect(!xl.takes(bad), "\(wrong) times \(factor)") }
        }
        var other = cewe(24); other.product = PrintProduct.ceweSquare.id
        #expect(other.format.sizes == nil)
    }

    // MARK: The sizes CEWE's template generator holds

    /// As the printer counts: pages, back and front together, their height, and the spine, all without bleed, for Digitaldruck Standard. Back and front were read from
    /// the InDesign files in the generator (XL: 599.5 mm with a spine of 7.5), the spines from its table; docs/printers-to-add.md.
    static let cewesCovers: [(product: PrintProduct, pages: Int, sides: Double, height: Double, spine: Double, bleedX: Double)] = [
        (.ceweXL, 26, 592, 296, 7, 10), (.ceweXL, 74, 592, 296, 10.9, 10), (.ceweXL, 202, 592, 296, 21.3, 10),
        (.ceweSquare, 34, 420, 210, 7, 10), (.ceweSquare, 42, 420, 210, 8.3, 10), (.ceweSquare, 154, 420, 210, 17.4, 10),
        (.ceweLandscape, 26, 550, 210, 7, 10), (.ceweLandscape, 194, 550, 210, 20, 10),
        (.cewePortrait, 58, 420, 275, 9.6, 10), (.cewePortrait, 194, 420, 275, 20, 10),
        (.ceweCompact, 26, 390, 153, 7, 15), (.ceweCompact, 74, 390, 153, 10.9, 15),
        (.ceweXXLLandscape, 26, 778, 296, 9, 15), (.ceweXXLLandscape, 178, 778, 296, 20.7, 15),
        (.ceweXXLPortrait, 26, 552, 362, 7, 10), (.ceweXXLPortrait, 178, 552, 362, 18.7, 10)]
    @Test func cewesCoversAreTheGenerators() {
        for row in Self.cewesCovers { expectCover(row.product, row.pages, row.sides + row.spine, row.height, row.spine, bleed: (row.bleedX, 10), fold: 9) }
    }
    func expectCover(_ product: PrintProduct, _ pages: Int, _ width: Double, _ height: Double, _ spine: Double, bleed: (Double, Double), fold: Double) {
        let sheet = CoverSheet(pages: pages - product.emptyPages, PrintFormat(product)), k = sheet.scale, name = "\(product.id), \(pages) pages"
        #expect(product.pageCounts.contains(pages) && (pages - product.pageCounts.lowerBound) % product.step == 0, "\(name)")
        #expect(abs(sheet.trimmed.width * k - width) < 0.06 && abs(sheet.trimmed.height * k - height) < 0.06, "\(name): \(sheet.trimmed.width * k) x \(sheet.trimmed.height * k)")
        #expect(abs(sheet.spine * k - spine) < 0.06 && abs(sheet.fold * k - fold) < 0.06, "\(name): \(sheet.spine * k)")
        #expect(abs(sheet.bleedX * k - bleed.0) < 0.01 && abs(sheet.bleedY * k - bleed.1) < 0.01, "\(name)")
    }

    @Test func cewesPagesAreTheGenerators() {
        for (product, width, height) in [(.ceweXL, 290, 290), (.ceweSquare, 205, 205), (.ceweLandscape, 270, 205), (.cewePortrait, 205, 270), (.ceweCompact, 190, 148),
                                         (.ceweXXLLandscape, 382, 290), (.ceweXXLPortrait, 270, 356)] as [(PrintProduct, Double, Double)] {
            #expect(product.page?.width == width && product.page?.height == height && !product.bleedsAtFold && product.bleed == 3, "\(product.id)")
        }
    }

    // MARK: Bookfactory, WhiteWall and Lulu

    /// The same as for CEWE. Bookfactory's from the sample covers its page makes, WhiteWall's from its InDesign templates (Gallery Square with 60 pages is 603.4 mm wide; the others
    /// were noted for another paper, so only their sides are from there); docs/printers-to-add.md.
    static let otherCovers: [(product: PrintProduct, pages: Int, sides: Double, height: Double, spine: Double, bleedX: Double, bleedY: Double, fold: Double)] = [
        (.bookfactoryCarre, 40, 418, 210, 7.2, 17, 17, 10), (.bookfactoryCarre, 100, 418, 210, 12.9, 17, 17, 10), (.bookfactoryCarre, 318, 418, 210, 33.4, 17, 17, 10),
        (.bookfactoryMaxi, 40, 608, 299, 7.4, 17, 17, 10), (.bookfactoryMaxi, 16, 608, 299, 6, 17, 17, 10), (.bookfactoryWide, 100, 548, 210, 13.1, 17, 17, 10),
        (.bookfactoryStandard, 100, 418, 275, 12.9, 17, 17, 10), (.bookfactoryA4Hoch, 100, 428, 302, 13.1, 17, 17, 10), (.bookfactoryA4Quer, 40, 602, 215, 7.4, 17, 17, 10),
        (.bookfactoryJumbo, 100, 808, 299, 13.1, 17, 17, 10), (.bookfactoryPanorama, 40, 418, 155, 7.2, 17, 17, 10), (.bookfactoryCarre, 16, 418, 210, 6, 17, 17, 10),
        (.whiteWallGallerySquare, 60, 592, 296, 11.4, 10, 10, 12), (.whiteWallGallerySquare, 200, 592, 296, 23.4, 10, 10, 12), (.whiteWallStorySquare, 28, 420, 210, 8.4, 10, 10, 12),
        (.whiteWallExhibitionLandscape, 44, 550, 210, 9.9, 10, 10, 12), (.whiteWallExhibitionPortrait, 124, 420, 275, 17.4, 10, 10, 12),
        (.whiteWallPortfolioLandscape, 100, 778, 296, 14.4, 15, 10, 12), (.whiteWallPortfolioPortrait, 28, 552, 362, 8.4, 10, 10, 12)]
    @Test func theOthersCoversAreAsPublished() {
        for row in Self.otherCovers { expectCover(row.product, row.pages, row.sides + row.spine, row.height, row.spine, bleed: (row.bleedX, row.bleedY), fold: row.fold) }
    }
    /// The whole file with its wrap, in inches, as Lulu's own cover templates have it.
    @Test func lulusCoversAreItsTemplates() {
        for (product, pages, width, height) in [(.luluSquare, 60, 19, 10.25), (.luluSquare, 224, 19.563, 10.25), (.luluLandscape, 86, 24.25, 10.25)] as [(PrintProduct, Int, Double, Double)] {
            let sheet = CoverSheet(pages: pages - 2, PrintFormat(product)), inch = 25.4 / sheet.scale
            #expect(abs(sheet.width / inch - width) < 0.001 && abs(sheet.height / inch - height) < 0.001 && abs(sheet.bleedX / inch - 0.625) < 0.001, "\(product.id), \(pages) pages")
        }
        #expect(abs(CoverSheet(pages: 82, PrintFormat(.luluPortrait)).height * PrintFormat(.luluPortrait).scale / 25.4 - 12.75) < 0.001)
    }

    @Test func whatAPrinterDoesNotSayIsNotInvented() async throws {
        #expect(PrintProduct.all.filter { $0.smallestSans == nil }.allSatisfy { ["Bookfactory", "WhiteWall", "Lulu"].contains($0.printer) && $0.smallestSerif == nil })
        var year = try await year(14, .bookfactoryCarre), small = TextStyle()
        small.size = 7
        year.months[0].pages[5].text = "A long day."; year.months[0].pages[5].textStyle = small
        #expect(!kinds(year).contains { if case .smallText = $0 { true } else { false } })
    }

    /// A rule of our own where the printer has none: Saal's 15 x 15 and Bookfactory's A5 hoch are not offered, because words of the usual size get too small on them.
    @Test func captionsStayLegibleInEverySize() {
        for product in PrintProduct.all { #expect(PageText.captionSize * PrintFormat(product).scale >= 6, "\(product.id)") }
    }

    // MARK: Who is offered first

    @Test func printersOfTheRegionComeFirst() {
        #expect(PrintProduct.printers(in: "CH").first == "Bookfactory" && PrintProduct.printers(in: "CH")[1...2] == ["CEWE", "WhiteWall"], "with a shop for Switzerland")
        for region in ["DE", "CZ", "GB", "FR", "US", nil] { #expect(PrintProduct.printers(in: region).last == "Bookfactory", "it delivers in Switzerland only") }
        #expect(PrintProduct.printers(in: "DE").first == "CEWE" && PrintProduct.printers(in: "CZ").first == "CEWE")
        #expect(PrintProduct.printers(in: "FR") == ["Saal", "WhiteWall", "CEWE", "Lulu", "Bookfactory"], "CEWE has no page for PDFs in France")
        #expect(PrintProduct.printers(in: "SE") == ["Saal", "CEWE", "WhiteWall", "Lulu", "Bookfactory"] && PrintProduct.printers(in: nil) == PrintProduct.printers(in: "SE"))
        #expect(PrintProduct.printers(in: "US").first == "Lulu", "the others are at home in Europe")
        #expect(PrintProduct.onlyRegion(of: "Bookfactory") == "CH" && PrintProduct.onlyRegion(of: "CEWE") == nil)
    }

    @Test func everySizeIsOfferedOnceUnderItsShape() {
        for region in ["DE", "CH", "IT", "BE", nil] {
            let offered = PrintProduct.printers(in: region).flatMap { printer in PrintProduct.Shape.allCases.flatMap { PrintProduct.sizes(of: printer, $0, in: region) } }
            #expect(Set(offered).count == offered.count && Set(PrintProduct.all).subtracting(offered) == (["CH", "IT", "BE"].contains(region) ? [.ceweXXLLandscape] : []), "its spine is another one there")
        }
        #expect(PrintProduct.sizes(of: "Bookfactory", .square, in: "CH") == [.bookfactoryCarre, .bookfactoryMaxi], "30 x 29.4 cm counts as square")
        #expect(PrintProduct.sizes(of: "CEWE", .landscape, in: "DE") == [.ceweCompact, .ceweLandscape, .ceweXXLLandscape], "from small to large")
    }

    // MARK: Every table

    @Test func theSpineGrowsWithThePages() throws {
        for product in PrintProduct.all {
            let table = try #require(product.covers), range = product.pageCounts
            for (a, b) in zip(table.rows, table.rows.dropFirst()) { #expect(a[0] < b[0] && a[1] <= b[1] && a[2] <= b[2] && a[3] <= b[3], "\(product.id): \(a), \(b)") }
            #expect(table.rows[0][0] <= range.lowerBound && table.rows.last![0] <= max(range.upperBound, 202), "\(product.id)")
            // Half a cover is a little wider than a page, whatever the spine.
            for row in table.rows { #expect((0...8).contains(Double(row[1] - row[2]) / 2 * table.mm - Double(table.bleedX) * table.mm - product.side!), "\(product.id): \(row)") }
        }
    }

    /// The thinnest book of every printer has a year on its spine, whatever the look, and no word is smaller than 8 pt (10 pt at Saal).
    @Test(arguments: PrintProduct.all) func theYearHasRoomOnEverySpine(product: PrintProduct) {
        for look in Look.allCases {
            var cover = Cover(year: 2026)
            cover.choose(product); cover.look = look
            let sheet = CoverSheet(pages: product.ownPages.lowerBound, cover.format), least = product.hasSpreads ? 10.0 : 8
            #expect(cover.tooLong(on: sheet).isEmpty, "\(look)")
            for case .text(_, _, let size, let slot, let turned) in cover.items(on: sheet) where turned { #expect(size * sheet.scale > least - 0.01 && slot.width < sheet.spine * 0.9 + 0.01, "\(look)") }
        }
    }

    // MARK: What to know before and when ordering

    @Test func whoIsSentToTheGermanShopIsTold() {
        for region in ["FR", "ES", "AT", "US"] { #expect(PrintProduct.ceweXL.opensGermanShop(in: region) && PrintProduct.ceweXL.notes(in: region).contains("German")) }
        for region in ["DE", "CH", "GB", "CZ"] { #expect(!PrintProduct.ceweXL.opensGermanShop(in: region) && PrintProduct.ceweXL.notes(in: region) == PrintProduct.ceweXL.note) }
        #expect(!PrintProduct.ceweXL.opensGermanShop(in: nil) && PrintProduct.all.allSatisfy { $0.printer == "CEWE" || !$0.opensGermanShop(in: "FR") })
    }
    @Test func everyPrinterSaysWhatToKnow() {
        for product in PrintProduct.all {
            let same = PrintProduct.all.filter { $0.printer == product.printer }
            #expect(!product.about.isEmpty && same.allSatisfy { $0.about == product.about })
            #expect(product.note.contains("Choose exactly this paper") == ["CEWE", "WhiteWall", "Bookfactory"].contains(product.printer), "their spines are for one paper")
        }
        #expect(PrintProduct.saal28.note.contains("barcode") && PrintProduct.saal28.choice.contains("28 × 28 cm"))
    }

    // MARK: Books from before the app knew them

    @Test func typedSizesStayUntilASizeIsChosenAgain() throws {
        var year = YearBook(cover: cewe(32))
        #expect(year.cover.format.isTyped && year.cover.format.sizes == Self.template(32) && year.cover.format.lacksSizes(pages: 40))
        #expect(year.cover.format.choice.contains("your template") && year.cover.format.ownPages == 24...200)
        year.choose(.ceweXL)
        #expect(!year.cover.format.isTyped && year.cover.template == nil && year.cover.format == PrintFormat(.ceweXL) && !year.cover.format.lacksSizes(pages: 40))
        #expect(year.cover.format.choice.contains("standard paper"))
        // Nothing was typed in yet: square pages stay as they are with CEWE's own numbers.
        var untyped = cewe(32); untyped.template = nil
        #expect(untyped.format == PrintFormat(.ceweXL))
        // CEWE's table is in doubt about the longest Large books, but numbers typed for one still count.
        var long = Cover(year: 2026); long.product = PrintProduct.cewePortrait.id
        #expect(long.format.ownPages == 24...200 && PrintProduct.cewePortrait.ownPages == 24...192)
    }

    // MARK: The print check

    func kinds(_ year: YearBook) -> [PrintProblem.Kind] { PrintCheck.problems(in: year).map(\.kind) }
    func year(_ pages: Int, _ product: PrintProduct) async throws -> YearBook {
        let page = try await PrintChecks.arranged(Page(title: "Day", photos: [photo("a")]))
        var month = MonthBook(year: 2025, month: 7)
        month.pages = (0..<pages).map { _ in var new = Page(); new.placed = page.placed; new.arrangement = page.arrangement; new.title = page.title; return new }
        var year = YearBook(cover: Cover(year: 2025, months: [month]), months: [month])
        year.cover.product = product.id
        return year
    }

    @Test func eachPrinterHasItsOwnPageCounts() async throws {
        for (count, expected) in [(22, .tooFewPages(missing: 2)), (24, nil), (26, .wrongStep(missing: 6)), (30, .wrongStep(missing: 2)), (32, nil),
                                  (200, nil), (202, .tooManyPages(extra: 2))] as [(Int, PrintProblem.Kind?)] {
            let found = PrintCheck.problems(in: try await year(count, .ceweXL))
            #expect(found.map(\.kind) == [expected].compactMap { $0 } && found.allSatisfy(\.isMustFix), "\(count) pages")
        }
        #expect(try await kinds(year(130, .saal19)).isEmpty)
        #expect(try await kinds(year(132, .saal19)) == [.tooManyPages(extra: 2)])
    }

    @Test func choosingAPrinterDoesNotMakeTheCoverEdited() async throws {
        var year = YearBook(cover: Cover(year: 2025))
        let july = try await self.year(26, .ceweXL).months[0]
        year.put(july)
        year.cover.product = PrintProduct.ceweXL.id; year.cover.template = Self.template(26)
        var january = MonthBook(year: 2025, month: 1)
        january.pages = [Page(title: "Snow", photos: [photo("first")]), Page()]
        year.put(january)
        #expect(year.cover.front?.photo.id == "first" && year.cover.product == PrintProduct.ceweXL.id && year.cover.template == Self.template(26))
    }

    @Test func makingAPhotoSmallerMakesNoOtherSoftInALargerBook() async throws {
        var checked = 0
        for (w, n) in stride(from: 400, through: 1500, by: 20).flatMap({ w in [2, 3, 4].map { (w, $0) } }) {
            var year = try await year(26, .ceweXL)
            var page = year.months[0].pages[3]
            page = Page(title: "Day", photos: [photo("soft", w: 700, h: 525), photo("b", w: w, h: w * 3 / 4), photo("c", w: 4000, h: 3000), photo("d", w: 3000, h: 4000)].prefix(n) + [])
            page = try await PrintChecks.arranged(page)
            year.months[0].pages[3] = page
            func soft(_ year: YearBook) -> Set<String> { Set(PrintCheck.problems(in: year).compactMap { if case .softPhoto(let id, _) = $0.kind { id } else { nil } }) }
            let before = soft(year)
            guard let problem = PrintCheck.problems(in: year).first(where: { if case .softPhoto("soft", _) = $0.kind { true } else { false } }), let fixed = year.fixing(problem), fixed.fix == .makeSmaller else { continue }
            checked += 1
            #expect(soft(fixed.year).isSubset(of: before.subtracting(["soft"])), "\(n) photos, \(w)")
        }
        #expect(checked > 0)
    }

    @Test func aYearHasNoNameForChapterFifteen() { #expect(YearBook(cover: Cover(year: 2025)).name(15) == "" && YearBook(cover: Cover(year: 2025)).name(0) == "") }

    @Test func cewesSizesAreAskedForAgainWhenTheBookGetsLonger() async throws {
        var year = try await year(32, .ceweXL)
        year.cover.template = Self.template(32); #expect(kinds(year).isEmpty)
        year.cover.template = Self.template(24); #expect(kinds(year) == [.sizesNeeded], "the spine of another book")
        #expect(year.fixing(PrintCheck.problems(in: year)[0]) == nil)
    }

    @Test func aSmallerBookNeedsFewerPixelsButItsTextGetsSmall() async throws {
        var year = try await year(26, .saal19)
        year.months[0].pages[3].placed[0].photo = photo("small", w: 1300, h: 975)
        #expect(kinds(year).isEmpty, "175 mm wide: 189 dpi")
        year.cover.product = nil
        #expect(kinds(year) == [.softPhoto("small", page: year.months[0].pages[3].id)])
        year.cover.product = PrintProduct.saal19.id
        year.months[0].pages[5].text = "A long day."
        year.months[0].pages[5] = try await PrintChecks.arranged(year.months[0].pages[5])
        year.months[0].pages[7].text = "Another one."
        year.months[0].pages[7] = try await PrintChecks.arranged(year.months[0].pages[7])
        let found = PrintCheck.problems(in: year)
        #expect(found.map(\.kind) == [.smallText(points: 7.7, least: 8)] && found[0].page == 6 && !found[0].isMustFix)
        year.cover.product = nil
        #expect(kinds(year) == [.softPhoto("small", page: year.months[0].pages[3].id)])
    }
}

/// The colours of a page in a PDF, by mm from its top left.
struct Ink {
    let pixels: [UInt8], w: Int, h: Int, k: Double
    init(_ url: URL, page: Int) throws {
        let page = try #require(CGPDFDocument(url as CFURL)?.page(at: page)), box = page.getBoxRect(.mediaBox)
        let w = Int(box.width * 2), h = Int(box.height * 2)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        pixels.withUnsafeMutableBytes { raw in
            let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.scaleBy(x: 2, y: 2); c.drawPDFPage(page)
        }
        self.pixels = pixels; self.w = w; self.h = h; k = 144 / 25.4
    }
    private func value(_ x: Double, _ y: Double, _ channel: Int) -> Double { Double(pixels[(min(Int(y * k), h - 1) * w + min(Int(x * k), w - 1)) * 4 + channel]) / 255 }
    func red(_ x: Double, _ y: Double) -> Double { value(x, y, 0) }
    /// Red, green and blue.
    func colour(_ x: Double, _ y: Double) -> [Double] { [0, 1, 2].map { value(x, y, $0) } }
    func isNear(_ wanted: [Double], _ x: Double, _ y: Double, within step: Double = 0.03) -> Bool { zip(colour(x, y), wanted).allSatisfy { abs($0 - $1) < step } }
    /// Something on the page is as red as `isRed` asks.
    var hasRed: Bool { stride(from: 0, to: pixels.count, by: 4).contains { pixels[$0] > 204 && pixels[$0 + 1] < 77 } }
    func isRed(_ x: Double, _ y: Double) -> Bool { value(x, y, 0) > 0.8 && value(x, y, 1) < 0.3 }
}
