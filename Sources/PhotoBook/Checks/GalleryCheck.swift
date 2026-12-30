#if CHECKS
import AppKit
import BookCore

/// Run with ./check.sh Gallery before and after a change to `TreeLayouter`: automatic pages of 1 to 12 photos on sheets to look at, and all
/// their places in `gallery.txt`, to compare two runs with `diff`. Nothing in the window is touched.
@MainActor func galleryCheck(_ run: CheckRun) async {
    // An exported library has a photo in its trip and in the camera roll.
    var seen: Set<String> = []
    let photos = await run.model.library.photos(in: nil).sorted { ($0.date, $0.id) < ($1.date, $1.id) }.filter { seen.insert(($0.id as NSString).lastPathComponent).inserted }
    let real = GalleryPage.real(photos.map { ($0.width, $0.height) }), counts = Array(GalleryPage.counts), half = counts.count / 2
    var lines: [String] = [], pages: [Laid] = [], failed: [String] = [], areAllWritten = true
    for product in GalleryPage.products {
        // One sheet for each number of photos, then the real mixes with one number in each column.
        var sheets = counts.map { count in GalleryPage.Kind.allCases.map { kind in GalleryPage.mixes.map { GalleryPage(product, $0, kind, count: count) } } }
        for mix in real { for part in [counts.prefix(half), counts.suffix(half)] { sheets.append(GalleryPage.Kind.allCases.map { kind in part.map { GalleryPage(product, mix, kind, count: $0) } }) } }
        var number = 0
        for (i, sheet) in sheets.enumerated() {
            var rows: [[Laid?]] = []
            for row in sheet {
                var laid: [Laid?] = []
                for made in row {
                    guard let made else { laid.append(nil); continue }
                    number += 1
                    let name = "\(product.shape.rawValue) \(String(format: "%03d", number))"
                    if let page = try? await made.laidOut(by: TreeLayouter()) { laid.append(Laid(number: number, name: name, made: made, page: page)) } else { failed.append(name); laid.append(nil) }
                }
                rows.append(laid)
            }
            pages += rows.joined().compactMap { $0 }
            lines += rows.joined().compactMap { $0?.line }
            let file = "gallery-\(product.shape.rawValue)-\(String(format: "%02d", i + 1)).png"
            let title = "\(product.shape.rawValue.capitalized), \(product.name): " + (i < counts.count ? "\(counts[i]) photo\(counts[i] == 1 ? "" : "s")" : "shapes of the demo photos in their order")
            if let picture = draw(rows, title: title), (try? picture.write(to: run.folder.appending(path: file))) != nil { print("picture:", file) } else { areAllWritten = false }
        }
    }
    do { try (lines.joined(separator: "\n") + "\n").write(to: run.folder.appending(path: "gallery.txt"), atomically: true, encoding: .utf8) } catch { areAllWritten = false }

    func none(_ what: String, _ isWrong: (Laid) -> Bool) {
        let wrong = pages.filter(isWrong).map(\.name)
        if !wrong.isEmpty { print("\(what), but:", wrong.joined(separator: ", ")) }
        run.expect(what, wrong.isEmpty)
    }
    if !failed.isEmpty { print("no layout:", failed.joined(separator: ", ")) }
    run.expect("every page got a layout", failed.isEmpty && !pages.isEmpty)
    none("every layout fits its page") { $0.page.needsLayout }
    none("no photo is outside the paper") { !$0.page.isInsidePaper }
    none("no photo overlaps another") { $0.page.hasOverlaps }
    none("no photo is tiny") { $0.page.hasTinyPhotos }
    let plain = Dictionary(uniqueKeysWithValues: pages.filter { $0.made.kind == .plain }.map { ($0.photos, $0.page) })
    none("no favourite is smaller than without the mark") { laid in
        guard let favourite = laid.made.favourite, let plain = plain[laid.photos] else { return false }
        return laid.page.sizes[favourite] < plain.sizes[favourite] * 0.999
    }
    none("no page is much emptier for its favourite") { laid in laid.made.favourite != nil && laid.page.covered < (plain[laid.photos]?.covered ?? 0) * 0.899 }
    none("among photos of one shape a favourite is never the smallest") { $0.made.isAlike && $0.isFavouriteSmallest }
    // Among others it can be, where a larger place would make a worse page. Fewer of these is better, but look at the pages.
    let small = pages.filter(\.isFavouriteSmallest)
    print("a favourite is the smallest photo on \(small.count) of \(pages.filter { $0.made.favourite != nil }.count) pages:", small.map(\.name).joined(separator: ", "))
    run.expect("all sheets and gallery.txt are written", areAllWritten)
}

private struct Laid {
    /// The same on the sheet and in `gallery.txt`.
    let number: Int, name: String
    let made: GalleryPage, page: Page
    /// The same for the page without the mark.
    var photos: String { "\(made.product.id) \(made.mix) \(made.count)" }
    var isFavouriteSmallest: Bool { made.favourite.map(page.isSmallest) ?? false }

    /// Everything in mm on the app's page, which is 270 wide.
    var line: String {
        func mm(_ value: Double) -> String { String(format: "%.1f", value) }
        let slots = page.placed.map { "\(mm($0.slot.x)),\(mm($0.slot.y)),\(mm($0.slot.width)),\(mm($0.slot.height))" }
        return "\(name) | \(made.count) | \(made.mix) | \(made.kind.rawValue) | covered \(String(format: "%.3f", page.covered)) | largest to smallest \(String(format: "%.2f", page.unevenness)) | shortest side \(mm(page.shortestSide))"
            + (isFavouriteSmallest ? " | favourite is smallest" : "") + " | " + slots.joined(separator: " ")
    }
}

/// A sheet as a PNG file, 1600 pixels wide. The photos have the colour of their shape, a dot marks the first and a star the favourite.
@MainActor private func draw(_ rows: [[Laid?]], title: String) -> Data? {
    let width = 1600.0, edge = 40.0, gap = 24.0, head = 70.0, foot = 40.0, columns = Double(rows.map(\.count).max() ?? 1)
    let side = (width - 2 * edge - gap * (columns - 1)) / columns, scale = side / PageSize.trim
    let high = (rows.joined().compactMap { $0?.page.tall }.max() ?? PageSize.trim) * scale, height = (head + Double(rows.count) * (high + foot + gap) + edge / 2).rounded(.up)
    guard let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    // From the top left, like the pages.
    context.translateBy(x: 0, y: height); context.scaleBy(x: 1, y: -1)
    let before = NSGraphicsContext.current
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    defer { NSGraphicsContext.current = before }

    func grey(_ white: Double) -> CGColor { CGColor(srgbRed: white, green: white, blue: white, alpha: 1) }
    func fill(_ rect: CGRect, _ colour: CGColor) { context.setFillColor(colour); context.fill(rect) }
    func write(_ text: String, _ at: CGPoint, _ size: Double, _ weight: NSFont.Weight = .regular, _ white: Double = 0.3, isCentred: Bool = false) {
        let text = NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight), .foregroundColor: NSColor(srgbRed: white, green: white, blue: white, alpha: 1)])
        let room = text.size()
        text.draw(at: isCentred ? CGPoint(x: at.x - room.width / 2, y: at.y - room.height / 2) : at)
    }

    fill(CGRect(x: 0, y: 0, width: width, height: height), grey(0.88))
    write(title, CGPoint(x: edge, y: 20), 20, .semibold, 0.15)
    var x = width - edge - 5 * 120
    for shape in PhotoShape.allCases { fill(CGRect(x: x, y: 27, width: 14, height: 14), shape.colour); write(shape.rawValue, CGPoint(x: x + 20, y: 26), 12); x += 120 }

    for (r, row) in rows.enumerated() {
        for (c, laid) in row.enumerated() {
            guard let laid else { continue }
            let page = laid.page, left = edge + Double(c) * (side + gap), top = head + Double(r) * (high + foot + gap)
            func rect(_ slot: Slot) -> CGRect { CGRect(x: left + slot.x * scale, y: top + slot.y * scale, width: slot.width * scale, height: slot.height * scale) }
            fill(CGRect(x: left, y: top, width: side, height: page.tall * scale), grey(1))
            if !page.title.isEmpty { fill(rect(page.titleArea), grey(0.9)) }
            if !page.text.isEmpty { fill(rect(page.textArea), grey(0.94)) }
            for (i, placed) in page.placed.enumerated() {
                let place = rect(placed.slot), isFavourite = laid.made.favourite == i
                fill(place, PhotoShape(placed.photo.aspect).colour)
                if let words = page.captionArea(i) { fill(rect(words), grey(0.9)) }
                if i == 0 { context.setFillColor(grey(0.3)); context.fillEllipse(in: CGRect(x: place.minX + 4, y: place.minY + 4, width: 4, height: 4)) }
                write("\(i + 1)" + (isFavourite ? " ★" : ""), CGPoint(x: place.midX, y: place.midY), 11, isFavourite ? .semibold : .regular, isCentred: true)
            }
            let under = top + page.tall * scale + 5
            write("\(String(format: "%03d", laid.number))  \(laid.made.count) · \(laid.made.mix) · \(laid.made.kind.rawValue)", CGPoint(x: left, y: under), 11, .medium, 0.2)
            write("\(Int((page.covered * 100).rounded())) % covered · \(String(format: "%.1f", page.unevenness)) × smallest" + (laid.isFavouriteSmallest ? " · ★ is smallest" : ""), CGPoint(x: left, y: under + 15), 11)
        }
    }
    return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
}

private enum PhotoShape: String, CaseIterable {
    case panorama, wide, across, square, upright
    init(_ aspect: Double) { self = aspect > 2.2 ? .panorama : aspect > 1.7 ? .wide : aspect > 1.05 ? .across : aspect >= 0.95 ? .square : .upright }
    var colour: CGColor {
        switch self {
        case .panorama: CGColor(srgbRed: 0.96, green: 0.80, blue: 0.52, alpha: 1)
        case .wide: CGColor(srgbRed: 0.72, green: 0.72, blue: 0.93, alpha: 1)
        case .across: CGColor(srgbRed: 0.66, green: 0.82, blue: 0.94, alpha: 1)
        case .square: CGColor(srgbRed: 0.70, green: 0.87, blue: 0.70, alpha: 1)
        case .upright: CGColor(srgbRed: 0.95, green: 0.74, blue: 0.74, alpha: 1)
        }
    }
}
#endif
