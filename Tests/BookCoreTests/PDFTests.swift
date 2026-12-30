import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import BookCore

func solid(_ w: Int, _ h: Int, red: CGFloat) -> CGImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(srgbRed: red, green: 0, blue: 0, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return c.makeImage()!
}

@Suite struct PrintFile {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")

    func book() async throws -> MonthBook {
        var b = MonthBook(year: 2025, month: 7)
        let pages = [Page(style: .month, title: "July 2025", photos: [photo("a")]),
                     Page(title: "Sisikon · 23 July", text: "Žluté kajaky na jezeře.", photos: [photo("b"), photo("c")]), Page()]
        for page in pages { b.pages.append(try await page.laidOut(by: RowLayouter())) }
        return b
    }

    @Test func hasTheRightSizeBleedAndText() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var asked: [String: Int] = [:]
        try await writePDF(try await book().pages, to: url) { photo, pixels in
            asked[photo.id] = pixels
            return solid(400, 300, red: 1)
        }
        let pdf = try #require(PDFDocument(url: url))
        #expect(pdf.pageCount == 2)
        let page = try #require(pdf.page(at: 0))
        let mm = 25.4 / 72
        #expect(abs(page.bounds(for: .mediaBox).width * mm - 546) < 0.01, "a double page")
        #expect(abs(page.bounds(for: .mediaBox).height * mm - 276) < 0.01)
        #expect(abs(page.bounds(for: .trimBox).width * mm - 540) < 0.01)
        #expect(abs(page.bounds(for: .trimBox).minX * mm - 3) < 0.01)
        #expect(page.string?.contains("July 2025") == true)
        #expect(page.string?.contains("Žluté kajaky") == true)
        // 250 mm wide at 300 dpi
        #expect(try #require(asked["a"]) >= 2952)
    }

    @Test func photosSitWhereTheEditorShowsThem() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let book = try await book()
        try await writePDF(book.pages, to: url) { _, _ in solid(400, 300, red: 1) }
        let page = try #require(PDFDocument(url: url)?.page(at: 0))
        let slot = book.pages[1].placed[0].slot
        let picture = page.thumbnail(of: CGSize(width: 1092, height: 552), for: .mediaBox) // 2 px per mm
        let bitmap = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let scale = Double(bitmap.pixelsWide) / 546
        func red(_ x: Double, _ y: Double) -> Bool {
            let c = bitmap.colorAt(x: Int((x + 3 + 270) * scale)  /* the second page is on the right */, y: Int((y + 3) * scale))!.usingColorSpace(.sRGB)!
            return c.redComponent > 0.8 && c.greenComponent < 0.3
        }
        #expect(red(slot.x + 2, slot.y + 2))
        #expect(red(slot.x + slot.width - 2, slot.y + slot.height - 2))
        #expect(!red(slot.x + 2, slot.y - 3))
        #expect(!red(slot.x + 2, slot.y + slot.height + 3))
    }

    @Test func aMissingPhotoStopsTheExportAndKeepsTheOldFile() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("old".utf8).write(to: url)
        let book = try await book()
        await #expect(throws: (any Error).self) {
            try await writePDF(book.pages, to: url) { photo, _ in
                if photo.id == "c" { throw LayoutError("not downloaded") }
                return solid(4, 3, red: 1)
            }
        }
        #expect(try Data(contentsOf: url) == Data("old".utf8))
    }
}

/// No photo is upside down or the wrong way round, wherever it is drawn.
@Suite struct PhotosTheRightWayUp {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    static let red = [0.9, 0.1, 0.1], green = [0.1, 0.7, 0.1], blue = [0.1, 0.1, 0.9], yellow = [0.9, 0.9, 0.1]

    /// Red at the top left, green at the top right, blue at the bottom left, yellow at the bottom right.
    static func quarters(_ w: Int, _ h: Int) -> CGImage {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        // A context counts from the bottom.
        let parts: [(colour: [Double], x: Int, y: Int)] = [(red, 0, h / 2), (green, w / 2, h / 2), (blue, 0, 0), (yellow, w / 2, 0)]
        for part in parts {
            c.setFillColor(CGColor(srgbRed: part.colour[0], green: part.colour[1], blue: part.colour[2], alpha: 1))
            c.fill(CGRect(x: part.x, y: part.y, width: w / 2, height: h / 2))
        }
        return c.makeImage()!
    }
    /// `box` is where the photo lies on the sheet, in real mm from its top left.
    private func expectUpright(_ ink: Ink, _ box: Slot, _ what: String) {
        let left = box.x + box.width * 0.1, right = box.x + box.width * 0.9, top = box.y + box.height * 0.1, bottom = box.y + box.height * 0.9
        let corners: [(name: String, colour: [Double], x: Double, y: Double)] = [
            ("top left", Self.red, left, top), ("top right", Self.green, right, top), ("bottom left", Self.blue, left, bottom), ("bottom right", Self.yellow, right, bottom)]
        for corner in corners { #expect(ink.isNear(corner.colour, corner.x, corner.y, within: 0.08), "\(what), \(corner.name): \(ink.colour(corner.x, corner.y))") }
    }

    /// The shadow of a note is drawn into the photo's own pixels, which is a way of its own.
    @Test(arguments: [false, true]) func onAPage(hasNote: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var page = Page(photos: [photo("a")])
        page.placed[0].slot = Slot(x: 30, y: 40, width: 160, height: 120)
        if hasNote { page.put(Note(.paper, "Lunch", x: 95, y: 90, width: 30)) }
        try await writePDF([page, Page()], to: url) { _, _ in Self.quarters(400, 300) }
        let format = PrintFormat(.saal28), k = format.scale, bleed = format.product.bleed
        expectUpright(try Ink(url, page: 1), Slot(x: bleed + 30 * k, y: bleed + 40 * k, width: 160 * k, height: 120 * k), hasNote ? "under a note" : "alone")
    }

    @Test func onBothSidesOfTheCover() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var cover = Cover(year: 2026)
        cover.design = .framed; cover.front = .init(photo("front")); cover.back = .init(photo("back"))
        try await writeCover(cover, pages: 26, to: url) { _, _ in Self.quarters(400, 300) }
        let sheet = CoverSheet(pages: 26, cover.format), k = sheet.scale, ink = try Ink(url, page: 1)
        for side in [Cover.Side.front, .back] {
            let slot = try #require(cover.placed(side, on: sheet)).slot
            expectUpright(ink, Slot(x: slot.x * k, y: slot.y * k, width: slot.width * k, height: slot.height * k), side.rawValue)
        }
    }

    /// Each half is written by itself for a printer that takes single pages.
    @Test func acrossTwoSinglePages() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var year = YearBook(cover: Cover(year: 2026)), month = MonthBook(year: 2026, month: 7)
        year.cover.choose(.ceweXL)
        month.pages = [Page(photos: [photo("wide", w: 6000, h: 3000)]), Page()]
        year.months = [month]
        year.layAcross("wide", of: month.pages[0].id)
        try #require(shownPages(year.pages)[0].isAcross)
        try await writePDF(year.pages, to: url, format: year.cover.format) { _, _ in Self.quarters(600, 300) }
        let sheets = try PrintedFile(url).sheets, left = try Ink(url, page: 2), right = try Ink(url, page: 3)
        try #require(sheets.count == 4)
        let high = sheets[1].height, wide = sheets[1].width
        let spots: [(ink: Ink, name: String, top: [Double], bottom: [Double])] = [(left, "left", Self.red, Self.blue), (right, "right", Self.green, Self.yellow)]
        for spot in spots {
            for x in [wide * 0.1, wide * 0.9] {
                #expect(spot.ink.isNear(spot.top, x, high * 0.1, within: 0.08), "\(spot.name), top: \(spot.ink.colour(x, high * 0.1))")
                #expect(spot.ink.isNear(spot.bottom, x, high * 0.9, within: 0.08), "\(spot.name), bottom: \(spot.ink.colour(x, high * 0.9))")
            }
        }
    }
}
