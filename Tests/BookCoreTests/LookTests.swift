import AppKit
import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import BookCore

@Suite struct Looks {
    func book() async throws -> MonthBook {
        var b = MonthBook(year: 2025, month: 7)
        for page in [Page(style: .month, title: "July", photos: [photo("a")]), Page(title: "Sisikon", photos: [photo("b"), photo("c")]), Page()] {
            b.pages.append(try await page.laidOut(by: RowLayouter()))
        }
        return b
    }

    @Test func aLookGoesOnEveryPageAndNewPagesFollowTheirNeighbour() async throws {
        var b = try await book()
        b.pages[1].border = .wide
        b.setLook(.night)
        #expect(b.pages.allSatisfy { $0.look == .night })
        let new = b.addPage(after: b.pages[1].id)
        #expect(b.pages[2].id == new && b.pages[2].look == .night && b.pages[2].border == .wide)
    }

    @Test func whiteIsWhatOldBooksHave() async throws {
        let data = try JSONEncoder().encode(try await book())
        #expect(!String(decoding: data, as: UTF8.self).contains("look"))
        let old = try JSONDecoder().decode(MonthBook.self, from: data)
        #expect(old.pages[0].appearance == .white)
        #expect(!old.pages[0].needsLayout)
    }

    @Test(arguments: Look.allCases) func everyLookUsesInstalledFontsAndReadableText(look: Look) {
        for name in [look.titleFont, look.textFont] {
            let font = Fonts.named(name, 12)
            #expect(CTFontCopyPostScriptName(font) as String == name)
            let letters = Array("ěščřžýáíéúůťďňŘŽßäöü–·àâçèêëîïôœùûÿÀÉÈÊÇŒ«»ìòÈñÑóÁÍÓÚ¿¡".utf16)
            var glyphs = [CGGlyph](repeating: 0, count: letters.count)
            #expect(CTFontGetGlyphsForCharacters(font, letters, &glyphs, letters.count), "the letters of all languages")
        }
        func light(_ c: Look.Ink) -> Double {
            func part(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * part(c.red) + 0.7152 * part(c.green) + 0.0722 * part(c.blue)
        }
        let a = light(look.paper), b = light(look.ink)
        #expect((max(a, b) + 0.05) / (min(a, b) + 0.05) > 7)
    }

    @Test func aFontOfAnotherSizeMakesRoomAgain() async throws {
        var p = try await Page(title: String(repeating: "A long title for a long day ", count: 6), photos: [photo("a")]).laidOut(by: RowLayouter())
        p.look = .warm
        #expect(p.needsLayout == (p.photoArea != p.arrangement?.area))
    }

    @Test func pagesMove() async throws {
        var b = try await book()
        let ids = b.pages.map(\.id)
        b.movePage(ids[2], to: ids[0])
        #expect(b.pages.map(\.id) == [ids[2], ids[0], ids[1]])
        b.movePage(ids[2], to: ids[1])
        #expect(b.pages.map(\.id) == ids, "moving forward puts it after the target")
        b.movePage(ids[0], to: ids[0])
        #expect(b.pages.map(\.id) == ids)
    }

    @Test func thePDFPaperReachesTheBleed() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var b = try await book()
        b.setLook(.night)
        try await writePDF(b.pages, to: url) { _, _ in solid(400, 300, red: 1) }
        // Drawn straight into sRGB: PDFKit's thumbnails shift dark colours a little.
        let page = try #require(CGPDFDocument(url as CFURL)?.page(at: 2))
        var pixels = [UInt8](repeating: 0, count: 546 * 276 * 4)
        pixels.withUnsafeMutableBytes { raw in
            let c = CGContext(data: raw.baseAddress, width: 546, height: 276, bitsPerComponent: 8, bytesPerRow: 546 * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.scaleBy(x: 546 / page.getBoxRect(.mediaBox).width, y: 276 / page.getBoxRect(.mediaBox).height)
            c.drawPDFPage(page)
        }
        for (x, y) in [(1, 1), (140, 140), (400, 140), (544, 274)] {  // the third page and the empty side next to it
            let red = Double(pixels[(y * 546 + x) * 4]) / 255
            #expect(abs(red - Look.night.paper.red) < 0.006)
        }
    }
}
