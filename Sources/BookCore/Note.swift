import CoreGraphics
import CoreText
import Foundation

/// Words laid anywhere on a page, also over its photos. A note belongs to the page: it stays when the photos change.
public struct Note: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case plain, paper, bubble }
    /// In mm from the top left of the trimmed page.
    public struct Point: Codable, Hashable, Sendable {
        public var x, y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }
    public let id: UUID
    public var kind: Kind
    public var text: String
    /// The top left corner and the width of the words before they are turned, in mm. They are as high as they need to be.
    public var x, y, width: Double
    /// Clockwise around its middle, in radians.
    public var turn: Double
    /// Who is speaking. nil: right under the bubble, wherever that goes.
    public var tip: Point?
    public var style: TextStyle?

    public init(id: UUID = UUID(), _ kind: Kind = .paper, _ text: String = "", x: Double = 0, y: Double = 0, width: Double? = nil, turn: Double = 0, tip: Point? = nil, style: TextStyle? = nil) {
        self.id = id; self.kind = kind; self.text = text; self.x = x; self.y = y; self.width = width ?? kind.width; self.turn = turn; self.tip = tip; self.style = style
    }

    public static let size = 16.0, leastWidth = 15.0
    public var points: Double { style?.size ?? Self.size }
    public var align: TextStyle.Align { style?.align ?? (kind == .plain ? .left : .center) }
    /// The font when none is chosen: paper is written on by hand.
    public func plainFont(_ look: Look) -> String { switch kind { case .plain: look.titleFont; case .paper: TextStyle.Face.handwriting.text; case .bubble: look.textFont } }
    func lettering(_ look: Look) -> Lettering { Lettering(style?.face?.text ?? plainFont(look), align: align, ink: style?.colour?.ink ?? (kind == .plain ? look.ink : Look.white.ink)) }
    func hasSerifs(_ look: Look) -> Bool { style?.face?.hasSerifs ?? (kind != .paper && look.hasSerifs) }
}

public extension Note.Kind {
    /// Paper around the words, in mm.
    var padding: Double { switch self { case .plain: 0; case .paper: 6; case .bubble: 5 } }
    /// Of the words, for a new note.
    var width: Double { switch self { case .plain: 80; case .paper: 56; case .bubble: 46 } }
    /// The colour of its own paper; nil when the words lie on whatever is there.
    internal var ownPaper: Look.Ink? { switch self { case .plain: nil; case .paper: Look.hex(0xFFF6D3); case .bubble: Look.hex(0xFFFFFF) } }
}

// MARK: On its page

extension Page {
    /// Where notes may lie: clear of the edges, so that nothing of them is trimmed off.
    public var noteArea: Slot { Slot(x: 0, y: 0, width: PageSize.trim, height: tall).grown(-5) }

    /// The note where it is printed, however it was moved, turned or filled with words: never past `noteArea`.
    public func drawn(_ note: Note) -> Note.Drawn {
        let area = noteArea, pad = note.kind.padding, c = max(abs(cos(note.turn)), 1e-9), s = max(abs(sin(note.turn)), 1e-9), font = note.lettering(appearance)
        /// How long one side may be beside the other one: `x` and `y` of it go across and down the page.
        func most(_ x: Double, _ y: Double, beside other: Double) -> Double { min((area.width - other * y) / x, (area.height - other * x) / y) }
        let line = 10 + 2 * pad
        let width = min(max(note.width, Note.leastWidth) + 2 * pad, most(c, s, beside: line))
        let needed = PageText.height(note.text.isEmpty ? " " : note.text, font: font, size: note.points, width: width - 2 * pad) + 2 * pad, height = min(needed, most(s, c, beside: width))
        let across = (width * c + height * s) / 2, down = (width * s + height * c) / 2
        let x = min(max(note.x + note.width / 2, area.x + across), area.x + area.width - across), y = min(max(note.y - pad + height / 2, area.y + down), area.y + area.height - down)
        var new = Note.Drawn(id: note.id, kind: note.kind, string: note.text, font: font, size: note.points,
                             slot: Slot(x: x - width / 2 + pad, y: y - height / 2 + pad, width: width - 2 * pad, height: height - 2 * pad), turn: note.turn, tip: nil, isCut: needed > height + 0.001)
        if note.kind == .bubble {
            var tip = note.tip ?? new.onPage(x: -width * 0.2, y: height / 2 + 9)
            if note.tip == nil, tip.y > area.y + area.height { tip = new.onPage(x: -width * 0.2, y: -height / 2 - 9) }
            new.tip = Note.Point(x: min(max(tip.x, area.x), area.x + area.width), y: min(max(tip.y, area.y), area.y + area.height))
        }
        return new
    }

    public func note(_ id: UUID) -> Note? { notes?.first { $0.id == id } }
    /// Takes over a new or changed note; one without words goes. The last one lies on top.
    public mutating func put(_ note: Note) {
        if !note.text.allSatisfy(\.isWhitespace) { return lay(note) }
        notes?.removeAll { $0.id == note.id }
        if notes?.isEmpty == true { notes = nil }
    }
    /// The same for a page that is only shown: there a note may still wait for its first letter.
    public mutating func lay(_ note: Note) {
        var all = notes ?? []
        if let at = all.firstIndex(where: { $0.id == note.id }) { all[at] = note } else { all.append(note) }
        notes = all
    }
    public subscript(styleOfNote id: UUID) -> TextStyle? {
        get { note(id)?.style }
        set { if var note = note(id) { note.style = newValue; lay(note) } }
    }

    /// The top left corner for something of this size where it hides least: free paper first, then photos, and other words only if there is no other way.
    public func room(width: Double, height: Double) -> Note.Point {
        let area = noteArea, photos = placed.map(\.slot)
        let texts = words.compactMap { switch $0 { case .text(_, _, _, let slot, _): slot; case .note(let note): note.around; default: nil } }
        func shared(_ a: Slot, _ b: Slot) -> Double { max(min(a.x + a.width, b.x + b.width) - max(a.x, b.x), 0) * max(min(a.y + a.height, b.y + b.height) - max(a.y, b.y), 0) }
        var best = (cost: Double.infinity, at: Note.Point(x: area.x, y: area.y))
        for i in 0...16 { for j in 0...16 {
            let at = Note.Point(x: area.x + (area.width - width) * Double(i) / 16, y: area.y + (area.height - height) * Double(j) / 16), mine = Slot(x: at.x, y: at.y, width: width, height: height)
            // Where it makes no other difference it lies low and in the middle, where photos rarely have faces.
            let far = hypot((Double(i) - 8) / 8, (Double(j) - 13) / 8) * width * height * 0.12
            let cost = photos.reduce(far) { $0 + shared(mine, $1) } + texts.reduce(0) { $0 + shared(mine.grown(3), $1) } * 8
            if cost < best.cost { best = (cost, at) }
        } }
        return best.at
    }
}

// MARK: As it is drawn

extension Note {
    /// A note exactly as the screen, the page turner and the PDF draw it, in mm.
    public struct Drawn: Hashable, Sendable {
        public let id: UUID, kind: Kind, string: String, font: Lettering, size: Double
        /// The words, before they are turned around their middle.
        public var slot: Slot
        public let turn: Double
        public var tip: Point?
        /// The end of the words is not printed.
        public let isCut: Bool

        /// With the paper around it.
        public var box: Slot { slot.grown(kind.padding) }
        public var middle: Point { Point(x: slot.x + slot.width / 2, y: slot.y + slot.height / 2) }
        /// From the middle of the note, along its own sides, to the page and back.
        public func onPage(x: Double, y: Double) -> Point { Point(x: middle.x + x * cos(turn) - y * sin(turn), y: middle.y + x * sin(turn) + y * cos(turn)) }
        public func inside(_ p: Point) -> Point { let x = p.x - middle.x, y = p.y - middle.y; return Point(x: x * cos(turn) + y * sin(turn), y: y * cos(turn) - x * sin(turn)) }
        /// What the turned box takes on the page, without the tip.
        public var around: Slot {
            let w = abs(box.width * cos(turn)) + abs(box.height * sin(turn)), h = abs(box.width * sin(turn)) + abs(box.height * cos(turn))
            return Slot(x: middle.x - w / 2, y: middle.y - h / 2, width: w, height: h)
        }
        /// All that is drawn, with the shadow, and as far to one side of the middle as to the other.
        public var reach: Slot {
            let edge = kind == .plain ? 2 : Self.softness + 1.5, tip = tip.map { (abs($0.x - middle.x), abs($0.y - middle.y)) } ?? (0, 0)
            let x = max(around.width / 2, tip.0) + edge, y = max(around.height / 2, tip.1) + edge
            return Slot(x: middle.x - x, y: middle.y - y, width: 2 * x, height: 2 * y)
        }
        public func moved(x: Double, y: Double) -> Drawn {
            var new = self
            new.slot.x += x; new.slot.y += y
            new.tip = tip.map { Point(x: $0.x + x, y: $0.y + y) }
            return new
        }

        /// How far the shadow goes, in mm.
        static let softness = 3.2
        /// The paper, around 0,0 and not turned, `edge` larger on every side.
        private func shape(_ edge: Double) -> CGPath? {
            let w = box.width + 2 * edge, h = box.height + 2 * edge, rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h), corner = min((kind == .bubble ? 6 : 0.6) + edge, h / 2, w / 2)
            if kind == .plain { return nil }
            let body = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
            guard let tail = tail else { return body }
            return body.union(edge == 0 ? tail : tail.union(tail.copy(strokingWithWidth: 2 * edge, lineCap: .round, lineJoin: .round, miterLimit: 1)))
        }
        /// Out of the side of the bubble nearest to the tip, and a little bent.
        private var tail: CGPath? {
            guard let tip = tip.map(inside) else { return nil }
            let w = box.width / 2, h = box.height / 2
            if abs(tip.x) < w + 1, abs(tip.y) < h + 1 { return nil }
            let half = min(4, h * 0.45), from = Point(x: min(max(tip.x * 0.8, 8 - w), w - 8), y: min(max(tip.y, half - h), h - half))
            let dx = tip.x - from.x, dy = tip.y - from.y, long = hypot(dx, dy), side = CGPoint(x: -dy / long * half, y: dx / long * half)
            let bend = CGPoint(x: from.x + dx * 0.55 - side.x * 0.5, y: from.y + dy * 0.55 - side.y * 0.5), path = CGMutablePath()
            path.move(to: CGPoint(x: from.x + side.x, y: from.y + side.y))
            path.addQuadCurve(to: CGPoint(x: tip.x, y: tip.y), control: CGPoint(x: bend.x + side.x * 0.3, y: bend.y + side.y * 0.3))
            path.addQuadCurve(to: CGPoint(x: from.x - side.x, y: from.y - side.y), control: CGPoint(x: bend.x - side.x * 0.3, y: bend.y - side.y * 0.3))
            path.closeSubpath()
            return path
        }

        /// In points from the bottom left of something whose top left corner is `origin` on the page and which is `height` mm high.
        /// The shadow is many faint shapes, each a little larger: so it is the same at every size, also in the PDF, where macOS would make its own shadows coarse.
        /// For print nothing may be see-through: `under` then says which notes lie on this one. The rest of the shadows is already in what lies below, see `shade` and `shadow`.
        public func draw(origin: Slot, height: Double, under upper: [Drawn]? = nil, _ context: CGContext) {
            if let paper = kind.ownPaper {
                if upper == nil { shadow(origin: origin, height: height, context) }
                fill(0, Self.shaded(paper, by: 0), origin: origin, height: height, context)
                if let upper = upper?.filter({ $0.reach.touches(reach) }), !upper.isEmpty, let shape = shape(0) {
                    context.saveGState()
                    let k = 1 / PageText.mmPerPoint, at = place(origin: origin, height: height)
                    var toPage = CGAffineTransform(translationX: at.x, y: at.y).rotated(by: -turn).scaledBy(x: k, y: -k)
                    if let shape = shape.copy(using: &toPage) {
                        context.addPath(shape); context.clip()
                        Self.shade(upper, on: paper, origin: origin, height: height, context)
                    }
                    context.restoreGState()
                }
            }
            turned(origin: origin, height: height, context) { k in
                PageText.draw(string, font: font, size: size, ink: font.ink ?? Look.white.ink, in: CGRect(x: -slot.width / 2 * k, y: -slot.height / 2 * k, width: slot.width * k, height: slot.height * k), isPrint: upper != nil, context)
            }
        }

        /// The shadow alone, see-through: on the screen, and for print into the pixels of a photo.
        func shadow(origin: Slot, height: Double, _ context: CGContext) {
            for i in 0..<Self.steps { fill(Self.shadowEdge(i), CGColor(srgbRed: 0, green: 0, blue: 0, alpha: Self.faint), down: Self.drop, origin: origin, height: height, context) }
        }

        /// The shadows of notes on plain paper for print, before anything else is drawn on it: the same shapes as on the screen, in the colours they have
        /// together with the paper. All notes go step by step from the faintest on, so that no shadow lightens another one.
        static func shade(_ notes: [Drawn], on paper: Look.Ink, origin: Slot, height: Double, _ context: CGContext) {
            for i in (0..<steps).reversed() {
                for note in notes { note.fill(shadowEdge(i), shaded(paper, by: steps - i), down: drop, origin: origin, height: height, context) }
            }
        }

        /// How many shapes the shadow has, how dark each is, and how far down they lie, in mm.
        private static let steps = 14, faint = 0.022, drop = 0.9
        private static func shadowEdge(_ i: Int) -> Double { softness * pow(Double(i) / Double(steps), 1.4) }
        /// A colour under so many of the shadow's shapes.
        private static func shaded(_ colour: Look.Ink, by count: Int) -> CGColor {
            let k = pow(1 - faint, Double(count))
            return CGColor(srgbRed: colour.red * k, green: colour.green * k, blue: colour.blue * k, alpha: 1)
        }
        /// The note's middle in points.
        private func place(origin: Slot, height: Double, down: Double = 0) -> CGPoint {
            let k = 1 / PageText.mmPerPoint
            return CGPoint(x: (middle.x - origin.x) * k, y: (height - middle.y + origin.y - down) * k)
        }
        /// Draws around the note's middle, along its own sides. `k` is points in a mm.
        private func turned(down: Double = 0, origin: Slot, height: Double, _ context: CGContext, _ draw: (_ k: Double) -> Void) {
            let at = place(origin: origin, height: height, down: down)
            context.saveGState(); defer { context.restoreGState() }
            context.translateBy(x: at.x, y: at.y); context.rotate(by: -turn)
            draw(1 / PageText.mmPerPoint)
        }
        private func fill(_ edge: Double, _ colour: CGColor, down: Double = 0, origin: Slot, height: Double, _ context: CGContext) {
            guard let shape = shape(edge) else { return }
            turned(down: down, origin: origin, height: height, context) { k in
                context.scaleBy(x: k, y: -k); context.setFillColor(colour); context.addPath(shape); context.fillPath()
            }
        }
    }
}
