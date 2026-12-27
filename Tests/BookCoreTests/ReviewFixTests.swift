import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import BookCore

/// Bugs found in the code review of version 1.
@Suite struct ReviewFixes {
    func arranged(_ page: Page) async throws -> Page { try await page.laidOut(by: RowLayouter()) }

    @Test func aPageKnowsWhenItsPositionsAreOutOfDate() async throws {
        let page = try await arranged(Page(photos: [photo("a"), photo("b"), photo("c")]))
        #expect(!page.needsLayout)
        var p = page; p.placed.removeLast()
        #expect(p.needsLayout, "a removed photo leaves a hole")
        p = page; p.text = "Paddling"
        #expect(p.needsLayout, "text takes space from the photos")
        p = page; p.border = .wide
        #expect(p.needsLayout)
        p = page; p.template = LayoutTemplate.all(for: 3)[0].id
        #expect(p.needsLayout)
        #expect(!Page(title: "Only text").needsLayout)
        let reopened = try JSONDecoder().decode(Page.self, from: JSONEncoder().encode(page))
        #expect(!reopened.needsLayout)
    }

    @Test(arguments: Page.Border.allCases) func longTextNeverCoversThePhotos(border: Page.Border) {
        var p = Page(title: "Sisikon", text: String(repeating: "A long day on the lake. ", count: 400), photos: [photo("a")])
        p.border = border
        #expect(p.photoArea.height >= 40)
        #expect(p.photoArea.y + p.photoArea.height <= p.textArea.y)
        #expect(p.textArea.y + p.textArea.height <= PageSize.trim - PageSize.margin + 0.001)
        #expect(p.textIsCut)
        p.text = "Short."
        #expect(!p.textIsCut)
    }

    @Test func theVersionBeforeAFillCanBeBroughtBack() throws {
        let store = BookStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.folder) }
        #expect(try store.previous(year: 2025, month: 7) == nil)
        var b = MonthBook(year: 2025, month: 7)
        b.pages = [Page(title: "By hand")]
        try store.savePrevious(b)
        try store.save(MonthBook(year: 2025, month: 7))
        #expect(try store.previous(year: 2025, month: 7) == b)
        #expect(store.saved().count == 1, "the kept version is not a month of its own")
    }

    /// The photo was cropped in Apple Photos after the page was made.
    @Test func aPhotoWithANewShapeIsCroppedNotSqueezed() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var p = Page(photos: [photo("a", w: 1000, h: 1000)])
        p.placed[0].slot = Slot(x: 50, y: 50, width: 100, height: 100)
        var b = MonthBook(year: 2025, month: 7)
        b.pages = [p]
        try await writePDF(b.pages, to: url) { _, _ in
            let c = CGContext(data: nil, width: 300, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 300, height: 100))
            c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
            return c.makeImage()!
        }
        let image = try #require(PDFDocument(url: url)?.page(at: 0)?.thumbnail(of: CGSize(width: 1092, height: 552), for: .mediaBox))
        let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let scale = Double(bitmap.pixelsWide) / 546
        let color = bitmap.colorAt(x: Int(58 * scale), y: Int(103 * scale))!.usingColorSpace(.sRGB)!
        #expect(color.redComponent > 0.8 && color.blueComponent < 0.3)
    }

    @Test func aCancelledExportWritesNoFile() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var b = MonthBook(year: 2025, month: 7)
        b.pages = [try await arranged(Page(photos: [photo("a")]))]
        let book = b
        let export = Task {
            try await writePDF(book.pages, to: url) { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }  // Cancel is pressed while the last photo loads
                return solid(40, 30, red: 1)
            }
        }
        await #expect(throws: CancellationError.self) { try await export.value }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func aCopyInTheCameraRollIsLeftOutAndTheTripKeepsItsPhoto() {
        let trip = Source(name: "Sisikon", photos: [photo("trip")])
        let roll = Source(name: "Camera Roll", photos: [photo("copy", minutes: 0.1), photo("other", minutes: 50)])
        let aside = nearIdentical(in: [roll, trip], quality: ["trip": 0.1, "copy": 0.9]) { _, _ in 0.1 }
        #expect(aside == ["copy"])
    }
}
