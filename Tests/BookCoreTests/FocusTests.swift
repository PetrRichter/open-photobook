import AppKit
import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import BookCore

/// Choosing which part of a cropped photo shows.
@Suite struct VisiblePart {
    let slot = Slot(x: 50, y: 50, width: 100, height: 100)

    @Test func focusMovesThePictureButNeverUncoversTheSlot() {
        #expect(slot.covered(byAspect: 3) == Slot(x: -50, y: 50, width: 300, height: 100), "the middle, when nothing was chosen")
        #expect(slot.covered(byAspect: 3, focus: Focus(x: 0, y: 0.5)).x == 50)
        #expect(slot.covered(byAspect: 3, focus: Focus(x: 1, y: 0.5)).x == -150)
        #expect(slot.covered(byAspect: 0.5, focus: Focus(x: 0.5, y: 0)).y == 50)
        #expect(Focus(x: -2, y: 7) == Focus(x: 0, y: 1))
    }

    func book() async throws -> MonthBook {
        var b = MonthBook(year: 2025, month: 7)
        var p = Page(photos: [photo("a"), photo("b"), photo("c")])
        p.template = LayoutTemplate.all(for: 3)[0].id
        b.pages = [try await p.laidOut(by: RowLayouter()), Page()]
        return b
    }

    @Test func theChoiceBelongsToThePhotoAndSurvivesSwapsAndNewLayouts() async throws {
        var b = try await book()
        b.setFocus("a", Focus(x: 0.1, y: 0.2))
        #expect(!b.pages[0].needsLayout)
        b.drop("a", on: .swap("c"))
        #expect(b.pages[0].placed.first { $0.id == "a" }?.focus == Focus(x: 0.1, y: 0.2))
        #expect(b.pages[0].placed.first { $0.id == "c" }?.focus == nil)
        b.pages[0].border = .wide
        let arranged = try await b.pages[0].laidOut(by: RowLayouter())
        b.setFocus("c", Focus(x: 1, y: 1))  // chosen while the page was being arranged
        b.pages[0].take(arranged)
        #expect(b.pages[0].placed.first { $0.id == "a" }?.focus == Focus(x: 0.1, y: 0.2))
        #expect(b.pages[0].placed.first { $0.id == "c" }?.focus == Focus(x: 1, y: 1))
        #expect(!b.pages[0].needsLayout)
        b.drop("a", on: .add(b.pages[1].id))
        #expect(b.pages[1].placed[0].focus == Focus(x: 0.1, y: 0.2), "also when it moves to another page")
    }

    @Test func booksSavedBeforeThisStillOpen() async throws {
        let data = try JSONEncoder().encode(try await book())
        #expect(!String(decoding: data, as: UTF8.self).contains("focus"))
        var b = try JSONDecoder().decode(MonthBook.self, from: data)
        b.setFocus("a", Focus(x: 0, y: 1))
        #expect(try JSONDecoder().decode(MonthBook.self, from: JSONEncoder().encode(b)) == b)
    }

    @Test func aChoiceCanBeTakenBackAndLeavesNothingInTheFile() async throws {
        let before = try await book()
        var b = before
        b.setFocus("a", Focus(x: 0, y: 1, zoom: 2))
        #expect(b != before)
        b.setFocus("a", nil)
        #expect(b == before)
        #expect(!String(decoding: try JSONEncoder().encode(b), as: UTF8.self).contains("focus"))
    }

    @Test(arguments: [(0.0, "red"), (0.5, "green"), (1.0, "blue")])
    func thePDFShowsTheChosenPart(x: Double, expected: String) async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var p = Page(photos: [photo("wide", w: 3000, h: 1000)])
        p.placed[0].slot = slot
        p.placed[0].focus = Focus(x: x, y: 0.5)
        var b = MonthBook(year: 2025, month: 7)
        b.pages = [p]
        try await writePDF(b.pages, to: url) { _, _ in
            let c = CGContext(data: nil, width: 300, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            for i in 0..<3 {
                c.setFillColor(CGColor(srgbRed: i == 0 ? 1 : 0, green: i == 1 ? 1 : 0, blue: i == 2 ? 1 : 0, alpha: 1))
                c.fill(CGRect(x: i * 100, y: 0, width: 100, height: 100))
            }
            return c.makeImage()!
        }
        let image = try #require(PDFDocument(url: url)?.page(at: 0)?.thumbnail(of: CGSize(width: 1092, height: 552), for: .mediaBox))
        let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let scale = Double(bitmap.pixelsWide) / 546
        for at in [60.0, 100, 140] {
            let c = bitmap.colorAt(x: Int((at + 3) * scale), y: Int(103 * scale))!.usingColorSpace(.sRGB)!
            let strongest = ["red": c.redComponent, "green": c.greenComponent, "blue": c.blueComponent].max { $0.value < $1.value }!.key
            #expect(strongest == expected)
        }
    }
}
