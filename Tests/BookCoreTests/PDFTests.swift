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
