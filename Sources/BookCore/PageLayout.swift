import CoreText
import Foundation

/// The page as the app works with it: Saal's "28x28", of which a finished page is 27 x 27 cm. For other books only the files are larger or
/// smaller (`PrintFormat.scale`). Every page is `trim` wide; a square one is as high, others have a `Page.height`.
public enum PageSize {
    public static let trim = 270.0
    public static let bleed = 3.0
    /// Around text, and around photos with a thin border.
    public static let margin = 10.0
    public static let wideMargin = 35.0
    public static let gap = 4.0
}

public struct LayoutError: LocalizedError {
    public let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

public protocol PageLayouter: Sendable {
    /// One slot per photo, in the same order, inside a width x height area that starts at 0,0.
    func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot]
    /// The same with one `importance` per photo: twice the others' asks for a larger place. Only their proportions count.
    func slots(aspects: [Double], importance: [Double], width: Double, height: Double) async throws -> [Slot]
}
extension PageLayouter {
    public func slots(aspects: [Double], importance: [Double], width: Double, height: Double) async throws -> [Slot] { try await slots(aspects: aspects, width: width, height: height) }
}

public enum PageText {
    public static let mmPerPoint = 25.4 / 72
    public static func titleSize(_ style: Page.Style) -> Double { style == .month ? 44 : 17 }
    public static let textSize = 11.0, captionSize = 9.0
    /// On a photo across both pages: thin white letters on a picture need more than dark ones on paper.
    static let captionOnPhotoSize = 12.0

    static func attributed(_ string: String, font: Lettering, size: Double, ink: Look.Ink = Look.white.ink) -> CFAttributedString {
        let ink = font.ink ?? ink
        var attributes: [CFString: Any] = [kCTFontAttributeName: Fonts.named(font.font, size),
                          kCTForegroundColorAttributeName: CGColor(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: 1)]
        if font.align != .left {
            var align = font.align == .center ? CTTextAlignment.center : .right
            attributes[kCTParagraphStyleAttributeName] = withUnsafePointer(to: &align) { at in
                withUnsafePointer(to: CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: at)) { CTParagraphStyleCreate($0, 1) }
            }
        }
        return CFAttributedStringCreate(nil, string as CFString, attributes as CFDictionary)
    }

    static func height(_ string: String, font: Lettering, size: Double, width: Double) -> Double {
        if string.isEmpty { return 0 }
        let setter = CTFramesetterCreateWithAttributedString(attributed(string, font: font, size: size))
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(
            setter, CFRange(), nil, CGSize(width: width / mmPerPoint, height: .greatestFiniteMagnitude), nil)
        return (fit.height.rounded(.up) + 2) * mmPerPoint
    }
}

/// Each font is looked up once, one at a time: 15 pages asking macOS's font service at the same moment froze it.
enum Fonts {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: CTFont] = [:]

    static func named(_ name: String, _ size: Double) -> CTFont {
        lock.withLock {
            let key = "\(name) \(size)"
            if let font = known[key] { return font }
            let font = CTFontCreateWithName(name as CFString, size, nil)
            known[key] = font
            return font
        }
    }
}

extension Page {
    /// As high as it is in the app, in mm.
    public var tall: Double { height ?? PageSize.trim }
    var innerWidth: Double { PageSize.trim - 2 * PageSize.margin }

    // How the texts are set.
    public var titlePoints: Double { titleStyle?.size ?? PageText.titleSize(style) }
    public var textPoints: Double { textStyle?.size ?? PageText.textSize }
    public var captionPoints: Double { captionStyle?.size ?? (isAcross ? PageText.captionOnPhotoSize : PageText.captionSize) }
    /// On photos white can be read where the ink of the paper cannot.
    var titleLettering: Lettering {
        let set = appearance.title(titleStyle)
        return place == .over && set.ink == nil ? Lettering(set.font, align: set.align, ink: TextStyle.Colour.white.ink) : set
    }
    /// Without photos there is nothing to stand on.
    private var place: TitlePlace { titlePlace == .over && placed.isEmpty ? .above : titlePlace ?? .above }
    /// What it lies on is a photo, not the paper.
    var titleIsOnPhotos: Bool { place == .over }
    /// The frame around the photos, as far as it is on the paper; before they have their places the room they will have. An automatic layout keeps them whole, so it
    /// rarely fills that room, and a title on the photos has to keep to the photos: beside them its white letters cannot be seen.
    private var photoFrame: Slot {
        let slots = placed.map(\.slot), room = photoArea, all = slots.isEmpty || slots.contains(.none) ? [room] : slots
        let left = max(all.map(\.x).min() ?? 0, 0), top = max(all.map(\.y).min() ?? 0, 0)
        let right = min(all.map { $0.x + $0.width }.max() ?? 0, PageSize.trim), bottom = min(all.map { $0.y + $0.height }.max() ?? 0, tall)
        return Slot(x: left, y: top, width: right - left, height: bottom - top)
    }
    /// It is higher than the photos it stands on, so that its first lines would be on bare paper.
    var titleLeavesPhotos: Bool { place == .over && !title.isEmpty && titleArea.y < photoFrame.y - 0.001 }

    /// Borderless photos run past the cut edge into the bleed.
    private var side: Double { switch border { case .none: -PageSize.bleed; case .thin: PageSize.margin; case .wide: PageSize.wideMargin } }
    private func titleHeight(_ width: Double) -> Double { PageText.height(title, font: titleLettering, size: titlePoints, width: width) }

    public var titleArea: Slot {
        let h = titleHeight(innerWidth)
        func at(_ y: Double) -> Slot { Slot(x: PageSize.margin, y: y, width: innerWidth, height: h) }
        switch place {
        case .above: return at(PageSize.margin)
        case .below: return at(text.isEmpty ? tall - PageSize.margin - h : textArea.y - 2 - h)
        case .over:
            let photos = photoFrame, width = max(photos.width - 20, 20), h = titleHeight(width)
            return Slot(x: photos.x + (photos.width - width) / 2, y: max(photos.y + photos.height - 9 - h, 0), width: width, height: h)
        }
    }

    private var belowTitle: Double { title.isEmpty || place != .above ? PageSize.margin : titleArea.y + titleArea.height + 5 }
    private var photoTop: Double { title.isEmpty || place != .above ? side : max(side, belowTitle) }
    private var textHeight: Double { PageText.height(text, font: appearance.text(textStyle), size: textPoints, width: innerWidth) }

    /// The text is longer than the page has room for; the end is not printed.
    public var textIsCut: Bool { textHeight > textArea.height + 0.001 }

    public var textArea: Slot {
        let h = textHeight, low = tall - PageSize.margin - h, isUnder = place == .below && !title.isEmpty
        // A page without photos reads from the top; otherwise the text sits under the photos, which keep at least 40 mm.
        let y = placed.isEmpty && !isUnder ? belowTitle : max((placed.isEmpty ? PageSize.margin : photoTop + 45) + (isUnder ? titleHeight(innerWidth) + 2 : 0), low)
        return Slot(x: PageSize.margin, y: y, width: innerWidth, height: min(h, tall - PageSize.margin - y))
    }

    public var photoArea: Slot {
        let words = !title.isEmpty && place == .below ? titleArea.y : text.isEmpty ? .infinity : textArea.y
        return Slot(x: side, y: photoTop, width: PageSize.trim - 2 * side, height: max(min(tall - side, words - 5) - photoTop, 40))
    }

    // Captions

    /// Where the words under this photo stand, clear of the edges of the paper.
    public func captionArea(_ i: Int) -> Slot? {
        guard placed[i].slot != .none, let h = placed[i].captionHeight else { return nil }
        let s = placed[i].slot, x = max(s.x, 5)
        // Across both pages there is no paper under it: the words lie on it, as a title can.
        if s.isAcross { return Slot(x: PageSize.margin, y: tall - 9 - h, width: innerWidth, height: h) }
        return Slot(x: x, y: s.y + s.height + 1.5, width: min(s.x + s.width, PageSize.trim - 5) - x, height: h)
    }
    private func captionHeight(_ i: Int, width: Double) -> Double { PageText.height(placed[i].caption ?? "", font: appearance.text(captionStyle), size: captionPoints, width: max(width, 1)) }
    /// White can be read on a photo where the ink of the paper cannot.
    var captionLettering: Lettering {
        let set = appearance.text(captionStyle)
        return isAcross && set.ink == nil ? Lettering(set.font, align: set.align, ink: TextStyle.Colour.white.ink) : set
    }
    /// The caption of a photo that lies across both pages takes no room from it.
    mutating func setCaptionOnPhoto() { placed[0].captionHeight = placed[0].caption?.isEmpty == false ? min(captionHeight(0, width: innerWidth), tall * 0.4) : nil }
    /// The end of it is not printed.
    public func captionIsCut(_ i: Int) -> Bool { captionArea(i).map { captionHeight(i, width: $0.width) > $0.height + 0.001 } ?? false }

    /// Puts a photo into its cell, with its caption under it. `isWhole` keeps the photo's shape.
    mutating func seat(_ i: Int, in cell: Slot, isWhole: Bool) {
        placed[i].captionHeight = nil
        let hasCaption = placed[i].caption?.isEmpty == false
        // Where the cell goes over the edge of the paper the words still end 6 mm before it.
        let over = hasCaption ? max(cell.y + cell.height - (tall - 6), 0) : 0, most = cell.height * 0.4
        var width = cell.width, height = cell.height, words = 0.0
        // A whole photo gets narrower when it gets lower, and its words may need another line then.
        for _ in 0..<(hasCaption ? 5 : 1) {
            if hasCaption {
                let x = cell.x + (cell.width - width) / 2
                words = max(words, min(captionHeight(i, width: min(x + width, PageSize.trim - 5) - max(x, 5)), most))
            }
            height = cell.height - (hasCaption ? words + 1.5 + over : 0)
            guard isWhole else { break }
            width = min(cell.width, height * placed[i].photo.aspect); height = width / placed[i].photo.aspect
        }
        let taken = hasCaption ? words + 1.5 + over : 0
        placed[i].slot = isWhole ? Slot(x: cell.x + cell.width / 2 - width / 2, y: cell.y + (cell.height - taken) / 2 - height / 2, width: width, height: height)
                                 : Slot(x: cell.x, y: cell.y, width: cell.width, height: height)
        if hasCaption { placed[i].captionHeight = words }
    }
    func arrangement(in area: Slot) -> Arrangement {
        let captions = placed.map { $0.caption ?? "" }
        return Arrangement(area: area, count: placed.count, template: template, captions: captions.allSatisfy(\.isEmpty) ? nil : captions + ["\(appearance.text(captionStyle).font) \(captionPoints)"])
    }

    /// How much paper shows around a photo that lies over others, in mm; 0 for all others.
    public func edge(of index: Int) -> Double {
        template != nil && placed[..<index].contains { $0.slot.touches(placed[index].slot) } ? 2.5 : 0
    }

    /// Takes over the positions worked out for the same photos; text or a photo's visible part may have changed since.
    public mutating func take(_ arranged: Page) {
        for i in placed.indices { placed[i].slot = arranged.placed[i].slot; placed[i].captionHeight = arranged.placed[i].captionHeight }
        template = arranged.template; arrangement = arranged.arrangement
    }

    /// On the 264 pages of the gallery with one favourite it gets nearly half as much room again, and the pages stay as full. That it never gets less than
    /// without the mark is not this number's doing: `TreeLayouter` takes no such page.
    private static let favouriteImportance = 2.0

    /// On an automatic page `favourites` get the larger places.
    public func laidOut(by layouter: PageLayouter, favourites: Set<String> = []) async throws -> Page {
        var page = self
        if let chosen = chosenTemplate { page.use(chosen); return page }
        page.template = nil  // chosen for another number of photos
        let area = photoArea
        // A photo with words under it takes a higher cell. How wide it gets is not known yet: about as wide as its share of the page.
        let share = (area.width * area.height / Double(max(placed.count, 1))).squareRoot(), importance = placed.map { favourites.contains($0.id) ? Self.favouriteImportance : 1 }
        func slots(_ wide: [Double]) async throws -> [Slot] {
            let shapes = placed.indices.map { i in placed[i].caption?.isEmpty == false ? wide[i] / (wide[i] / placed[i].photo.aspect + 1.5 + captionHeight(i, width: wide[i])) : placed[i].photo.aspect }
            return try await layouter.slots(aspects: shapes, importance: importance, width: area.width, height: area.height)
                .map { Slot(x: area.x + $0.x, y: area.y + $0.y, width: $0.width, height: $0.height) }
        }
        /// How much paper a photo leaves free beside it in its cell, at most.
        func loss(_ page: Page, _ slots: [Slot]) -> Double { zip(page.placed, slots).map { $1.width - $0.slot.width }.max() ?? 0 }
        func filled(_ page: Page) -> Double { page.placed.reduce(0) { $0 + $1.slot.width * $1.slot.height } }
        let first = try await slots(placed.map { _ in share })
        page.set(first, in: area)
        var cells = first
        // A photo much narrower than that has its words on more lines than its cell has room for, and got smaller. Once more, now that its width is known.
        let lost = loss(page, first)
        if lost > 2 {
            var other = page
            let second = try await slots(page.placed.map(\.slot.width))
            other.set(second, in: area)
            if loss(other, second) < lost - 1, filled(other) > filled(page) * 0.95 { page = other; cells = second }
        }
        page.raise(in: cells)
        return page
    }

    /// A photo wider than was planned needs fewer lines for its words, and in the middle of its cell it would lie clearly lower than the photo beside it:
    /// then the paper that is left goes under its words. A little is not seen, and a photo alone on its page has nothing beside it.
    private mutating func raise(in cells: [Slot]) {
        guard placed.count > 1 else { return }
        for (i, cell) in cells.enumerated() where placed[i].captionHeight != nil && placed[i].slot.y - cell.y > 3 { placed[i].slot.y = cell.y }
    }

    private var chosenTemplate: LayoutTemplate? { template == nil ? nil : LayoutTemplate.all(for: placed.count).first { $0.id == template } }
    private mutating func use(_ chosen: LayoutTemplate) {
        let area = photoArea
        template = chosen.id
        var whole = self
        whole.border = .none
        set(chosen.slots(in: chosen.isFull ? whole.photoArea : area, gap: PageSize.gap), in: area)
    }
    mutating func set(_ slots: [Slot], in area: Slot) {
        for (i, slot) in slots.enumerated() { seat(i, in: slot, isWhole: template == nil && placed[i].caption?.isEmpty == false) }
        arrangement = arrangement(in: area)
    }

    /// Arranges the page at once if it needs it: with its chosen layout, or else the ready-made one that crops the photos least.
    /// shortcut: with more than 25 photos there is no ready-made layout and the page waits for the automatic one.
    /// `onlyChosen` leaves a page without a chosen layout as it is.
    mutating func arrangeAtOnce(keepingOrder: Bool, onlyChosen: Bool = false) {
        guard needsLayout else { return }
        if let chosenTemplate { return use(chosenTemplate) }
        if onlyChosen { return }
        guard let best = LayoutTemplate.best(for: placed.map(\.photo), in: photoArea, keepingOrder: keepingOrder) else { return }
        placed = best.order.map { placed[$0] }
        use(best.template)
    }
}
