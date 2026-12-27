import CoreText
import Foundation

/// The page as the app works with it: Saal's "28x28", of which a finished page is 27 x 27 cm. For other books only the files are larger or
/// smaller (`PrintFormat.scale`).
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
}

public enum PageText {
    public static let mmPerPoint = 25.4 / 72
    public static func titleSize(_ style: Page.Style) -> Double { style == .month ? 44 : 17 }
    public static let textSize = 11.0

    static func attributed(_ string: String, font: String, size: Double, ink: Look.Ink = Look.white.ink) -> CFAttributedString {
        let attributes: [CFString: Any] = [kCTFontAttributeName: Fonts.named(font, size),
                          kCTForegroundColorAttributeName: CGColor(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: 1)]
        return CFAttributedStringCreate(nil, string as CFString, attributes as CFDictionary)
    }

    static func height(_ string: String, font: String, size: Double, width: Double) -> Double {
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
    var innerWidth: Double { PageSize.trim - 2 * PageSize.margin }

    public var titleArea: Slot {
        let h = PageText.height(title, font: appearance.titleFont, size: PageText.titleSize(style), width: innerWidth)
        return Slot(x: PageSize.margin, y: PageSize.margin, width: innerWidth, height: h)
    }

    private var belowTitle: Double { title.isEmpty ? PageSize.margin : titleArea.y + titleArea.height + 5 }
    /// Borderless photos run past the cut edge into the bleed.
    private var side: Double { switch border { case .none: -PageSize.bleed; case .thin: PageSize.margin; case .wide: PageSize.wideMargin } }
    private var photoTop: Double { title.isEmpty ? side : max(side, belowTitle) }
    private var textHeight: Double { PageText.height(text, font: appearance.textFont, size: PageText.textSize, width: innerWidth) }

    /// The text is longer than the page has room for; the end is not printed.
    public var textIsCut: Bool { textHeight > textArea.height + 0.001 }

    public var textArea: Slot {
        let h = textHeight
        // A page without photos reads from the top; otherwise the text sits under the photos, which keep at least 40 mm.
        let y = placed.isEmpty ? belowTitle : max(photoTop + 45, PageSize.trim - PageSize.margin - h)
        return Slot(x: PageSize.margin, y: y, width: innerWidth, height: min(h, PageSize.trim - PageSize.margin - y))
    }

    public var photoArea: Slot {
        let bottom = text.isEmpty ? PageSize.trim - side : min(PageSize.trim - side, textArea.y - 5)
        return Slot(x: side, y: photoTop, width: PageSize.trim - 2 * side, height: max(bottom - photoTop, 40))
    }

    /// Takes over the positions worked out for the same photos; text or a photo's visible part may have changed since.
    public mutating func take(_ arranged: Page) {
        for i in placed.indices { placed[i].slot = arranged.placed[i].slot }
        template = arranged.template; arrangement = arranged.arrangement
    }

    public func laidOut(by layouter: PageLayouter) async throws -> Page {
        var page = self
        if let chosen = chosenTemplate { page.use(chosen); return page }
        page.template = nil  // chosen for another number of photos
        let area = photoArea
        page.set(try await layouter.slots(aspects: placed.map(\.photo.aspect), width: area.width, height: area.height)
            .map { Slot(x: area.x + $0.x, y: area.y + $0.y, width: $0.width, height: $0.height) }, in: area)
        return page
    }

    private var chosenTemplate: LayoutTemplate? { template == nil ? nil : LayoutTemplate.all(for: placed.count).first { $0.id == template } }
    private mutating func use(_ chosen: LayoutTemplate) {
        let area = photoArea
        template = chosen.id
        set(chosen.slots(in: area, gap: PageSize.gap), in: area)
    }
    private mutating func set(_ slots: [Slot], in area: Slot) {
        for (i, slot) in slots.enumerated() { placed[i].slot = slot }
        arrangement = Arrangement(area: area, count: placed.count, template: template)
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
