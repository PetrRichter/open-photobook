import AppKit
import BookCore
import IOSurface

/// Draws what is not a photo: words on pages, names of months and trips, shadows and the fold.
@MainActor final class PagePainter {
    enum Text: Hashable, Sendable {
        /// Words of a page, in mm; `area` is the part of the page they need.
        case words([Cover.Item], paper: Look.Ink, ink: Look.Ink, area: Slot)
        case label(String, detail: String, weight: Double, dark: Bool)
    }
    private struct Key: Hashable { let text: Text, step: Int }
    private var kept: [Text: [Int: (surface: IOSurface, used: Int)]] = [:]
    private var running: Set<Key> = [], clock = 0
    private let queue = DispatchQueue(label: "text", qos: .userInitiated)
    var arrived: () -> Void = {}

    /// The text drawn for this many pixels per unit (mm, or the font size of a label): the right size or, until it is drawn, the nearest.
    func picture(of text: Text, scale: Double) -> IOSurface? {
        // Steps of a square root of two, always drawn a little larger than shown.
        let step = Int((log2(max(scale, 0.01)) * 2).rounded(.up))
        clock += 1
        if let found = kept[text]?[step] { kept[text]![step]!.used = clock; return found.surface }
        let key = Key(text: text, step: step)
        if running.insert(key).inserted {
            queue.async {
                let surface = Self.draw(text, scale: pow(2, Double(step) / 2))
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    self.running.remove(key)
                    if let surface { self.kept[text, default: [:]][step] = (surface, self.clock); self.makeRoom(surface.allocationSize) }
                    if self.kept.count > 400 { self.kept = self.kept.filter { $0.value.values.contains { $0.used > self.clock - 2000 } } }
                    if self.kept[text]?.count ?? 0 > 4 { self.kept[text]!.min { $0.value.used < $1.value.used }.map { self.kept[text]![$0.key] = nil } }
                    self.arrived()
                } }
            }
        }
        return kept[text]?.min { abs($0.key - step) < abs($1.key - step) }?.value.surface
    }

    /// Typing, or a hand that changes a note, leaves a picture behind with every letter and every frame.
    private var bytes = 0
    private func makeRoom(_ new: Int) {
        bytes += new
        guard bytes > 300_000_000 else { return }
        bytes = kept.values.reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.surface.allocationSize } }
        for old in kept.sorted(by: { ($0.value.values.map(\.used).max() ?? 0) < ($1.value.values.map(\.used).max() ?? 0) }) where bytes > 200_000_000 {
            bytes -= old.value.values.reduce(0) { $0 + $1.surface.allocationSize }
            kept[old.key] = nil
        }
    }
    func isDrawing(_ text: Text) -> Bool { running.contains { $0.text == text } }

    /// Title, text and captions of a page in one picture; each note has its own.
    static func texts(of page: PageSpot) -> (text: Text, area: Slot)? {
        let texts = page.words.filter { if case .note = $0 { false } else { true } }
        guard var area = area(of: texts) else { return nil }
        if page.side == .front, page.place.rect.width > 0 {
            // The white of a cover's title goes to the very edge: its picture ends there too, on a whole point like the paper. A little further, and the photo
            // under it would show in the last pixel.
            let shape = Double(page.place.rect.height / page.place.rect.width), high: Double = (shape * page.width * 1000).rounded() / 1000
            let x: Double = max(area.x, 0), y: Double = max(area.y, 0), right: Double = min(area.x + area.width, page.width), bottom: Double = min(area.y + area.height, high)
            area = Slot(x: x, y: y, width: right - x, height: bottom - y)
            if area.width <= 0 || area.height <= 0 { return nil }
        }
        return (.words(texts, paper: page.paper, ink: page.ink, area: area), area)
    }
    /// The same picture wherever the note lies: it counts from the note's middle.
    static func text(of note: Note.Drawn) -> (text: Text, area: Slot) {
        func exact(_ mm: Double) -> Double { (mm * 1000).rounded() / 1000 }
        var still = note
        still.slot = Slot(x: exact(-note.slot.width / 2), y: exact(-note.slot.height / 2), width: exact(note.slot.width), height: exact(note.slot.height))
        still.tip = note.tip.map { Note.Point(x: exact($0.x - note.middle.x), y: exact($0.y - note.middle.y)) }
        return (.words([.note(still)], paper: Look.white.paper, ink: Look.white.ink, area: still.reach), still.reach)
    }

    /// The part of the page that words need, with room for letters that lean out of their box.
    static func area(of words: [Cover.Item]) -> Slot? {
        let slots = words.compactMap { item -> Slot? in
            switch item { case .paper(let slot), .line(let slot, _): slot; case .text(_, _, _, let slot, _): slot; case .note(let note): note.reach; case .photo: nil }
        }
        guard let x = slots.map(\.x).min(), let y = slots.map(\.y).min(), let right = slots.map({ $0.x + $0.width }).max(), let bottom = slots.map({ $0.y + $0.height }).max() else { return nil }
        return Slot(x: x - 2, y: y - 2, width: right - x + 4, height: bottom - y + 4)
    }

    /// Label pictures are this much higher than their font size, and their text starts this far down.
    nonisolated static let labelHeight = 1.4, labelTop = 0.12
    private static var widths: [Text: Double] = [:]
    /// In font sizes.
    static func width(of label: Text) -> Double {
        if let width = widths[label] { return width }
        let width = Double(attributed(label, 100)?.size().width ?? 0) / 100 + 0.1
        widths[label] = width
        return width
    }

    static func nameWidth(_ text: String, height: Double) -> Double { width(of: .label(text, detail: "", weight: NSFont.Weight.bold.rawValue, dark: false)) * height }
    /// A bold label's text, cut where it would get wider than this at this height.
    static func fitted(_ text: String, width: Double, height: Double) -> String {
        func fits(_ text: String) -> Bool { nameWidth(text, height: height) <= width + 0.01 }
        if fits(text) { return text }
        return (1..<max(text.count, 1)).reversed().lazy.map { text.prefix($0).trimmingCharacters(in: .whitespaces) + "…" }.first(where: fits) ?? "…"
    }

    private nonisolated static func attributed(_ label: Text, _ size: Double) -> NSAttributedString? {
        guard case .label(let text, let detail, let weight, let dark) = label else { return nil }
        let ink = dark ? NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1) : NSColor(srgbRed: 0.114, green: 0.114, blue: 0.122, alpha: 1)
        let all = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .init(weight)), .foregroundColor: ink, .kern: size * -0.018])
        if !detail.isEmpty {
            all.append(NSAttributedString(string: "  " + detail, attributes: [.font: NSFont.systemFont(ofSize: size * 0.46, weight: .regular), .foregroundColor: ink.withAlphaComponent(0.9)]))
        }
        return all
    }

    private nonisolated static func draw(_ text: Text, scale: Double) -> IOSurface? {
        switch text {
        case .words(let words, let paper, let ink, let area):
            let w = Int((area.width * scale).rounded(.up)), h = Int((area.height * scale).rounded(.up))
            guard w > 0, h > 0, w < 9000, h < 9000 else { return nil }
            return drawnSurface(w, h, opaque: false) { context in
                // Whole pixels, filled to the last: the layer is exactly as large as the area.
                context.scaleBy(x: Double(w) / area.width * PageText.mmPerPoint, y: Double(h) / area.height * PageText.mmPerPoint)
                draw(words, paper: paper, ink: ink, origin: area, height: area.height, context)
            }
        case .label:
            guard let string = attributed(text, scale) else { return nil }
            let line = CTLineCreateWithAttributedString(string), width = CTLineGetTypographicBounds(line, nil, nil, nil) + scale * 0.1
            return drawnSurface(max(Int(width.rounded(.up)), 1), max(Int((scale * labelHeight).rounded(.up)), 1), opaque: false) { context in
                context.textPosition = CGPoint(x: 0, y: scale * (labelHeight - labelTop - 0.9))
                CTLineDraw(line, context)
            }
        }
    }

    /// In points from the bottom left, exactly as in the PDF.
    nonisolated static func draw(_ words: [Cover.Item], paper: Look.Ink, ink: Look.Ink, origin: Slot, height: Double, _ context: CGContext) {
        let k = 1 / PageText.mmPerPoint
        func box(_ s: Slot) -> CGRect { CGRect(x: (s.x - origin.x) * k, y: (height - (s.y - origin.y) - s.height) * k, width: s.width * k, height: s.height * k) }
        for word in words {
            switch word {
            case .paper(let slot):
                context.setFillColor(.ink(paper)); context.fill(box(slot))
            case .line(let slot, let own): context.setFillColor(.ink(own ?? ink)); context.fill(box(slot))
            case .text(let string, let font, let size, let slot, let turned): PageText.draw(string, font: font, size: size, ink: ink, in: box(slot), turned: turned, context)
            case .note(let note): note.draw(origin: origin, height: height, context)
            case .photo: break
            }
        }
    }

    /// A whole page as one picture, the same as on the stage and in the PDF: for page turners and small previews. `pixels` is its width.
    nonisolated static func picture(of page: Page, number: PageNumber? = nil, pixels: Int, from library: PhotoLibrary) async -> IOSurface? { await drawn(page, number: number, pixels: pixels, from: library).picture }
    /// The best there is of a photo; what lies on this Mac when iCloud does not answer.
    nonisolated static func photo(_ id: String, pixels: Int, from library: PhotoLibrary) async -> CGImage? {
        if let image = try? await library.image(id, pixels: pixels) { return image }
        return await library.quick(id, pixels: pixels)
    }
    /// The same, and whether all of its photos are there.
    nonisolated static func drawn(_ page: Page, number: PageNumber?, pixels: Int, from library: PhotoLibrary) async -> (picture: IOSurface?, isWhole: Bool) {
        let k = Double(pixels) / PageSize.trim, high = Int((page.tall * k).rounded())
        var photos: [(CGImage, Placed, Double)] = [], isWhole = true
        for (i, placed) in page.placed.enumerated() where placed.slot != .none {
            let whole = placed.slot.covered(byAspect: placed.photo.aspect, focus: placed.shown)
            if let image = await photo(placed.id, pixels: Int(max(whole.width, whole.height) * k), from: library) { photos.append((image, placed, page.edge(of: i))) } else { isWhole = false }
        }
        let picture = drawnSurface(pixels, high, opaque: true) { context in
            context.setFillColor(.ink(page.appearance.paper)); context.fill(CGRect(x: 0, y: 0, width: pixels, height: high))
            context.interpolationQuality = .high
            func box(_ s: Slot) -> CGRect { CGRect(x: s.x * k, y: (page.tall - s.y - s.height) * k, width: s.width * k, height: s.height * k) }
            for (image, placed, edge) in photos {
                if edge > 0 { context.fill(box(placed.slot.grown(edge))) }
                context.saveGState(); context.clip(to: box(placed.slot))
                if image.hasClearParts { context.setFillColor(.white); context.fill(box(placed.slot)) }
                context.draw(image, in: box(placed.slot.covered(byAspect: Double(image.width) / Double(image.height), focus: placed.shown)))
                context.restoreGState()
            }
            context.scaleBy(x: k * PageText.mmPerPoint, y: k * PageText.mmPerPoint)
            draw(page.words(with: number), paper: page.appearance.paper, ink: page.appearance.ink, origin: page.trimmed, height: page.tall, context)
        }
        return (picture, isWhole)
    }

    // MARK: Shadow and fold

    /// One soft square, cut into nine parts by the layer: the corners keep their softness at any size. The square starts `shadowEdge` pixels in.
    static let shadowEdge = 32.0
    static let shadow: CGImage = {
        let side = 130, e = Int(shadowEdge)
        return bitmap(side, side) { context in
            context.setShadow(offset: CGSize(width: side * 2, height: 0), blur: shadowEdge * 0.85, color: CGColor(gray: 0, alpha: 1))
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(CGRect(x: e - side * 2, y: e, width: side - 2 * e, height: side - 2 * e))
        }
    }()
    /// The page bends down into the fold at its right edge.
    static let fold: CGImage = bitmap(128, 1) { context in
        let stops: [(Double, Double)] = [(0, 0), (0.35, 0.012), (0.7, 0.05), (0.92, 0.12), (1, 0.21)]
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map { CGColor(gray: 0, alpha: $0.1) } as CFArray, locations: stops.map { CGFloat($0.0) })!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 128, y: 0), options: [])
    }
    /// Clear glass, round, with light on its upper edge; the picture is `lensRoom` times as wide as the glass.
    static let lensRoom = 1.3
    static let lens: CGImage = {
        let side = 512, r = Double(side) / 2 / lensRoom, middle = CGPoint(x: side / 2, y: side / 2), space = CGColorSpace(name: CGColorSpace.sRGB)!
        return bitmap(side, side) { context in
            func circle(_ r: Double) -> CGRect { CGRect(x: middle.x - r, y: middle.y - r, width: 2 * r, height: 2 * r) }
            func shine(_ stops: [(Double, Double)]) -> CGGradient { CGGradient(colorsSpace: space, colors: stops.map { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: $0.1) } as CFArray, locations: stops.map { CGFloat($0.0) })! }
            // The shadow, only outside.
            context.saveGState()
            context.addRect(CGRect(x: 0, y: 0, width: side, height: side)); context.addEllipse(in: circle(r)); context.clip(using: .evenOdd)
            context.setShadow(offset: CGSize(width: 0, height: -10), blur: 44, color: CGColor(gray: 0, alpha: 0.4))
            context.setFillColor(CGColor(gray: 0, alpha: 1)); context.fillEllipse(in: circle(r - 1))
            context.restoreGState()
            context.saveGState()
            context.addEllipse(in: circle(r)); context.clip()
            context.drawRadialGradient(shine([(0, 0.02), (0.7, 0.06), (0.9, 0.24), (1, 0.55)]), startCenter: middle, startRadius: 0, endCenter: middle, endRadius: r, options: [])
            context.drawLinearGradient(shine([(0, 0.34), (0.45, 0.03), (1, 0)]), start: CGPoint(x: middle.x - r * 0.4, y: middle.y + r), end: CGPoint(x: middle.x + r * 0.4, y: middle.y - r), options: [])
            context.restoreGState()
            // The bright edge, strongest above.
            context.saveGState()
            context.addEllipse(in: circle(r)); context.addEllipse(in: circle(r - 7)); context.clip(using: .evenOdd)
            context.drawLinearGradient(shine([(0, 0.95), (0.55, 0.35), (1, 0.7)]), start: CGPoint(x: middle.x - r * 0.4, y: middle.y + r), end: CGPoint(x: middle.x + r * 0.4, y: middle.y - r), options: [])
            context.restoreGState()
        }
    }()
    private static func bitmap(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage {
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        draw(context)
        return context.makeImage()!
    }
}

extension CGColor {
    static func ink(_ i: Look.Ink) -> CGColor { CGColor(srgbRed: i.red, green: i.green, blue: i.blue, alpha: 1) }
}
