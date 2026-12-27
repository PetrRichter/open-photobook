import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import BookCore

@Suite struct Templates {
    @Test(arguments: 1...20)
    func everyTemplateHasOneCellPerPhotoAndFillsItsArea(count: Int) {
        let all = LayoutTemplate.all(for: count)
        #expect(all.count >= (count == 1 ? 1 : 2))
        #expect(Set(all.map(\.id)).count == all.count, "ids are unique")
        for template in all {
            let area = Slot(x: 10, y: 20, width: 200, height: 150)
            let slots = template.slots(in: area, gap: 4)
            #expect(slots.count == count)
            #expect(slots.allSatisfy { $0.width > 8 && $0.height > 8 })
            #expect(abs(slots.map(\.x).min()! - 10) < 0.001 && abs(slots.map { $0.x + $0.width }.max()! - 210) < 0.001)
            #expect(abs(slots.map(\.y).min()! - 20) < 0.001 && abs(slots.map { $0.y + $0.height }.max()! - 170) < 0.001)
            for i in slots.indices { for j in slots.indices where i < j {
                let a = slots[i], b = slots[j]
                #expect(a.x + a.width <= b.x + 0.001 || b.x + b.width <= a.x + 0.001 || a.y + a.height <= b.y + 0.001 || b.y + b.height <= a.y + 0.001)
            } }
        }
    }

    @Test func fourPhotosOfferARealChoice() { #expect(LayoutTemplate.all(for: 4).count >= 6) }

    func page(_ n: Int) -> Page { Page(photos: (0..<n).map { photo("p\($0)") }) }

    @Test func aChosenTemplateIsUsedAndSurvivesASwap() async throws {
        let template = LayoutTemplate.all(for: 3)[1]
        var p = page(3)
        p.template = template.id
        p = try await p.laidOut(by: RowLayouter())
        #expect(p.placed.map(\.slot) == template.slots(in: p.photoArea, gap: PageSize.gap))
        #expect(!p.needsLayout, "photos are cropped to the cells, so other shapes are fine")
    }

    @Test func anotherNumberOfPhotosGoesBackToAutomatic() async throws {
        var p = page(3)
        p.template = LayoutTemplate.all(for: 3)[1].id
        p.placed.removeLast()
        p = try await p.laidOut(by: RowLayouter())
        #expect(p.template == nil)
        #expect(p.placed[0].slot.width == p.photoArea.width / 2)
    }

    @Test func bordersChangeThePhotoArea() {
        var p = page(2)
        p.border = .none
        #expect(p.photoArea == Slot(x: -3, y: -3, width: 276, height: 276), "borderless photos run into the bleed")
        p.border = .thin
        #expect(p.photoArea == Slot(x: 10, y: 10, width: 250, height: 250))
        p.border = .wide
        #expect(p.photoArea == Slot(x: 35, y: 35, width: 200, height: 200))
        p.border = .none
        p.title = "Sisikon"
        #expect(p.photoArea.y > 10 && p.photoArea.y + p.photoArea.height == 273)
    }

    @Test func choosingALayoutIsOneEdit() {
        var b = MonthBook(year: 2025, month: 7)
        b.pages = [page(3)]
        let id = b.pages[0].id
        #expect(b.setLayout(id, template: "x", border: .wide) == [id])
        #expect(b.pages[0].border == .wide)
        #expect(b.setLayout(id, template: "x", border: .wide).isEmpty)
    }

    /// A wide photo in a square cell: cropped at the sides, not squeezed, and nothing outside the cell.
    @Test func thePDFCropsInsteadOfSqueezing() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var p = Page(photos: [photo("wide", w: 3000, h: 1000)])
        p.placed[0].slot = Slot(x: 50, y: 50, width: 100, height: 100)
        p.template = "any"
        var b = MonthBook(year: 2025, month: 7)
        b.pages = [p]
        var asked = 0
        try await writePDF(b.pages, to: url) { _, pixels in
            asked = pixels
            let c = CGContext(data: nil, width: 300, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            for (x, color) in [CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1), CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),
                               CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)].enumerated() {
                c.setFillColor(color); c.fill(CGRect(x: x * 100, y: 0, width: 100, height: 100))
            }
            return c.makeImage()!
        }
        #expect(asked >= 3543, "300 dpi counts for the whole 300 mm wide photo, not only the visible part")
        let image = try #require(PDFDocument(url: url)?.page(at: 0)?.thumbnail(of: CGSize(width: 1092, height: 552), for: .mediaBox))
        let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let scale = Double(bitmap.pixelsWide) / 546
        func color(_ x: Double, _ y: Double) -> NSColor { bitmap.colorAt(x: Int((x + 3) * scale), y: Int((y + 3) * scale))!.usingColorSpace(.sRGB)! }
        for x in [55.0, 100, 145] { #expect(color(x, 100).redComponent > 0.8 && color(x, 100).blueComponent < 0.3) }
        #expect(color(45, 100).greenComponent > 0.9 && color(155, 100).greenComponent > 0.9, "white outside the cell")
    }
}
