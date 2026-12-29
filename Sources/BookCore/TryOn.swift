import CoreText
import Foundation

// What the tools on the page need: pages as they would look with another layout, at once, and where the letters of a text stand.

extension Page {
    /// This page with a ready-made layout, its photos in the order that crops them least; nil is "Automatic", which still needs a layout
    /// and gets the photos in the order they were taken, as a new page has them: so it is the same page again.
    public func arranged(_ chosen: LayoutTemplate?) -> Page {
        if chosen?.id == template { return self }
        // One for another number of photos: they changed while it was still offered.
        if let chosen, !LayoutTemplate.all(for: placed.count).contains(where: { $0.id == chosen.id }) { return self }
        var page = self
        page.template = chosen?.id
        if chosen == nil { page.placed.sort { ($0.photo.date, $0.id) < ($1.photo.date, $1.id) } }
        if let chosen, let best = LayoutTemplate.best(for: placed.map(\.photo), in: photoArea, among: [chosen]) { page.placed = best.order.map { placed[$0] } }
        page.arrangeAtOnce(keepingOrder: true, onlyChosen: true)
        return page
    }

    /// Moves the photos into the room there is now. A ready-made layout is exact. An automatic page keeps its arrangement, larger or
    /// smaller and with whole photos, and still `needsLayout`, so that nothing jumps before the new layout is there.
    public mutating func fitAtOnce() {
        arrangeAtOnce(keepingOrder: true, onlyChosen: true)
        guard needsLayout else { return }
        let area = photoArea
        // With the room their captions have.
        var slots = placed.map { p in Slot(x: p.slot.x, y: p.slot.y, width: p.slot.width, height: p.slot.height + (p.captionHeight.map { $0 + 1.5 } ?? 0)) }
        if slots.contains(where: { $0.width <= 0 || $0.height <= 0 }) {
            guard let best = LayoutTemplate.best(for: placed.map(\.photo), in: area, keepingOrder: true) else { return }
            slots = best.template.slots(in: area, gap: PageSize.gap)
        }
        let x = slots.map(\.x).min()!, y = slots.map(\.y).min()!
        let width = slots.map { $0.x + $0.width }.max()! - x, height = slots.map { $0.y + $0.height }.max()! - y
        let k = min(area.width / width, area.height / height)
        let dx = area.x + (area.width - width * k) / 2, dy = area.y + (area.height - height * k) / 2
        for (i, s) in slots.enumerated() {
            seat(i, in: Slot(x: dx + (s.x - x) * k, y: dy + (s.y - y) * k, width: s.width * k, height: s.height * k), isWhole: true)
        }
    }
}

extension YearBook {
    /// Puts a changed version of a page in its place.
    public mutating func put(_ page: Page) {
        change(page.id) { $0 = page }
    }
}

/// Where the letters of a text stand, in millimetres like its slot: the lines break exactly as `PageText.draw` breaks them.
/// Places in the text are counted as `NSString` counts them.
public struct TextFlow {
    private struct Line { let line: CTLine?, start, end: Int, x, top, height: Double }
    private var lines: [Line] = []
    private let slot: Slot, turned: Bool

    public init(_ string: String, font: Lettering, size: Double, in slot: Slot, turned: Bool = false) {
        self.slot = slot; self.turned = turned
        let mm = PageText.mmPerPoint, width = (turned ? slot.height : slot.width) / mm, height = (turned ? slot.width : slot.height) / mm
        let setter = CTFramesetterCreateWithAttributedString(PageText.attributed(string, font: font, size: size))
        let frame = CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: CGRect(x: 0, y: 0, width: width, height: height), transform: nil), nil)
        let found = CTFrameGetLines(frame) as? [CTLine] ?? []
        var origins = Array(repeating: CGPoint.zero, count: found.count)
        CTFrameGetLineOrigins(frame, CFRange(), &origins)
        for (line, origin) in zip(found, origins) {
            var up: CGFloat = 0, down: CGFloat = 0
            CTLineGetTypographicBounds(line, &up, &down, nil)
            let range = CTLineGetStringRange(line)
            lines.append(Line(line: line, start: range.location, end: range.location + range.length, x: origin.x * mm, top: (height - origin.y - up) * mm, height: (up + down) * mm))
        }
        // An empty text, and the empty line after a last return, have no line of their own yet.
        let count = (string as NSString).length, last = lines.last
        if last == nil || last!.end == count && string.hasSuffix("\n") {
            let x = font.align == .left ? 0 : font.align == .center ? width * mm / 2 : width * mm, font = Fonts.named(font.font, size), h = (CTFontGetAscent(font) + CTFontGetDescent(font)) * mm
            lines.append(Line(line: nil, start: count, end: count, x: x, top: last.map { $0.top + $0.height + CTFontGetLeading(font) * mm } ?? 0, height: h))
        }
    }

    private func onPage(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Slot {
        turned ? Slot(x: slot.x + slot.width - y - height, y: slot.y + x, width: height, height: width) : Slot(x: slot.x + x, y: slot.y + y, width: width, height: height)
    }
    private func across(_ line: Line, _ index: Int) -> Double {
        line.x + (line.line.map { CTLineGetOffsetForStringIndex($0, min(max(index, line.start), line.end), nil) } ?? 0) * PageText.mmPerPoint
    }

    /// A line without width in front of this letter.
    public func caret(at index: Int) -> Slot {
        let line = lines.last { $0.start <= index } ?? lines[0]
        return onPage(across(line, index), line.top, 0, line.height)
    }
    /// The boxes behind these letters, one for every line.
    public func marks(_ range: Range<Int>) -> [Slot] {
        lines.compactMap { line in
            let from = max(range.lowerBound, line.start), to = min(range.upperBound, line.end)
            guard from < to else { return nil }
            let a = across(line, from), b = across(line, to)
            return onPage(min(a, b), line.top, abs(b - a), line.height)
        }
    }
    /// The place between two letters nearest to this point of the page.
    public func index(x: Double, y: Double) -> Int {
        let px = turned ? y - slot.y : x - slot.x, py = turned ? slot.x + slot.width - x : y - slot.y
        let line = lines.last { $0.top <= py } ?? lines[0]
        guard let drawn = line.line else { return line.start }
        let at = CTLineGetStringIndexForPosition(drawn, CGPoint(x: (px - line.x) / PageText.mmPerPoint, y: 0))
        // Behind a line's last letter still means this line, not the start of the next one.
        return min(max(at, line.start), line.end == lines.last!.end ? line.end : max(line.end - 1, line.start))
    }
}
