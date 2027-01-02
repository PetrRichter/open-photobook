import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Writes the pages as the printer wants them: double pages or single ones, each with the bleed the printer wants around it, sRGB photos at 300 dpi, fonts embedded.
/// Nothing in it is see-through: PDF 1.3, which CEWE asks for, does not have that.
/// Page 1 is a left page. At Saal it is printed on the inside of the front cover; elsewhere an empty right page comes before it.
/// `numbers` are the book's page numbers, when it has them. `image` gets a photo and the pixels its longer side needs. Any error stops the export; an existing file stays as it was.
public func writePDF(_ pages: [Page], to url: URL, format: PrintFormat = PrintFormat(.saal28), numbers: PageNumbers? = nil, progress: (Double) -> Void = { _ in },
                     image: @escaping (Photo, Int) async throws -> CGImage) async throws {
    guard format.knowsPage else { throw LayoutError(String(localized: "\(format.product.printer)’s sizes are missing.")) }
    try await write(leaves(of: pages, format, numbers: numbers, isProof: false, image: image), to: url, progress: progress)
}

/// The cover as one sheet: back, spine, front. The spine is as wide as a book of this many pages needs.
public func writeCover(_ cover: Cover, pages: Int, to url: URL, image: @escaping (Photo, Int) async throws -> CGImage) async throws {
    let format = cover.format
    if format.lacksSizes(pages: pages) { throw LayoutError(String(localized: "\(format.product.printer)’s sizes for this many pages are missing.")) }
    try await write([leaf(of: cover, pages: pages, image: image)], to: url)
}

/// A proof: one small file to look at on a screen and to send, never to print. The front of the cover, all double pages as they lie open, whatever
/// the printer wants, and the back with the spine beside it. Everything is as the finished book shows it, without bleed; where a printer's sizes are missing, as large as its book is called.
public func writeProof(_ year: YearBook, to url: URL, progress: (Double) -> Void = { _ in }, image: @escaping (Photo, Int) async throws -> CGImage) async throws {
    let pages = year.pages
    func side(_ side: Cover.Side) -> Leaf { leaf(of: year.cover, pages: pages.count, proof: side, image: image) }
    try await write([side(.front)] + leaves(of: pages, year.cover.format, numbers: year.pageNumbers, isProof: true, image: image) + [side(.back)], to: url, progress: progress)
}

/// A page of a file, and what draws on it.
private typealias Leaf = (sheet: Sheet, draw: (CGContext) async throws -> Void)

/// The book's pages: double ones or single ones, as the printer takes them; in a proof always double ones.
private func leaves(of pages: [Page], _ format: PrintFormat, numbers: PageNumbers?, isProof: Bool, image: @escaping (Photo, Int) async throws -> CGImage) -> [Leaf] {
    let product = format.product, hasSpreads = product.hasSpreads || isProof
    let shown = shownPages(pages), pages = hasSpreads ? shown : [Page(id: UUID(), like: pages.first)] + shown + [Page(id: UUID(), like: pages.last)]
    let sides = hasSpreads ? 2 : 1, bleed = product.bleed / format.scale, tall = format.pageHeight ?? PageSize.trim, height = tall + 2 * bleed
    /// How much of the sheet belongs to one page.
    let part = hasSpreads || !product.bleedsAtFold ? bleed + PageSize.trim : PageSize.trim + 2 * bleed
    return (0..<(pages.count + sides - 1) / sides).map { i -> Leaf in
        // Sheet 0 of single pages is a right page: without bleed at the fold its finished paper begins at once.
        let start = hasSpreads || product.bleedsAtFold || !i.isMultiple(of: 2) ? bleed : 0
        let trim = Slot(x: start, y: bleed, width: Double(sides) * PageSize.trim, height: tall)
        let sheet = Sheet(width: Double(sides) * part, height: height, trim: trim, scale: format.scale, image: image, proof: isProof ? trim : nil)
        return (sheet, { pdf in
            for side in 0..<sides {
                let x = Double(side) * part, at = i * sides + side
                // One across both pages is drawn once, with the left one. On single pages each has its half, which goes on into the bleed at the fold if there is one.
                let isWhole = sides == 2 && at < pages.count && pages[at].isAcross, isDrawn = isWhole && side == 1
                let area = isWhole && side == 0 ? Slot(x: 0, y: 0, width: sheet.width, height: height) : Slot(x: x, y: 0, width: part, height: height)
                // A borderless photo ends at the fold, it does not run onto the page next to it.
                pdf.saveGState()
                defer { pdf.restoreGState() }
                pdf.clip(to: sheet.rect(area))
                let look = pages[min(at, pages.count - 1)].appearance
                /// For print the shadows of notes are mixed with whatever they lie on, so that nothing is see-through: with this page's and, under one across, the other's.
                func lying(on at: Int, _ left: Double) -> [Note.Drawn] { pages.indices.contains(at) ? (pages[at].notes ?? []).map { pages[at].drawn($0).moved(x: left, y: bleed) } : [] }
                let notes: [Note.Drawn] = isProof ? [] : lying(on: at, side == 0 ? start : part) + (isWhole && side == 0 ? lying(on: at + 1, part) : [])
                func paper(_ slot: Slot) {
                    sheet.fill(look.paper, slot, pdf)
                    let near = notes.filter { $0.reach.touches(slot) }
                    if near.isEmpty { return }
                    pdf.saveGState(); defer { pdf.restoreGState() }
                    pdf.clip(to: sheet.rect(slot))
                    Note.Drawn.shade(near, on: look.paper, origin: sheet.shown, height: sheet.shown.height, pdf)
                }
                if !isDrawn { paper(area) }
                guard at < pages.count else { continue }
                let page = pages[at], left = side == 0 ? start : part
                // Where single pages are written, an empty one comes first; the numbers count the book's own pages.
                let words = page.words(with: numbers?[at - (hasSpreads ? 0 : product.emptyPages / 2)])
                func moved(_ s: Slot) -> Slot { Slot(x: s.x + left, y: s.y + bleed, width: s.width, height: s.height) }
                for (i, placed) in page.placed.enumerated() where !isDrawn {
                    if page.edge(of: i) > 0 { paper(moved(placed.slot.grown(page.edge(of: i)))) }
                    try await sheet.draw(placed.photo, focus: placed.shown, in: moved(placed.slot.reaching(bleed, of: page.ground)), under: notes, pdf)
                }
                for word in words {
                    switch word {
                    case .paper(let slot): paper(moved(slot))
                    case .text(let string, let font, let size, let slot, _): sheet.draw(string, font: font, size: size, ink: look.ink, in: moved(slot), pdf)
                    case .note(let note):
                        let upper: [Note.Drawn]? = isProof ? nil : Array(notes.drop { $0.id != note.id }.dropFirst())
                        note.moved(x: left, y: bleed).draw(origin: sheet.shown, height: sheet.shown.height, under: upper, pdf)
                    case .photo, .line: break
                    }
                }
            }
        })
    }
}

/// The whole cover, or in a `proof` one side of it. The spine is shown with the back, as they lie beside each other in the file: alone it would be a strip nobody can read.
private func leaf(of cover: Cover, pages: Int, proof side: Cover.Side? = nil, image: @escaping (Photo, Int) async throws -> CGImage) -> Leaf {
    let size = CoverSheet(pages: pages, cover.format), back = size.trimmedBack
    let shown = side.map { $0 == .front ? size.trimmedFront : Slot(x: back.x, y: back.y, width: back.width + size.spine, height: back.height) }
    // Without the printer's sizes the cover is drawn like Saal's, and is as much larger as the pages are.
    let sheet = Sheet(width: size.width, height: size.height, trim: size.trimmed, scale: side == nil ? size.scale : cover.format.scale, image: image, proof: shown)
    return (sheet, { pdf in
        for item in cover.items(on: size) {
            switch item {
            case .paper(let slot): sheet.fill(cover.look.paper, slot, pdf)
            case .line(let slot, let ink): sheet.fill(ink ?? cover.look.ink, slot, pdf)
            case .photo(let placed): if placed.slot.touches(sheet.shown) { try await sheet.draw(placed.photo, focus: placed.shown, in: placed.slot, pdf) }
            case .text(let string, let font, let points, let slot, let turned):
                if slot.touches(sheet.shown) { sheet.draw(string, font: font, size: points, ink: cover.look.ink, in: slot, turned: turned, pdf) }
            case .note: break
            }
        }
    })
}

private extension Slot {
    /// Borderless photos end `PageSize.bleed` beyond the page. Printed larger or smaller that is not the printer's bleed, so they end where that does.
    func reaching(_ bleed: Double, of paper: Slot) -> Slot {
        if bleed == PageSize.bleed { return self }
        func end(_ edge: Double, _ from: Double, _ to: Double) -> Double { edge < from + 0.001 - PageSize.bleed ? from - bleed : edge > to + PageSize.bleed - 0.001 ? to + bleed : edge }
        let left = end(x, paper.x, paper.x + paper.width), top = end(y, 0, paper.height)
        return Slot(x: left, y: top, width: end(x + width, paper.x, paper.x + paper.width) - left, height: end(y + height, 0, paper.height) - top)
    }
}

private func write(_ leaves: [Leaf], to url: URL, progress: (Double) -> Void = { _ in }) async throws {
    let draft = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: draft) }
    var first = leaves.first.map { $0.sheet.rect($0.sheet.shown) } ?? .zero  // each page says its own
    guard let pdf = CGContext(draft as CFURL, mediaBox: &first, nil) else { throw LayoutError(String(localized: "Could not create the PDF.")) }
    for (i, (sheet, draw)) in leaves.enumerated() {
        try Task.checkCancellation()
        let real = CGAffineTransform(scaleX: sheet.scale, y: sheet.scale)
        func box(_ slot: Slot) -> NSData {
            var box = sheet.rect(slot).applying(real)
            return NSData(bytes: &box, length: MemoryLayout<CGRect>.size)
        }
        var boxes = [kCGPDFContextMediaBox: box(sheet.shown)]
        if sheet.proof == nil {
            boxes[kCGPDFContextTrimBox] = box(sheet.trim)
            boxes[kCGPDFContextBleedBox] = box(sheet.shown)
        }
        pdf.beginPDFPage(boxes as CFDictionary)
        pdf.concatenate(real)
        try await draw(pdf)
        pdf.endPDFPage()
        progress(Double(i + 1) / Double(leaves.count))
    }
    pdf.closePDF()
    try Task.checkCancellation()
    // CoreGraphics says nothing when the disk is full.
    guard isWhole(draft, sheets: leaves.count) else { throw LayoutError(String(localized: "The file could not be written completely. Is the disk full?")) }
    try putInPlace([(draft, url)])
}

/// Whether a PDF was written to its end, with all its sheets.
func isWhole(_ url: URL, sheets: Int) -> Bool {
    guard let file = try? FileHandle(forReadingFrom: url), let size = try? file.seekToEnd() else { return false }
    defer { try? file.close() }
    // A reader may mend a file without its end, so the end itself is looked for as well.
    guard (try? file.seek(toOffset: size > 1024 ? size - 1024 : 0)) != nil, let end = try? file.readToEnd(), String(decoding: end, as: UTF8.self).contains("%%EOF") else { return false }
    guard let pdf = CGPDFDocument(url as CFURL) else { return false }
    return pdf.numberOfPages == sheets && pdf.page(at: sheets) != nil
}

/// Moves finished files to where they were wanted, in place of those that are there. All are brought to the other disk first, where it is another one: what can go wrong
/// there goes wrong before any old file is touched, so new and old ones do not come to lie side by side.
public func putInPlace(_ drafts: [(file: URL, goal: URL)]) throws {
    let manager = FileManager.default
    var folders: [URL] = [], ready: [(file: URL, goal: URL)] = []
    defer { for folder in folders { try? manager.removeItem(at: folder) } }
    for draft in drafts {
        // `replaceItemAt` only works inside one disk. macOS says where on that one something may wait, also in the sandbox.
        guard let folder = try? manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: draft.goal, create: true) else { ready.append(draft); continue }
        folders.append(folder)
        let near = folder.appending(path: draft.goal.lastPathComponent)
        try manager.moveItem(at: draft.file, to: near)
        ready.append((near, draft.goal))
    }
    for (file, goal) in ready {
        if manager.fileExists(atPath: goal.path) { _ = try manager.replaceItemAt(goal, withItemAt: file) } else { try manager.moveItem(at: file, to: goal) }
    }
}

/// One sheet of paper. Slots count in mm from its top left, PDFs in points from the bottom left of what is `shown`. Printed it is `scale` times as large.
private struct Sheet {
    let width, height: Double
    /// The finished paper.
    let trim: Slot
    let scale: Double
    let image: (Photo, Int) async throws -> CGImage
    /// The part of the sheet that a proof shows; nil in a file for the printer, who gets all of it.
    let proof: Slot?

    var shown: Slot { proof ?? Slot(x: 0, y: 0, width: width, height: height) }
    var dpi: Double { proof == nil ? 300 : 110 }
    var quality: Double { proof == nil ? 0.92 : 0.7 }

    func rect(_ s: Slot) -> CGRect {
        let k = 72 / 25.4
        return CGRect(x: (s.x - shown.x) * k, y: (shown.height - s.y + shown.y - s.height) * k, width: s.width * k, height: s.height * k)
    }

    func fill(_ colour: Look.Ink, _ slot: Slot, _ pdf: CGContext) {
        pdf.setFillColor(CGColor(srgbRed: colour.red, green: colour.green, blue: colour.blue, alpha: 1))
        pdf.fill(rect(slot))
    }

    /// The shadows of `notes` go into the photo's own pixels.
    func draw(_ photo: Photo, focus: Focus?, in slot: Slot, under notes: [Note.Drawn] = [], _ pdf: CGContext) async throws {
        func needed(_ aspect: Double) -> Int {
            let whole = slot.covered(byAspect: aspect, focus: focus)
            return Int((max(whole.width, whole.height) / 25.4 * dpi * scale).rounded(.up))
        }
        let near = notes.filter { $0.kind != .plain && $0.reach.touches(slot) }
        let shade: (CGContext) -> Void = { c in
            let whole = rect(slot.covered(byAspect: Double(c.width) / Double(c.height), focus: focus))
            c.scaleBy(x: Double(c.width) / whole.width, y: Double(c.height) / whole.height); c.translateBy(x: -whole.minX, y: -whole.minY)
            for note in near { note.shadow(origin: shown, height: shown.height, c) }
        }
        var found = try await image(photo, needed(photo.aspect))
        // Turned since the page was made, it needs more pixels to fill the same place.
        let pixels = needed(photo.aspect(in: found.width, found.height))
        if pixels > needed(photo.aspect) { found = try await image(photo, pixels) }
        let picture = try printReady(found, longSide: pixels, quality: quality, over: near.isEmpty ? nil : shade)
        pdf.saveGState()
        pdf.clip(to: rect(slot))
        // The picture's own shape counts: it may have been cropped in Apple Photos since the page was made.
        pdf.draw(picture, in: rect(slot.covered(byAspect: Double(picture.width) / Double(picture.height), focus: focus)))
        pdf.restoreGState()
    }

    func draw(_ string: String, font: Lettering, size: Double, ink: Look.Ink, in slot: Slot, turned: Bool = false, _ pdf: CGContext) {
        PageText.draw(string, font: font, size: size, ink: ink, in: rect(slot), turned: turned, isPrint: proof == nil, pdf)
    }
}

extension PageText {
    /// Draws text into a box in points, measured from the bottom left. The PDF and the screen both use this, so lines break in the same
    /// places. `turned` text runs from top to bottom. In a file for the printer (`isPrint`) emoji are drawn without anything see-through.
    public static func draw(_ string: String, font: Lettering, size: Double, ink: Look.Ink, in box: CGRect, turned: Bool = false, isPrint: Bool = false, _ context: CGContext) {
        if string.isEmpty { return }
        var box = box
        context.saveGState()
        if turned {
            context.translateBy(x: box.midX, y: box.midY)
            context.rotate(by: -.pi / 2)
            box = CGRect(x: -box.height / 2, y: -box.width / 2, width: box.height, height: box.width)
        }
        let setter = CTFramesetterCreateWithAttributedString(attributed(string, font: font, size: size, ink: ink))
        let frame = CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: box, transform: nil), nil), lines = CTFrameGetLines(frame) as? [CTLine] ?? []
        if isPrint, lines.contains(where: { runs($0).contains(where: hasPictures) }) {
            var origins = Array(repeating: CGPoint.zero, count: lines.count)
            CTFrameGetLineOrigins(frame, CFRange(), &origins)
            context.textMatrix = .identity
            for (line, origin) in zip(lines, origins) {
                let start = CGPoint(x: box.minX + origin.x, y: box.minY + origin.y)
                for run in runs(line) {
                    if hasPictures(run), drawOpaque(run, at: start, context) { continue }
                    context.textPosition = start
                    CTRunDraw(run, context, CFRange())
                }
            }
        } else {
            CTFrameDraw(frame, context)
        }
        context.restoreGState()
    }

    private static func runs(_ line: CTLine) -> [CTRun] { CTLineGetGlyphRuns(line) as? [CTRun] ?? [] }
    /// Letters of a font like Apple Color Emoji. CoreText writes them into a PDF as invisible letters (alpha 0) and pictures with soft edges, which takes PDF 1.4.
    private static func hasPictures(_ run: CTRun) -> Bool {
        guard let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] else { return false }
        return CTFontGetSymbolicTraits(font as! CTFont).contains(.traitColorGlyphs)
    }

    /// Emoji as one picture in full colours, cut out along their edge. So it does not matter what they lie on: paper, a note or a photo.
    /// The cut follows dots so small (576 to an inch, times the scale of the book) that it looks as sharp as the letters. False if there is no memory for it.
    private static func drawOpaque(_ run: CTRun, at start: CGPoint, _ context: CGContext) -> Bool {
        var up: CGFloat = 0, down: CGFloat = 0, first = CGPoint.zero
        let width = CGFloat(CTRunGetTypographicBounds(run, CFRange(), &up, &down, nil)), dots: CGFloat = 8
        if CTRunGetGlyphCount(run) == 0 { return true }
        CTRunGetPositions(run, CFRange(location: 0, length: 1), &first)
        // With room around it, for pictures that are larger than their letter says.
        let room: CGFloat = (up + down) / 4, wide: CGFloat = width + 2 * room, high: CGFloat = up + down + 2 * room
        let w = Int((wide * dots).rounded(.up)), h = Int((high * dots).rounded(.up))
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return false }
        let left: CGFloat = first.x - room, top: CGFloat = first.y + up + room, bottom: CGFloat = top - CGFloat(h) / dots
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .high
            c.scaleBy(x: dots, y: dots); c.translateBy(x: -left, y: -bottom)
            c.textMatrix = .identity; c.textPosition = .zero
            CTRunDraw(run, c, CFRange())
            return true
        }
        guard isDrawn else { return false }
        let parts = makeOpaque(&pixels, width: w)
        if parts.isEmpty { return true }
        guard let data = CGDataProvider(data: Data(pixels) as CFData),
              let picture = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                    provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return false }
        context.saveGState(); defer { context.restoreGState() }
        context.translateBy(x: start.x, y: start.y)
        let cut = parts.map { part -> CGRect in
            let x: CGFloat = left + CGFloat(part.columns.lowerBound) / dots, y: CGFloat = top - CGFloat(part.row + 1) / dots
            return CGRect(x: x, y: y, width: CGFloat(part.columns.count) / dots, height: 1 / dots)
        }
        context.clip(to: cut)
        context.draw(picture, in: CGRect(x: left, y: bottom, width: CGFloat(w) / dots, height: CGFloat(h) / dots))
        return true
    }

    /// Gives every pixel (red, green, blue, alpha; already multiplied) a full colour, and says which ones belong to the picture: those that were at least half there.
    /// The others get the colour of one nearby, or a printer that makes the picture smaller would mix black into its edge.
    static func makeOpaque(_ pixels: inout [UInt8], width: Int) -> [(row: Int, columns: Range<Int>)] {
        let height = pixels.count / 4 / width
        var parts: [(row: Int, columns: Range<Int>)] = [], rows: [Int] = []
        for row in 0..<height {
            let line = row * width * 4
            var found: [Range<Int>] = [], x = 0
            while x < width {
                let from = x
                while x < width, pixels[line + x * 4 + 3] >= 128 {
                    let at = line + x * 4, alpha = Int(pixels[at + 3])
                    for i in at..<at + 3 {
                        let full: Int = (Int(pixels[i]) * 255 + alpha / 2) / alpha
                        pixels[i] = UInt8(min(255, full))
                    }
                    x += 1
                }
                if x > from { found.append(from..<x) } else { x += 1 }
            }
            if found.isEmpty { continue }
            func fill(_ gap: Range<Int>, like x: Int) {
                for to in gap { for i in 0..<3 { pixels[line + to * 4 + i] = pixels[line + x * 4 + i] } }
            }
            for (i, part) in found.enumerated() {
                let before = i == 0 ? 0 : (found[i - 1].upperBound + part.lowerBound) / 2
                let after = i == found.count - 1 ? width : (part.upperBound + found[i + 1].lowerBound) / 2
                fill(before..<part.lowerBound, like: part.lowerBound); fill(part.upperBound..<after, like: part.upperBound - 1)
                parts.append((row, part))
            }
            rows.append(row)
        }
        for row in 0..<height {
            guard let near = rows.min(by: { abs($0 - row) < abs($1 - row) }), near != row else { continue }
            let to = row * width * 4, from = near * width * 4
            for i in 0..<width * 4 { pixels[to + i] = pixels[from + i] }
        }
        for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
        return parts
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
            // Where it lies on another photo there is paper behind it. Under a photo with an edge of paper it goes on with that edge, as low as the edges of the photos beside it.
            if template != nil, self.placed.indices.contains(where: { $0 != i && self.placed[$0].slot.touches(area) }) {
                let edge = edge(of: i), foot = placed.slot.y + placed.slot.height
                words.append(.paper(edge > 0 ? Slot(x: placed.slot.x - edge, y: foot, width: placed.slot.width + 2 * edge, height: area.y + area.height + edge - foot) : area.grown(1.5)))
            }
            words.append(.text(caption, font: captionLettering, size: captionPoints, area, turned: false))
        }
        let notes: [Cover.Item] = (self.notes ?? []).map { .note(drawn($0)) }
        if let number = number.flatMap({ item($0, among: words + notes) }) { words.append(number) }
        return words + notes
    }
}

/// Printers want sRGB, iPhones shoot Display P3. JPEG keeps the file at a size that can be uploaded.
/// `over` draws on the photo, which then gets at least half of the wanted pixels, or a shadow on a small one would be coarse.
private func printReady(_ image: CGImage, longSide: Int, quality: Double, over: ((CGContext) -> Void)? = nil) throws -> CGImage {
    let wanted = Double(longSide) / Double(max(image.width, image.height)), scale = over == nil ? min(1, wanted) : min(max(1, wanted / 2), wanted)
    let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
    let data = NSMutableData()
    guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw LayoutError(String(localized: "A photo could not be prepared for printing.")) }
    // What is clear in a picture, as around a logo, becomes white: there is no clear in print, and nothing drawn there is black.
    c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.interpolationQuality = .high
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    over?(c)
    guard let converted = c.makeImage(),
          let out = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw LayoutError(String(localized: "A photo could not be prepared for printing.")) }
    CGImageDestinationAddImage(out, converted, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(out), let source = CGImageSourceCreateWithData(data, nil),
          let jpeg = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw LayoutError(String(localized: "A photo could not be prepared for printing.")) }
    return jpeg
}
