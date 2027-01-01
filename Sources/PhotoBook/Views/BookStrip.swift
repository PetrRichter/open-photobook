import AppKit
import BookCore
import SwiftUI

/// Where the small spreads stand. They always fill the same width: those under the pointer grow, the others make room for them, and
/// whatever the pointer is on stays under it. So the glass behind them never has to change its size.
struct StripLayout {
    /// Of each one at rest: its width in double pages, and the space before it in points.
    let widths, gaps: [Double]
    let unit, width: Double
    private let starts: [Double]
    static let largest = 58.0, smallest = 0.6, least = 8.0
    /// How many double pages to each side grow with the one under the pointer. A narrow hill jumps from page to page; in a short book a wide one
    /// would be the whole strip, and nothing could grow.
    private var reach: Double { clamp(Double(widths.count) * 0.17, 1.1, 2.4) }
    /// How high a page is that is 1 wide.
    let tall: Double

    init(widths: [Double], gaps: [Double], room: Double, tall: Double = 1) {
        self.tall = tall
        // A long book keeps its pages wide enough to see and moves them closer together, and only then makes them narrower: both ends stay in the window.
        let units = max(widths.reduce(0, +), 1), all = gaps.reduce(0, +), closer = all > 0 ? clamp((room - units * Self.least) / all, 0.25, 1) : 1
        self.gaps = gaps.map { $0 * closer }
        unit = clamp((room - all * closer) / units, 0.5, 52 / tall)
        self.widths = widths.map { [unit] in $0 * unit }
        var x = 0.0, starts: [Double] = []
        for (w, gap) in zip(self.widths, self.gaps) { x += gap; starts.append(x); x += w }
        self.starts = starts; width = x
    }

    struct Spot: Equatable { var x, scale: Double }

    /// `amount` goes from 0, at rest, to 1.
    func spots(pointer: Double, amount: Double) -> [Spot] {
        if amount <= 0 || widths.isEmpty { return starts.map { Spot(x: $0, scale: 1) } }
        // Which place of the row at rest is under the pointer now.
        let pointer = clamp(pointer, 0, width)
        var low = 0.0, high = width
        for _ in 0..<16 { let c = (low + high) / 2; if place(of: c, amount) < pointer { low = c } else { high = c } }
        return grown(around: (low + high) / 2, amount)
    }
    private func place(of c: Double, _ amount: Double) -> Double {
        let spots = grown(around: c, amount), i = starts.lastIndex { $0 <= c } ?? 0
        return spots[i].x + min(c - starts[i], widths[i]) * spots[i].scale + max(c - starts[i] - widths[i], 0)
    }
    private func grown(around c: Double, _ amount: Double) -> [Spot] {
        let near = zip(starts, widths).map { exp(-pow(($0 + $1 / 2 - c) / (reach * unit), 2)) * amount }
        let all = widths.reduce(0, +), inside = zip(widths, near).reduce(0) { $0 + $1.0 * $1.1 }, outside = all - inside
        let most = max(min(2 * Self.largest / unit, inside > 0 ? (all - Self.smallest * outside) / inside : 1), 1), rest = outside > 0 ? (all - most * inside) / outside : 1
        var x = 0.0
        return zip(zip(widths, gaps), near).map { item, near in
            x += item.1
            defer { x += item.0 * (rest + (most - rest) * near) }
            return Spot(x: x, scale: rest + (most - rest) * near)
        }
    }
    /// The one at this point.
    func index(at pointer: Double, in spots: [Spot]) -> Int? {
        spots.indices.min { abs(spots[$0].x + widths[$0] * spots[$0].scale / 2 - pointer) - widths[$0] * spots[$0].scale / 2 < abs(spots[$1].x + widths[$1] * spots[$1].scale / 2 - pointer) - widths[$1] * spots[$1].scale / 2 }
    }
}

/// All spreads in a row, in layers of their own, moved by the stage's clock. SwiftUI only lays the glass behind them.
final class StripView: NSView {
    static let height = 160.0
    /// The names of the months, and what they need more with larger text.
    private static var nameSize: Double { ui(9) }
    private static var more: Double { ui(12) - 12 }
    static var glass: Double { 50 + more }
    private static var foot: Double { 19 + more }
    private struct Item { let layer = CALayer(), left = CALayer(), right = CALayer(); var pages: [UUID] = []; let isCover: Bool }
    private var items: [Item] = [], names: [(month: Int, layer: CATextLayer)] = [], mark = CALayer()
    private var spreads: [Spread] = [], arrivals = -1, open = -1, isOld = true, built = 0.0
    private(set) var layout = StripLayout(widths: [], gaps: [], room: 1), spots: [StripLayout.Spot] = []
    private var pointer: Double?, lastPointer = 0.0, amount = 0.0, speed = 0.0, rested = 0.0
    /// A pointer that only crosses the strip, on its way to the buttons below, moves nothing.
    static let patience = 0.12
    var opens: (Int) -> Void = { _ in }, wakes: () -> Void = {}

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer!.masksToBounds = false
        mark.borderWidth = 2; mark.cornerRadius = 3; mark.zPosition = 500
        layer!.addSublayer(mark)
        setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(String(localized: "Pages"))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func setFrameSize(_ size: NSSize) { if size != frame.size { isOld = true; wakes() }; super.setFrameSize(size) }
    override func viewDidChangeEffectiveAppearance() { isOld = true; arrivals = -1; wakes() }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        for name in names { name.layer.contentsScale = window?.backingScaleFactor ?? 2; name.layer.setNeedsDisplay() }
        isOld = true; wakes()
    }

    /// Width of the glass for this many spreads in this room.
    static func layout(_ spreads: [Spread], room: Double, tall: Double) -> StripLayout {
        var gaps: [Double] = []
        for (i, spread) in spreads.enumerated() { gaps.append(i == 0 ? 0 : spread.month != spreads[i - 1].month ? 10 : 2) }
        return StripLayout(widths: spreads.map { $0.month == nil ? 0.5 : 1 }, gaps: gaps, room: room, tall: tall)
    }

    func step(_ dt: Double, _ stage: Stage, _ all: [Spread], open: Int, _ small: SmallPages?) -> Bool {
        guard window != nil, bounds.width > 0 else { return false }
        if all != spreads || isOld || built != Self.nameSize {
            if all.map(\.id) != spreads.map(\.id) || built != Self.nameSize { build(all, stage.year) }
            spreads = all; isOld = true; arrivals = -1
            layout = Self.layout(all, room: bounds.width, tall: stage.year.tall)
        }
        if let small, small.arrivals != arrivals {
            arrivals = small.arrivals
            for (i, item) in items.enumerated() {
                if item.isCover { item.left.contents = small.cover; item.left.contentsRect = CGRect(x: 0.53, y: 0, width: 0.47, height: 1) }
                else { item.left.contents = small.picture(all[i].left?.id); item.right.contents = small.picture(all[i].right?.id) }
            }
        }
        rested = pointer == nil ? 0 : rested + dt
        let to = pointer == nil || amount == 0 && rested < Self.patience ? 0.0 : 1
        if amount != to || speed != 0 {
            if stage.reduceMotion { amount = to; speed = 0 } else {
                let s = SpringStep(stiffness: 8, damping: 0.99, dt: dt), x = amount - to, v = speed
                amount = to + s.xx * x + s.xv * v; speed = s.vx * x + s.vv * v
                if abs(amount - to) < 0.001, abs(speed) < 0.01 { amount = to; speed = 0 }
            }
            isOld = true
        }
        if let pointer, pointer != lastPointer {
            // The hill glides after the pointer instead of jumping with it.
            lastPointer = stage.reduceMotion || amount == 0 || abs(pointer - lastPointer) < 0.3 ? pointer : lastPointer + (pointer - lastPointer) * (1 - exp(-11 * dt))
            isOld = true
        }
        if open != self.open {
            self.open = open; isOld = true
            if open == 0 { setAccessibilityValue(String(localized: "Cover")) }
            else if all.indices.contains(open) { setAccessibilityValue(String(localized: "Pages \(all[open].leftNumber) and \(all[open].rightNumber)")) }
            else { setAccessibilityValue(String(localized: "Back of the cover")) }
        }
        let isMoving = amount != to || pointer.map { $0 != lastPointer || amount == 0 } ?? false
        if !isOld { return isMoving }
        isOld = false
        spots = layout.spots(pointer: lastPointer, amount: clamp(amount, 0, 1))
        // Pages narrower than usual do not get lower as well, or a long book would be a row of dots.
        let h = layout.unit / 2 * layout.tall, least = min(StripLayout.least, 52 / layout.tall) / 2 * layout.tall, ground = bounds.height - Self.foot
        for (i, item) in items.enumerated() {
            let spot = spots[i], w = layout.widths[i] * spot.scale, tall = max(h * spot.scale, least)
            item.layer.frame = CGRect(x: spot.x, y: ground - tall, width: w, height: tall)
            item.layer.zPosition = spot.scale
            item.left.frame = CGRect(x: 0, y: 0, width: item.isCover ? w : w / 2, height: tall)
            item.right.frame = CGRect(x: w / 2, y: 0, width: w / 2, height: tall)
            item.layer.shadowOpacity = Float(clamp((spot.scale - 1) * 0.2, 0, 0.3))
            if item.layer.shadowOpacity > 0 { item.layer.shadowPath = CGPath(rect: item.layer.bounds, transform: nil) }
        }
        mark.isHidden = !items.indices.contains(open)
        if !mark.isHidden { mark.frame = items[open].layer.frame.insetBy(dx: -2.5, dy: -2.5); mark.zPosition = spots[open].scale + 0.5 }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            mark.borderColor = NSColor.controlAccentColor.cgColor
            for (month, name) in names {
                let mine = all.indices.filter { all[$0].month == month }
                guard let a = mine.first, let b = mine.last else { continue }
                let x0 = spots[a].x, x1 = spots[b].x + layout.widths[b] * spots[b].scale
                let w = max(x1 - x0, ui(40))
                name.frame = CGRect(x: (x0 + x1) / 2 - w / 2, y: ground + 4, width: w, height: ui(12))
                name.isHidden = x1 - x0 < min(name.preferredFrameSize().width, ui(40)) - 1
                name.foregroundColor = (all.indices.contains(open) && all[open].month == month ? NSColor.labelColor : NSColor.secondaryLabelColor).cgColor
            }
        }
        return isMoving
    }

    private func build(_ all: [Spread], _ year: YearBook) {
        for item in items { item.layer.removeFromSuperlayer() }
        for name in names { name.layer.removeFromSuperlayer() }
        let paper = CGColor(gray: 1, alpha: 1), scale = window?.backingScaleFactor ?? 2
        items = all.map { spread in
            let item = Item(pages: [spread.left?.id, spread.right?.id].compactMap { $0 }, isCover: spread.month == nil)
            item.layer.shadowColor = CGColor(gray: 0, alpha: 1); item.layer.shadowRadius = 5; item.layer.shadowOffset = CGSize(width: 0, height: 2)
            for page in item.isCover ? [item.left] : [item.left, item.right] { page.backgroundColor = paper; page.minificationFilter = .trilinear; item.layer.addSublayer(page) }
            layer!.addSublayer(item.layer)
            return item
        }
        names = Set(all.compactMap(\.month)).sorted().map { month in
            let name = CATextLayer()
            name.string = year.shortName(month); name.font = NSFont.systemFont(ofSize: Self.nameSize, weight: .medium); name.fontSize = Self.nameSize
            name.alignmentMode = .center; name.truncationMode = .end; name.contentsScale = scale
            layer!.addSublayer(name)
            return (month, name)
        }
        if built != Self.nameSize { built = Self.nameSize; updateTrackingAreas() }  // the glass is higher now
    }

    // MARK: Hands

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: CGRect(x: -12, y: bounds.height - Self.glass, width: bounds.width + 24, height: Self.glass), options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow], owner: self))
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        return p.y > bounds.height - Self.glass && bounds.insetBy(dx: -12, dy: 0).contains(p) || items.contains { $0.layer.frame.contains(p) } ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    private func x(_ event: NSEvent) -> Double { convert(event.locationInWindow, from: nil).x }
    // A check's window ignores the mouse, but macOS still reports where the pointer is.
    override func mouseMoved(with event: NSEvent) { if window?.ignoresMouseEvents != true { point(to: x(event)) } }
    override func mouseExited(with event: NSEvent) { if window?.ignoresMouseEvents != true { point(to: nil) } }
    func point(to x: Double?) {
        if amount == 0, let x { lastPointer = x }
        pointer = x; isOld = true; wakes()
    }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { if let i = layout.index(at: x(event), in: spots) { opens(i) } }
    override func accessibilityPerformIncrement() -> Bool { opens(open + 1); return true }
    override func accessibilityPerformDecrement() -> Bool { opens(open - 1); return true }
}

struct BookStrip: View {
    let stage: Stage, book: BookPlacement

    var body: some View {
        let spreads = stage.model.year.spreads
        if spreads.count > 1 {
            GeometryReader { window in
                let layout = StripView.layout(spreads, room: min(window.size.width - 60, 1240) - 28, tall: stage.model.year.tall)
                Color.clear.frame(width: layout.width + 28, height: StripView.glass)
                    .glassEffect(.regular, in: .rect(cornerRadius: 16))
                    .overlay(alignment: .bottom) { Strip(view: book.strip).frame(width: layout.width, height: StripView.height) }
                    .frame(maxWidth: .infinity)
            }
            .frame(height: StripView.glass)
        }
    }
    private struct Strip: NSViewRepresentable {
        let view: StripView
        func makeNSView(context: Context) -> StripView { view }
        func updateNSView(_ view: StripView, context: Context) {}
    }
}
