import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Writes the pages as the printer wants them: double pages or single ones, each with bleed around it, sRGB photos at 300 dpi, fonts embedded.
/// Page 1 is a left page. At Saal it is printed on the inside of the front cover; elsewhere an empty right page comes before it.
/// `numbers` are the book's page numbers, when it has them. `image` gets a photo and the pixels its longer side needs. Any error stops the export; an existing file stays as it was.
public func writePDF(_ pages: [Page], to url: URL, format: PrintFormat = PrintFormat(.saal28), numbers: PageNumbers? = nil, progress: (Double) -> Void = { _ in },
                     image: @escaping (Photo, Int) async throws -> CGImage) async throws {
    let product = format.product
    guard product.side != nil || format.sizes != nil else { throw LayoutError(String(localized: "\(product.printer)’s sizes are missing.")) }
    let pages = product.hasSpreads ? pages : [Page(id: UUID(), like: pages.first)] + pages + [Page(id: UUID(), like: pages.last)]
    let sides = product.hasSpreads ? 2 : 1, bleed = product.bleed / format.scale, tall = format.pageHeight ?? PageSize.trim, height = tall + 2 * bleed
    /// How much of the sheet belongs to one page.
    let part = product.hasSpreads ? bleed + PageSize.trim : PageSize.trim + 2 * bleed
    let sheet = Sheet(width: Double(sides) * part, height: height, bleedX: bleed, bleedY: bleed, scale: format.scale, image: image)
    try await write(to: url, sheet, count: (pages.count + sides - 1) / sides, progress: progress) { pdf, i in
        for side in 0..<sides {
            let x = Double(side) * part, at = i * sides + side
            // A borderless photo ends at the fold, it does not run onto the page next to it.
            pdf.saveGState()
            defer { pdf.restoreGState() }
            pdf.clip(to: sheet.rect(Slot(x: x, y: 0, width: part, height: height)))
            let look = pages[min(at, pages.count - 1)].appearance
            sheet.fill(look.paper, Slot(x: x, y: 0, width: part, height: height), pdf)
            guard at < pages.count else { continue }
            let page = pages[at], left = side == 0 ? bleed : part
            func moved(_ s: Slot) -> Slot { Slot(x: s.x + left, y: s.y + bleed, width: s.width, height: s.height) }
            for (i, placed) in page.placed.enumerated() {
                if page.edge(of: i) > 0 { sheet.fill(look.paper, moved(placed.slot.grown(page.edge(of: i))), pdf) }
                try await sheet.draw(placed.photo, focus: placed.shown, in: moved(placed.slot.reaching(bleed, tall)), pdf)
            }
            for word in page.words(with: numbers?[at - product.emptyPages / 2]) {
                switch word {
                case .paper(let slot): sheet.fill(look.paper, moved(slot), pdf)
                case .text(let string, let font, let size, let slot, _): sheet.draw(string, font: font, size: size, ink: look.ink, in: moved(slot), pdf)
                case .note(let note): note.moved(x: left, y: bleed).draw(origin: .none, height: height, pdf)
                case .photo: break
                }
            }
        }
    }
}

/// The cover as one sheet: back, spine, front. The spine is as wide as a book of this many pages needs.
public func writeCover(_ cover: Cover, pages: Int, to url: URL, image: @escaping (Photo, Int) async throws -> CGImage) async throws {
    let format = cover.format, size = CoverSheet(pages: pages, format)
    if format.lacksSizes(pages: pages) { throw LayoutError(String(localized: "\(format.product.printer)’s sizes for this many pages are missing.")) }
    let sheet = Sheet(width: size.width, height: size.height, bleedX: size.bleedX, bleedY: size.bleedY, scale: size.scale, image: image)
    try await write(to: url, sheet, count: 1) { pdf, _ in
        for item in cover.items(on: size) {
            switch item {
            case .paper(let slot): sheet.fill(cover.look.paper, slot, pdf)
            case .photo(let placed): try await sheet.draw(placed.photo, focus: placed.shown, in: placed.slot, pdf)
            case .text(let string, let font, let points, let slot, let turned):
                sheet.draw(string, font: font, size: points, ink: cover.look.ink, in: slot, turned: turned, pdf)
            case .note: break
            }
        }
    }
}

private extension Slot {
    /// Borderless photos end `PageSize.bleed` beyond the page. Printed larger or smaller that is not the printer's bleed, so they end where that does.
    func reaching(_ bleed: Double, _ tall: Double) -> Slot {
        if bleed == PageSize.bleed { return self }
        func end(_ edge: Double, _ page: Double) -> Double { edge < 0.001 - PageSize.bleed ? -bleed : edge > page + PageSize.bleed - 0.001 ? page + bleed : edge }
        let left = end(x, PageSize.trim), top = end(y, tall)
        return Slot(x: left, y: top, width: end(x + width, PageSize.trim) - left, height: end(y + height, tall) - top)
    }
}

private func write(to url: URL, _ sheet: Sheet, count: Int, progress: (Double) -> Void = { _ in },
                   draw: (CGContext, Int) async throws -> Void) async throws {
    let draft = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: draft) }
    let real = CGAffineTransform(scaleX: sheet.scale, y: sheet.scale)
    var media = sheet.rect(Slot(x: 0, y: 0, width: sheet.width, height: sheet.height)).applying(real)
    var trim = sheet.rect(Slot(x: sheet.bleedX, y: sheet.bleedY, width: sheet.width - 2 * sheet.bleedX, height: sheet.height - 2 * sheet.bleedY)).applying(real)
    guard let pdf = CGContext(draft as CFURL, mediaBox: &media, nil) else { throw LayoutError(String(localized: "Could not create the PDF.")) }
    let info = [kCGPDFContextTrimBox: NSData(bytes: &trim, length: MemoryLayout<CGRect>.size),
                kCGPDFContextBleedBox: NSData(bytes: &media, length: MemoryLayout<CGRect>.size)] as CFDictionary
    for i in 0..<count {
        try Task.checkCancellation()
        pdf.beginPDFPage(info)
        pdf.concatenate(real)
        try await draw(pdf, i)
        pdf.endPDFPage()
        progress(Double(i + 1) / Double(count))
    }
    pdf.closePDF()
    try Task.checkCancellation()
    if FileManager.default.fileExists(atPath: url.path) {
        _ = try FileManager.default.replaceItemAt(url, withItemAt: draft)
    } else {
        try FileManager.default.moveItem(at: draft, to: url)
    }
}

/// One sheet of paper. Slots count in mm from its top left, PDFs in points from the bottom left. Printed it is `scale` times as large.
private struct Sheet {
    let width, height, bleedX, bleedY, scale: Double
    let image: (Photo, Int) async throws -> CGImage

    func rect(_ s: Slot) -> CGRect {
        let k = 72 / 25.4
        return CGRect(x: s.x * k, y: (height - s.y - s.height) * k, width: s.width * k, height: s.height * k)
    }

    func fill(_ colour: Look.Ink, _ slot: Slot, _ pdf: CGContext) {
        pdf.setFillColor(CGColor(srgbRed: colour.red, green: colour.green, blue: colour.blue, alpha: 1))
        pdf.fill(rect(slot))
    }

    func draw(_ photo: Photo, focus: Focus?, in slot: Slot, _ pdf: CGContext) async throws {
        let expected = slot.covered(byAspect: photo.aspect, focus: focus)
        let pixels = Int((max(expected.width, expected.height) / 25.4 * 300 * scale).rounded(.up))
        let picture = try printReady(try await image(photo, pixels), longSide: pixels)
        pdf.saveGState()
        pdf.clip(to: rect(slot))
        // The picture's own shape counts: it may have been cropped in Apple Photos since the page was made.
        pdf.draw(picture, in: rect(slot.covered(byAspect: Double(picture.width) / Double(picture.height), focus: focus)))
        pdf.restoreGState()
    }

    func draw(_ string: String, font: Lettering, size: Double, ink: Look.Ink, in slot: Slot, turned: Bool = false, _ pdf: CGContext) {
        PageText.draw(string, font: font, size: size, ink: ink, in: rect(slot), turned: turned, pdf)
    }
}

extension PageText {
    /// Draws text into a box in points, measured from the bottom left. The PDF and the screen both use this, so lines break in the same
    /// places. `turned` text runs from top to bottom.
    public static func draw(_ string: String, font: Lettering, size: Double, ink: Look.Ink, in box: CGRect, turned: Bool = false, _ context: CGContext) {
        if string.isEmpty { return }
        var box = box
        context.saveGState()
        if turned {
            context.translateBy(x: box.midX, y: box.midY)
            context.rotate(by: -.pi / 2)
            box = CGRect(x: -box.height / 2, y: -box.width / 2, width: box.height, height: box.width)
        }
        let setter = CTFramesetterCreateWithAttributedString(attributed(string, font: font, size: size, ink: ink))
        CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: box, transform: nil), nil), context)
        context.restoreGState()
    }
}

extension Page {
    /// Title, text, captions and notes with their places in mm, as the screen and the PDF draw them: over the photos.
    public var words: [Cover.Item] { words(with: nil) }
    /// The same with the number of the page, in a book that has them.
    public func words(with number: PageNumber?) -> [Cover.Item] {
        var words: [Cover.Item] = []
        if !title.isEmpty { words.append(.text(title, font: titleLettering, size: titlePoints, titleArea, turned: false)) }
        if !text.isEmpty { words.append(.text(text, font: appearance.text(textStyle), size: textPoints, textArea, turned: false)) }
        for (i, placed) in placed.enumerated() {
            guard let caption = placed.caption, let area = captionArea(i) else { continue }
            // Where it lies on another photo there is paper behind it.
            if template != nil, self.placed.indices.contains(where: { $0 != i && self.placed[$0].slot.touches(area) }) { words.append(.paper(area.grown(1.5))) }
            words.append(.text(caption, font: appearance.text(captionStyle), size: captionPoints, area, turned: false))
        }
        let notes: [Cover.Item] = (self.notes ?? []).map { .note(drawn($0)) }
        if let number = number.flatMap({ item($0, among: words + notes) }) { words.append(number) }
        return words + notes
    }
}

/// Printers want sRGB, iPhones shoot Display P3. JPEG keeps the file at a size that can be uploaded.
private func printReady(_ image: CGImage, longSide: Int) throws -> CGImage {
    let scale = min(1, Double(longSide) / Double(max(image.width, image.height)))
    let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
    let data = NSMutableData()
    guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw LayoutError(String(localized: "A photo could not be prepared for printing.")) }
    c.interpolationQuality = .high
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let converted = c.makeImage(),
          let out = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw LayoutError(String(localized: "A photo could not be prepared for printing.")) }
    CGImageDestinationAddImage(out, converted, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
    guard CGImageDestinationFinalize(out), let source = CGImageSourceCreateWithData(data, nil),
          let jpeg = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw LayoutError(String(localized: "A photo could not be prepared for printing.")) }
    return jpeg
}
