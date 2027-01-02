import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import BookCore

@Suite struct Covers {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")

    /// Rows copied from Saal's table: pages, width, spine and fold-over in pixels at 300 dpi.
    @Test(arguments: [[26, 6833, 142, 106], [32, 6833, 154, 106], [54, 6880, 189, 106], [56, 6880, 213, 130], [84, 6938, 260, 130], [86, 6938, 283, 154],
                      [100, 6966, 307, 154], [114, 6983, 331, 154], [116, 6991, 343, 177], [140, 7048, 390, 177], [144, 7057, 390, 177], [146, 7070, 402, 201],
                      [160, 7120, 425, 201]])
    func theSheetMatchesSaalsTable(row: [Int]) {
        let sheet = CoverSheet(pages: row[0]), mm = 25.4 / 300
        #expect(abs(sheet.width - Double(row[1]) * mm) < 0.001)
        #expect(abs(sheet.spine - Double(row[2]) * mm) < 0.001)
        #expect(abs(sheet.fold - Double(row[3]) * mm) < 0.001)
        #expect(abs(sheet.trimmedFront.width - 274) < 2, "the front is about as wide as it is high")
        #expect(abs(sheet.trimmedFront.x + sheet.trimmedFront.width + sheet.bleedX - sheet.width) < 0.001)
    }

    @Test func otherPageCountsGetTheNearestSize() {
        #expect(CoverSheet(pages: 0) == CoverSheet(pages: 26))
        #expect(CoverSheet(pages: 27) == CoverSheet(pages: 28))
        #expect(CoverSheet(pages: 500) == CoverSheet(pages: 160))
    }

    func month(_ number: Int, pages: Int) -> MonthBook {
        var b = MonthBook(year: 2026, month: number)
        b.pages = (0..<pages).map { Page(title: "\(number)-\($0)", photos: [photo("\(number)-\($0)")]) }
        b.setLook(.forest)
        return b
    }

    @Test func everyMonthStartsOnALeftPage() {
        let pages = yearPages([month(1, pages: 3), month(2, pages: 2), month(3, pages: 0), month(4, pages: 1)])
        #expect(pages.map(\.title) == ["1-0", "1-1", "1-2", "", "2-0", "2-1", "4-0", ""])
        #expect(pages[3].look == .forest && pages[3].placed.isEmpty)
    }

    @Test func aNewCoverUsesTheFirstPhotoAndIsKept() throws {
        let store = BookStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.folder) }
        var cover = Cover(year: 2026, months: [month(1, pages: 0), month(5, pages: 2)])
        #expect(cover.front?.photo.id == "5-0" && cover.title == "2026" && cover.spine == "2026")
        #expect(try store.cover(year: 2026) == nil)
        cover.back = .init(photo("b")); cover.front?.focus = Focus(x: 0, y: 1); cover.design = .framed; cover.look = .night; cover.text = "Děkujeme"
        try store.save(cover)
        #expect(try store.cover(year: 2026) == cover)
        #expect(store.saved().isEmpty, "a cover is not a month")
    }

    /// Text stays on the board: off the hinge, off the cut edge, and the spine's off both of its edges.
    @Test(arguments: Look.allCases, [26, 160]) func textStaysWhereItCanBeRead(look: Look, pages: Int) {
        let sheet = CoverSheet(pages: pages)
        for design in Cover.Design.allCases {
            var cover = Cover(year: 2026, months: [month(1, pages: 1)])
            cover.design = design; cover.look = look; cover.title = "Our year in the mountains and by the lakes"; cover.subtitle = "Anna & friends"
            cover.text = "Twelve months, eight trips and one very wet tent."; cover.spine = "2026 · Mountains and lakes"
            #expect(cover.tooLong(on: sheet).isEmpty)
            var texts = 0
            for case .text(_, _, let size, let slot, let turned) in cover.items(on: sheet) {
                texts += 1
                #expect(size >= 10)
                let left = turned ? sheet.trimmedSpine.x : slot.x > sheet.width / 2 ? sheet.front.x + sheet.fold : sheet.bleedX
                let right = turned ? left + sheet.spine : slot.x > sheet.width / 2 ? sheet.width - sheet.bleedX : sheet.back.width - sheet.fold
                #expect(slot.x > left + 1 && slot.x + slot.width < right - 1)
                #expect(slot.y > sheet.bleedY + 5 && slot.y + slot.height < sheet.height - sheet.bleedY - 5)
            }
            #expect(texts == (design.hasWords ? 4 : 2))
        }
        var wordy = Cover(year: 2026)
        wordy.text = String(repeating: "Far too much to say. ", count: 200); wordy.spine = wordy.text
        #expect(wordy.tooLong(on: sheet) == [.back, .spine])
    }

    /// On each design, at each place its title can have: where the words and the photo are.
    @Test(arguments: [PrintProduct.saal28, .saal19], Cover.Design.allCases) func everyPlaceKeepsTheTitleOnTheBoardAndWhereItBelongs(product: PrintProduct, design: Cover.Design) throws {
        var cover = Cover(year: 2026, months: [month(1, pages: 1)])
        cover.choose(product); cover.design = design; cover.title = "Bali 2026"; cover.subtitle = "15 – 29 October"; cover.spine = ""
        let sheet = CoverSheet(pages: 40, cover.format), board = sheet.trimmedFront
        for place in design.places.isEmpty ? [nil] : design.places.map(Optional.some) {
            cover.place = place
            let photo = try #require(cover.placed(.front, on: sheet)).slot
            let words = cover.items(on: sheet).compactMap { if case .text(_, let font, _, let slot, _) = $0 { (font, slot) } else { nil } }
            #expect(words.count == (design.hasWords ? 2 : 0))
            for (_, slot) in words {
                #expect(slot.y > board.y + 5 && slot.y + slot.height < board.y + board.height - 5, "\(design) \(String(describing: place))")
                if let place {
                    let middle = (slot.y + slot.height / 2 - board.y) / board.height
                    #expect(place == .top ? middle < 0.4 : place == .middle ? abs(middle - 0.5) < 0.15 : middle > 0.6, "\(design) \(place) \(middle)")
                }
                let isOver = slot.y < photo.y + photo.height && slot.y + slot.height > photo.y
                #expect(isOver == (design == .full || design == .over))
            }
            if words.count == 2 { #expect(!words[0].1.touches(words[1].1), "\(design)") }
            if design == .photo || design == .over { #expect(photo == sheet.front) }
            #expect((cover.covered(on: sheet) != nil) == (design == .full || design == .over))
        }
        // A place that only another design has changes nothing, and waits for it.
        cover.place = .middle
        #expect(cover.titlePlace == (design.places.contains(.middle) ? .middle : design.places.first))
    }
    /// White on a photo; on paper, when there is no photo, in the colour of the look.
    @Test func aTitleOnThePhotoIsWhiteUntilAColourIsChosen() {
        let sheet = CoverSheet(pages: 26)
        func ink(_ cover: Cover) -> Look.Ink? { for case .text("2026", let font, _, _, false) in cover.items(on: sheet) { return font.ink }; return nil }
        var cover = Cover(year: 2026, months: [month(1, pages: 1)])
        cover.design = .over
        #expect(ink(cover) == TextStyle.Colour.white.ink)
        cover.titleStyle = TextStyle(colour: .gold)
        #expect(ink(cover) == TextStyle.Colour.gold.ink)
        cover.titleStyle = nil; cover.front = nil
        #expect(ink(cover) == nil)
    }

    /// The line of "Title Above" has the colour of the title, and is not there without one.
    @Test func theLineGoesWithTheTitle() {
        let sheet = CoverSheet(pages: 26)
        func lines(_ cover: Cover) -> [Look.Ink?] { cover.items(on: sheet).compactMap { if case .line(_, let ink) = $0 { .some(ink) } else { nil } } }
        var cover = Cover(year: 2026, months: [month(1, pages: 1)])
        cover.design = .above; cover.subtitle = "15 – 29 October"
        #expect(lines(cover) == [nil])
        cover.titleStyle = TextStyle(colour: .gold)
        #expect(lines(cover) == [TextStyle.Colour.gold.ink])
        cover.title = ""
        #expect(lines(cover).isEmpty)
    }

    /// The slider of a text goes only over sizes that the cover really draws.
    @Test(arguments: [PrintProduct.saal28, .saal19]) func everySizeThatIsOfferedIsDrawn(product: PrintProduct) {
        var cover = Cover(year: 2026)
        cover.choose(product); cover.title = "Our year by the lakes"; cover.subtitle = "Anna & friends"; cover.text = "Twelve months and one very wet tent."
        let sheet = CoverSheet(pages: 40, cover.format)
        func drawn(_ words: Cover.Words, _ size: Double) -> Double {
            var new = cover
            let style = TextStyle(size: size)
            switch words { case .title: new.titleStyle = style; case .subtitle: new.subtitleStyle = style; case .spine: new.spineStyle = style; case .back: new.textStyle = style }
            return new.size(of: words, on: sheet)
        }
        for words in Cover.Words.allCases {
            let sizes = cover.sizes(of: words, on: sheet, upTo: 72)
            #expect(sizes.contains(cover.size(of: words, on: sheet)), "\(words)")
            #expect(drawn(words, sizes.lowerBound) == sizes.lowerBound && drawn(words, 1) == sizes.lowerBound, "\(words)")
            #expect(drawn(words, 72) <= sizes.upperBound, "\(words)")
            if sizes.upperBound - sizes.lowerBound > 1.001 { #expect(drawn(words, sizes.upperBound) == sizes.upperBound, "\(words)") }
        }
        if product == .saal28 { #expect(cover.sizes(of: .spine, on: sheet, upTo: 28).upperBound < 24, "a thin spine has no room for the usual size") }
    }

    /// Only as much higher as it needs, and only where no photo is.
    @Test func aLongTextOnTheBackUsesTheRoomOfAMissingPhoto() throws {
        let sheet = CoverSheet(pages: 26)
        func slot(_ cover: Cover) throws -> Slot { try #require(cover.items(on: sheet).compactMap { if case .text(_, _, _, let slot, false) = $0, slot.x < sheet.width / 2 { slot } else { nil } }.first) }
        var cover = Cover(year: 2026)
        cover.text = "Twelve months, eight trips and one very wet tent."
        let short = try slot(cover)
        cover.back = .init(photo("back"))
        #expect(try slot(cover) == short, "a text that fits stays where it always was")
        cover.text = String(repeating: "Twelve months, eight trips and one very wet tent. ", count: 28)
        #expect(cover.tooLong(on: sheet) == [.back], "under a photo there is no more room")
        cover.back = nil
        #expect(cover.tooLong(on: sheet).isEmpty)
        let long = try slot(cover)
        #expect(long.y < short.y && long.y > sheet.bleedY + 30 && long.y + long.height < sheet.height - sheet.bleedY - 20)
    }

    @Test func theCoverFileShowsFrontSpineAndBackInTheirPlaces() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var cover = Cover(year: 2026)
        cover.front = .init(photo("front")); cover.back = .init(photo("back")); cover.look = .night
        try await writeCover(cover, pages: 60, to: url) { photo, _ in solid(400, 300, red: photo.id == "front" ? 1 : 0.5) }
        let sheet = CoverSheet(pages: 60)
        let pdf = try #require(PDFDocument(url: url)), mm = 25.4 / 72
        #expect(pdf.pageCount == 1 && pdf.string?.components(separatedBy: "2026").count == 3, "title and spine")
        let box = try #require(pdf.page(at: 0)).bounds(for: .mediaBox)
        #expect(abs(box.width * mm - 6891 * 25.4 / 300) < 0.01 && abs(box.height * mm - 288.04) < 0.01)
        let page = try #require(CGPDFDocument(url as CFURL)?.page(at: 1))
        let w = Int(sheet.width) * 2, h = 576
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        pixels.withUnsafeMutableBytes { raw in
            let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.scaleBy(x: Double(w) / box.width, y: Double(h) / box.height)
            c.drawPDFPage(page)
        }
        func red(_ x: Double, _ y: Double) -> Double { Double(pixels[(Int(y / sheet.height * Double(h)) * w + Int(x / sheet.width * Double(w))) * 4]) / 255 }
        let paper = Look.night.paper.red
        #expect(red(sheet.width - 2, 2) > 0.95 && red(sheet.front.x + 2, 100) > 0.95, "the front photo reaches spine and bleed")
        let back = try #require(cover.placed(.back, on: sheet)?.slot)
        #expect(abs(red(back.x + 60, back.y + 60) - 0.5) < 0.05)
        #expect(abs(red(3, 100) - paper) < 0.02 && abs(red(sheet.width / 2, sheet.height - 40) - paper) < 0.02)
        // The year runs down the spine: light letters in its upper part only.
        let spine = (0..<Int(sheet.spine)).flatMap { x in stride(from: 30.0, to: 60, by: 0.5).map { red(sheet.back.width + Double(x), $0) } }
        #expect(spine.max()! > 0.6)
    }

    @Test func aBorderlessPhotoEndsAtTheFold() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var left = Page(photos: [photo("a")]); left.border = .none
        left.placed[0].slot = left.photoArea
        try await writePDF([left, Page()], to: url) { _, _ in solid(400, 300, red: 1) }
        let picture = try #require(PDFDocument(url: url)?.page(at: 0)?.thumbnail(of: CGSize(width: 2184, height: 1104), for: .mediaBox))
        let bitmap = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        func green(_ mm: Double) -> Double { bitmap.colorAt(x: Int(mm * Double(bitmap.pixelsWide) / 546), y: bitmap.pixelsHigh / 2)!.usingColorSpace(.sRGB)!.greenComponent }
        #expect(green(1) < 0.3 && green(272) < 0.3 && green(274) > 0.9 && green(276) > 0.9)
    }
}
