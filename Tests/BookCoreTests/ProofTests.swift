import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import BookCore

/// The one small file for the screen, read back with `PrintedFile`.
@Suite struct Proofs {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")

    /// Six pages: a borderless photo on the left, one with a border on the right, a note, and an empty end. Not `isKnown`: as a book was saved before the app knew CEWE's sizes.
    func book(_ product: PrintProduct?, isKnown: Bool = true) -> YearBook {
        var cover = Cover(year: 2026)
        cover.product = product?.id
        if let product, isKnown { cover.choose(product); cover.template = Preflight.format(product, pages: 6).sizes }
        cover.title = "Our summer"; cover.spine = "Along the spine"; cover.text = "Twelve months"
        cover.front = .init(photo("front")); cover.back = .init(photo("back"))
        var month = MonthBook(year: 2026, month: 7)
        month.pages = (1...5).map { Page(title: $0 == 1 ? "" : "Title of page \($0)") }  // the sixth fills up the month
        for i in month.pages.indices { month.pages[i].height = cover.format.pageHeight }
        month.pages[0].border = .none; month.pages[0].placed = [Placed(photo: photo("a"), slot: .none)]; month.pages[0].placed[0].slot = month.pages[0].photoArea
        month.pages[1].placed = [Placed(photo: photo("b"), slot: Slot(x: 40, y: 60, width: 120, height: 90))]
        month.pages[2].put(Note(.bubble, "Cheese!", x: 60, y: 60))
        return YearBook(cover: cover, months: [month])
    }
    /// Full of grain, so that a file is as large as with real photos.
    static func grain(_ photo: Photo, _ pixels: Int) -> CGImage {
        let w = pixels, h = pixels * 3 / 4, c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let bytes = c.data!.assumingMemoryBound(to: UInt32.self)
        var state: UInt32 = 1
        for i in 0..<w * h { state ^= state << 13; state ^= state >> 17; state ^= state << 5; bytes[i] = state }
        return c.makeImage()!
    }
    func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.1 }

    /// Printers of double pages, of single ones with and without bleed at the fold, old books for CEWE (only the Large one still lacks its sizes), and a book for which nobody has chosen one.
    static let kinds: [(PrintProduct?, Bool)] = [(.saal28x19, true), (.ceweLandscape, true), (.ceweXL, true), (.ceweXL, false), (.cewePortrait, false), (nil, true),
                                                   (.bookfactoryMaxi, true), (.whiteWallPortfolioLandscape, true), (.luluPortrait, true)]

    @Test(arguments: Proofs.kinds) func theCoverComesFirstThenDoublePagesAndTheBack(product: PrintProduct?, isKnown: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let book = self.book(product, isKnown: isKnown), format = book.cover.format
        #expect(format.lacksSizes(pages: 6) == (!isKnown && product == .cewePortrait))
        var done: [Double] = []
        try await writeProof(book, to: url, progress: { done.append($0) }) { photo, _ in solid(400, 300, red: photo.id == "back" ? 0.5 : 1) }
        let file = try PrintedFile(url), text = try #require(PDFDocument(url: url))
        #expect(file.sheets.count == 5 && done.count == 5 && done == done.sorted() && done.last == 1)

        // As large as the finished pages lie open, and nothing for a printer.
        let page = format.knowsPage ? format.product.page : nil
        let wide = page?.width ?? format.product.nominal, high = page?.height ?? format.product.nominalHigh ?? wide
        for sheet in file.sheets[1...3] { #expect(near(sheet.width, 2 * wide) && near(sheet.height, high), "\(sheet.width) x \(sheet.height)") }
        // The last one shows the spine beside the back.
        let cover = CoverSheet(pages: 6, format), spine = cover.spine * format.scale
        for (sheet, wide) in [(file.sheets[0], wide), (file.sheets[4], wide + spine)] {
            #expect((0...12).contains(sheet.width - wide) && (0...22).contains(sheet.height - high), "a side of the cover, \(sheet.width) x \(sheet.height), is a little larger than a page")
        }
        for sheet in file.sheets {
            #expect(near(sheet.trim.width, sheet.width) && near(sheet.bleed.width, sheet.width) && near(sheet.trim.height, sheet.height))
            #expect(sheet.fonts.allSatisfy(\.isEmbedded) && sheet.unread.isEmpty, "\(sheet.unread)")
        }

        func says(_ page: Int, _ words: String) -> Bool { text.page(at: page)?.string?.contains(words) == true }
        #expect(says(0, "Our summer") && !says(0, "Twelve months") && !says(0, "spine"))
        #expect(says(4, "Twelve months") && !says(4, "Our summer") && says(4, "spine"))
        #expect(says(1, "Title of page 2") && says(2, "Title of page 3") && says(2, "Title of page 4") && says(2, "Cheese!") && says(3, "Title of page 5"))

        // The front photo fills its side; the borderless one its page up to the fold; the other one is where the app shows it.
        #expect(file.sheets.map(\.pictures.count) == [1, 2, 0, 0, 1])
        let front = try #require(file.sheets[0].pictures.first).box, first = file.sheets[1].pictures[0].box, second = file.sheets[1].pictures[1].box, k = format.scale
        #expect(near(front.minX, 0) && near(front.width, file.sheets[0].width) && near(front.height, file.sheets[0].height))
        #expect(near(first.minX, 0) && near(first.minY, 0) && near(first.maxX, wide) && near(first.maxY, high), "\(first)")
        #expect(near(second.minX, wide + 40 * k) && near(second.minY, 60 * k) && near(second.width, 120 * k), "\(second)")
        let ink = try Ink(url, page: 2)
        #expect(ink.isRed(1, 1) && ink.isRed(wide - 1, high - 1) && !ink.isRed(wide + 1, high - 1))
    }

    @Test(arguments: [PrintProduct.saal28x19, .ceweXL]) func aProofIsSmall(product: PrintProduct) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let book = self.book(product)
        func size() throws -> Int { try Data(contentsOf: url).count }
        try await writeProof(book, to: url) { Self.grain($0, $1) }
        let proof = try size(), pictures = try PrintedFile(url).sheets.flatMap(\.pictures)
        #expect(pictures.count == 4)
        for picture in pictures {
            #expect(picture.dpi.allSatisfy { (108...112).contains($0) }, "\(picture.dpi) dpi")
            #expect(["sRGB", "DeviceRGB"].contains(picture.space), "\(picture.space)")
        }
        try await writePDF(book.pages, to: url, format: book.cover.format) { Self.grain($0, $1) }
        var print = try size()
        try await writeCover(book.cover, pages: 6, to: url) { Self.grain($0, $1) }
        print += try size()
        #expect(print > 5 * proof, "for print it is \(print) bytes, the proof \(proof)")
    }

    @Test func whoStopsAProofKeepsTheOldFile() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("old".utf8).write(to: url)
        let book = self.book(.saal28), url = self.url
        let work = Task { try await writeProof(book, to: url) { _, _ in withUnsafeCurrentTask { $0?.cancel() }; return solid(4, 3, red: 1) } }
        await #expect(throws: CancellationError.self) { try await work.value }
        #expect(try Data(contentsOf: url) == Data("old".utf8))
    }
}
