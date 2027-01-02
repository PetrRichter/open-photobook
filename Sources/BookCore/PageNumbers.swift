import CoreText
import Foundation

/// The numbers a book prints on its pages, when it does. No page knows its own: whoever draws one asks for the number at its place.
public struct PageNumbers: Hashable, Sendable {
    /// On the first page of the app. Where an empty right page comes before it, that one is page 1 of the printed book.
    let first: Int
    /// In points on the app's page, so that no number is printed smaller than the smallest text of a printer that names one.
    let sans, serif: Double
    /// As large as a caption.
    static let size = PageText.captionSize

    init(_ format: PrintFormat) {
        first = 1 + format.product.emptyPages / 2
        func size(_ least: Double?) -> Double { max(Self.size, ((least ?? 0) / format.scale * 10).rounded(.up) / 10) }
        sans = size(format.product.smallestSans); serif = size(format.product.smallestSerif)
    }

    /// `place` counts as `YearBook.pages` does, from 0, which is a left page.
    public subscript(place: Int) -> PageNumber { PageNumber(number: first + place, isLeft: place.isMultiple(of: 2), sans: sans, serif: serif) }
    public subscript(spread: Spread, isLeft isLeft: Bool) -> PageNumber { self[spread.number * 2 - (isLeft ? 2 : 1)] }
}

public struct PageNumber: Hashable, Sendable {
    public let number: Int
    let isLeft: Bool, sans, serif: Double
}

extension YearBook {
    /// nil when the book prints none.
    public var pageNumbers: PageNumbers? { cover.pageNumbers == true ? PageNumbers(cover.format) : nil }
    /// Of the first page, for every place that names pages: what the app says is what is printed.
    public var firstNumber: Int { pageNumbers?.first ?? 1 }
    /// Off is not written down, so books that never had numbers keep their file as it is. Nothing is laid out anew: numbers stand in the margin.
    public mutating func setPageNumbers(_ isOn: Bool) {
        if !unreadable.contains(.cover) { cover.pageNumbers = isOn ? true : nil }
    }
}

extension Page {
    /// So far from the lower edge of the paper it stands; from the outer edge as far as the photos and the title. The smallest books print this as 3 mm or more,
    /// so a cut that is a little off does not show. The photos of a page with a border end 10 mm before the edge, and the number is lower than what is left between.
    static let numberFoot = 5.0

    /// The number at the foot of the page, on the outer side. nil on an empty page, and where a photo or one of these words lies.
    func item(_ number: PageNumber, among words: [Cover.Item]) -> Cover.Item? {
        if placed.isEmpty && words.isEmpty { return nil }
        let string = String(number.number), mm = PageText.mmPerPoint, size = appearance.hasSerifs ? number.serif : number.sans
        let font = Lettering(appearance.textFont, align: number.isLeft ? .left : .right), letters = Fonts.named(font.font, size)
        let line = CTLineCreateWithAttributedString(PageText.attributed(string, font: font, size: size))
        let width = Double(CTLineGetTypographicBounds(line, nil, nil, nil)) * mm, foot = tall - Self.numberFoot
        func outside(_ width: Double) -> Double { number.isLeft ? PageSize.margin : PageSize.trim - PageSize.margin - width }
        let high = Double(CTFontGetCapHeight(letters)) * mm, ink = Slot(x: outside(width), y: foot - high, width: width, height: high)
        if placed.indices.contains(where: { placed[$0].slot.grown(edge(of: $0)).touches(ink) }) || words.contains(where: { $0.covers(ink) }) { return nil }
        // Wider than the number, or it could break into two lines.
        let room = width + 5
        let slot = Slot(x: outside(room), y: foot - Double(CTFontGetAscent(letters)) * mm, width: room, height: PageText.height(string, font: font, size: size, width: room))
        return .text(string, font: font, size: size, slot, turned: false)
    }
}

private extension Cover.Item {
    func covers(_ part: Slot) -> Bool {
        switch self {
        case .paper(let slot), .line(let slot, _), .text(_, _, _, let slot, _): return slot.touches(part)
        case .photo(let placed): return placed.slot.touches(part)
        case .note(let note):
            if note.around.touches(part) { return true }
            guard let tip = note.tip else { return false }
            // The tail of a bubble goes from its middle to the tip, about 4 mm wide.
            let middle = note.middle
            return (1...10).contains { i in
                let t = Double(i) / 10, x = middle.x + (tip.x - middle.x) * t, y = middle.y + (tip.y - middle.y) * t
                return Slot(x: x - 2, y: y - 2, width: 4, height: 4).touches(part)
            }
        }
    }
}
