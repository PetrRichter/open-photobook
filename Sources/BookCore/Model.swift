import Foundation

/// A photo as the book knows it: a reference into the photo library, never a copy.
public struct Photo: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let width: Int
    public let height: Int
    public let date: Date
    public var aspect: Double { Double(max(width, 1)) / Double(max(height, 1)) }

    public init(id: String, width: Int, height: Int, date: Date) {
        self.id = id; self.width = width; self.height = height; self.date = date
    }
}

/// Which part of a cropped photo shows: 0 is its left or top edge, 1 its right or bottom edge.
public struct Focus: Codable, Hashable, Sendable {
    public let x, y: Double
    /// 1 shows as much as the slot can hold, 4 a quarter of its width.
    public let zoom: Double
    public init(x: Double, y: Double, zoom: Double = 1) {
        self.x = min(max(x, 0), 1); self.y = min(max(y, 0), 1); self.zoom = min(max(zoom, 1), 4)
    }
    public static let middle = Focus(x: 0.5, y: 0.5)

    // Written by hand because files without a zoom have to open, and to stay as they are.
    private enum Key: CodingKey { case x, y, zoom }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        self.init(x: try c.decode(Double.self, forKey: .x), y: try c.decode(Double.self, forKey: .y),
                  zoom: try c.decodeIfPresent(Double.self, forKey: .zoom) ?? 1)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(x, forKey: .x); try c.encode(y, forKey: .y)
        if zoom != 1 { try c.encode(zoom, forKey: .zoom) }
    }
}

/// A rectangle in millimetres, measured from the top left of the trimmed page.
public struct Slot: Codable, Hashable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public static let none = Slot(x: 0, y: 0, width: 0, height: 0)
    public func grown(_ edge: Double) -> Slot { Slot(x: x - edge, y: y - edge, width: width + 2 * edge, height: height + 2 * edge) }

    func touches(_ s: Slot) -> Bool { x < s.x + s.width - 0.01 && s.x < x + width - 0.01 && y < s.y + s.height - 0.01 && s.y < y + height - 0.01 }

    /// Where a picture of this shape lies so that it covers the whole slot; what sticks out is cropped.
    public func covered(byAspect aspect: Double, focus: Focus? = nil) -> Slot {
        let focus = focus ?? .middle
        let w = max(width, height * aspect) * focus.zoom, h = w / aspect
        return Slot(x: x - (w - width) * focus.x, y: y - (h - height) * focus.y, width: w, height: h)
    }
}

public struct Placed: Codable, Hashable, Identifiable, Sendable {
    public var photo: Photo
    public var slot: Slot
    /// The visible part someone chose. Nobody has when it is nil; what shows then says `shown`.
    public var focus: Focus?
    public var caption: String?
    /// What the caption takes under the photo, in mm.
    var captionHeight: Double?
    /// What the photo shows; nil when nobody has looked yet, as in books saved before there was this.
    public internal(set) var subject: PhotoSubject?
    public var id: String { photo.id }

    /// Enough of the photo is hidden to be worth moving it.
    public var isCropped: Bool {
        let whole = slot.covered(byAspect: photo.aspect, focus: focus)
        return whole.width > slot.width * 1.01 || whole.height > slot.height * 1.01
    }

    /// How many of the photo's pixels are printed on an inch.
    public var dpi: Double { Double(photo.width) / (slot.covered(byAspect: photo.aspect, focus: focus).width / 25.4) }
    /// Likely to look soft in print, on the app's own page. `PrintFormat.sharpness` says how it is in another book.
    public var isSoft: Bool { dpi < PrintProduct.softDpi }
}

public struct Page: Codable, Hashable, Identifiable, Sendable {
    public enum Style: String, Codable, Sendable { case month, normal }
    /// White space around the photos.
    public enum Border: String, Codable, Sendable, CaseIterable { case none, thin, wide }
    public let id: UUID
    public var style: Style
    public var title: String
    public var text: String
    public var placed: [Placed]
    public var border = Border.thin
    /// The chosen `LayoutTemplate`; nil is the automatic layout, which does not crop the photos.
    public var template: String?
    /// nil is white, as in books saved before there was a choice.
    public var look: Look?
    public var appearance: Look { look ?? .white }
    /// `over`: at the lower edge of the photos, on them.
    public enum TitlePlace: String, Codable, Sendable, CaseIterable { case above, below, over }
    public var titlePlace: TitlePlace?
    public var titleStyle: TextStyle?, textStyle: TextStyle?
    /// For all captions of the page.
    public var captionStyle: TextStyle?
    /// From the lowest to the uppermost; nil when there are none. Change them with `put`.
    public internal(set) var notes: [Note]?
    /// In mm for a page `PageSize.trim` wide; nil is a square page, as in books saved before there were others. `YearBook` keeps it the same on all pages.
    public internal(set) var height: Double?
    /// The photo that was laid across this page and the one to its right; nil in books saved before there was this. Whether it does now, says `laidAcross`.
    public internal(set) var across: String?
    /// What the current slots were worked out for. `captions` are all texts under the photos and how they are set; nil when there are none.
    struct Arrangement: Codable, Hashable, Sendable { let area: Slot, count: Int, template: String?; var captions: [String]? }
    var arrangement: Arrangement?

    public init(style: Style = .normal, title: String = "", text: String = "", photos: [Photo] = []) {
        id = UUID()
        self.style = style; self.title = title; self.text = text
        placed = photos.map { Placed(photo: $0, slot: .none) }
    }

    /// An empty page that looks like the one before it.
    init(id: UUID, like neighbour: Page?) {
        self.id = id
        style = .normal; title = ""; text = ""; placed = []
        border = neighbour?.border ?? .thin
        height = neighbour?.height
        dress(like: neighbour)
    }

    /// The look and the fonts of another page. Each page keeps its sizes: a month's first title is larger than the others.
    mutating func dress(like other: Page?) {
        func style(_ theirs: TextStyle?, _ mine: TextStyle?) -> TextStyle? {
            var new = theirs ?? TextStyle()
            new.size = mine?.size
            return new == TextStyle() ? nil : new
        }
        look = other?.look
        titleStyle = style(other?.titleStyle, titleStyle); textStyle = style(other?.textStyle, textStyle); captionStyle = style(other?.captionStyle, captionStyle)
    }

    /// True when the slots no longer fit the page: photos came or went, text, border or template changed,
    /// or a swap put a photo into a slot of another shape (templates crop, so there it is fine).
    public var needsLayout: Bool {
        if placed.isEmpty { return false }
        return arrangement != arrangement(in: photoArea) || placed.contains { $0.slot == .none || template == nil && abs($0.slot.width / $0.slot.height / $0.photo.aspect - 1) > 0.05 }
    }
}

/// One month of a year's book. A photo is on one page or in the tray, never in two places.
public struct MonthBook: Codable, Hashable, Sendable {
    public let year: Int
    public let month: Int
    public var pages: [Page] = []
    /// The tray: photos left out of the book that can be put back.
    public var aside: [Photo] = [] { didSet { if kept != nil { keepOnly(aside) }; if leftOut != nil || byHand != nil { trayChanged() } } }
    /// What photos of the tray had on their page, by their ids: they have it again when they are put back. nil when none had anything, as in books saved before there was this.
    public internal(set) var kept: [String: Kept]?
    public struct Kept: Codable, Hashable, Sendable { public var caption: String?; public var focus: Focus? }
    /// How many pages somebody wished for this chapter alone; nil leaves it to the photos, or to the wish for the whole book (`Cover.length`).
    public var length: Int?
    /// Photos of the tray that the app left there by itself, by their ids, and why. nil when there are none, as in books saved before there was this.
    public internal(set) var leftOut: LeftOut?
    /// `weaker`: the pages that were wished for had no room; they come back when more are. `useful`: receipts, documents and the like.
    public struct LeftOut: Codable, Hashable, Sendable { public internal(set) var weaker, useful: [String]? }
    /// Photos that a hand put on their page: a wish for fewer pages leaves them there. nil when there are none, as in books saved before there was this.
    public internal(set) var byHand: [String]?

    public init(year: Int, month: Int) { self.year = year; self.month = month }

    public func page(of photoID: String) -> Page? { pages.first { $0.placed.contains { $0.id == photoID } } }

    private func position(_ id: String) -> (page: Int, slot: Int)? {
        for (p, page) in pages.enumerated() {
            if let s = page.placed.firstIndex(where: { $0.id == id }) { return (p, s) }
        }
        return nil
    }

    /// Photos that are on no page any more go to the tray, each with its caption and the visible part somebody chose. `across`: the one that lay across both pages; what was chosen
    /// for both fits no other place.
    mutating func putAside(_ photos: [Placed], across: String? = nil) {
        aside += photos.map(\.photo)
        for one in photos { keep(Kept(caption: one.caption, focus: one.id == across ? nil : one.focus), for: one.id) }
    }
    /// Only for a photo of the tray.
    mutating func keep(_ new: Kept?, for id: String) {
        guard aside.contains(where: { $0.id == id }) else { return }
        var all = kept ?? [:]
        all[id] = new.flatMap { $0.caption == nil && $0.focus == nil ? nil : $0 }
        kept = all.isEmpty ? nil : all
    }
    private mutating func keepOnly(_ photos: [Photo]) {
        guard let old = kept else { return }
        let ids = Set(photos.map(\.id)), rest = old.filter { ids.contains($0.key) }
        if rest.count != old.count { kept = rest.isEmpty ? nil : rest }
    }

    /// What left the tray is there no longer because of the app, and what lies in it is on no page.
    private mutating func trayChanged() {
        let ids = Set(aside.map(\.id))
        leaveOut(weaker: leftOut?.weaker ?? [], useful: leftOut?.useful ?? [])
        if let hand = byHand, hand.contains(where: ids.contains) { let rest = hand.filter { !ids.contains($0) }; byHand = rest.isEmpty ? nil : rest }
    }
    /// Remembers of the tray's photos those that the app left there by itself.
    mutating func leaveOut(weaker: [String], useful: [String]) {
        let ids = Set(aside.map(\.id)), new = LeftOut(weaker: weaker.filter(ids.contains), useful: useful.filter(ids.contains))
        func some(_ all: [String]?) -> [String]? { all.flatMap { $0.isEmpty ? nil : $0 } }
        let kept = LeftOut(weaker: some(new.weaker), useful: some(new.useful))
        leftOut = kept.weaker == nil && kept.useful == nil ? nil : kept
    }
    /// A hand has put it on one of these pages.
    mutating func putByHand(_ id: String) { if page(of: id) != nil, byHand?.contains(id) != true { byHand = (byHand ?? []) + [id] } }
    mutating func forgetHand(_ id: String) { if let hand = byHand, hand.contains(id) { byHand = hand.count == 1 ? nil : hand.filter { $0 != id } } }

    // Every edit returns the pages whose photos need a new layout.

    @discardableResult
    public mutating func remove(_ photoID: String) -> Set<UUID> {
        guard let at = position(photoID) else { return [] }
        putAside([pages[at.page].placed[at.slot]], across: across(on: pages[at.page].id))
        pages[at.page].placed.remove(at: at.slot)
        if pages[at.page].across == photoID { pages[at.page].across = nil }
        return [pages[at.page].id]
    }

    /// nil leaves the visible part to the app.
    public mutating func setFocus(_ photoID: String, _ focus: Focus?) {
        guard let at = position(photoID) else { return }
        pages[at.page].placed[at.slot].focus = focus
    }

    @discardableResult
    public mutating func setLayout(_ pageID: UUID, template: String?, border: Page.Border) -> Set<UUID> {
        guard let at = pages.firstIndex(where: { $0.id == pageID }),
              pages[at].template != template || pages[at].border != border else { return [] }
        pages[at].template = template
        pages[at].border = border
        return [pageID]
    }

    @discardableResult
    public mutating func addPage(after pageID: UUID?) -> UUID {
        let at = pages.firstIndex { $0.id == pageID }.map { $0 + 1 } ?? pages.count
        let page = Page(id: UUID(), like: at > 0 ? pages[at - 1] : nil)
        pages.insert(page, at: at)
        return page.id
    }
    /// Two empty pages after the double page this one is on, so that all others stay as they face each other. Returns the left one.
    @discardableResult
    public mutating func addSpread(after pageID: UUID) -> UUID? {
        let end = blankEnd
        guard let place = (pages + (end.map { [$0] } ?? [])).firstIndex(where: { $0.id == pageID }) else { return nil }
        if let end { pages.append(end) }  // away from the end of the month it is a page like any other
        let at = place - place % 2 + 2, new = [Page(id: UUID(), like: pages[at - 1]), Page(id: UUID(), like: pages[at - 1])]
        pages.insert(contentsOf: new, at: at)
        dropBlankEnd()
        return new[0].id
    }

    /// Puts a page where another one is; the pages in between move up or down.
    public mutating func movePage(_ pageID: UUID, to target: UUID) {
        guard let from = pages.firstIndex(where: { $0.id == pageID }), let to = pages.firstIndex(where: { $0.id == target }) else { return }
        pages.insert(pages.remove(at: from), at: to)
    }

    /// Moves a double page to where another one is. Both are named by their left page; the others stay as they were made.
    public mutating func moveSpread(_ spread: UUID, to target: UUID) {
        var pairs = stride(from: 0, to: pages.count, by: 2).map { Array(pages[$0..<min($0 + 2, pages.count)]) }
        guard let from = pairs.firstIndex(where: { $0[0].id == spread }), let to = pairs.firstIndex(where: { $0[0].id == target }) else { return }
        // Away from the end of the month its empty page is a page like any other.
        if let blankEnd { pairs[pairs.count - 1].append(blankEnd) }
        pairs.insert(pairs.remove(at: from), at: to)
        pages = pairs.flatMap { $0 }
        dropBlankEnd()
    }

    /// Returns the page if its photos need more or less room now.
    @discardableResult
    public mutating func setText(_ pageID: UUID, title: String? = nil, text: String? = nil) -> Set<UUID> {
        guard let at = pages.firstIndex(where: { $0.id == pageID }) else { return [] }
        let area = pages[at].photoArea
        if let title { pages[at].title = title }
        if let text { pages[at].text = text }
        return pages[at].photoArea == area ? [] : [pageID]
    }

    @discardableResult
    public mutating func setLook(_ look: Look, on pageID: UUID) -> Set<UUID> {
        guard let at = pages.firstIndex(where: { $0.id == pageID }) else { return [] }
        pages[at].look = look
        return pages[at].needsLayout ? [pageID] : []
    }

    /// Returns the pages where the other font needs more or less room.
    @discardableResult
    public mutating func setLook(_ look: Look) -> Set<UUID> {
        for i in pages.indices { pages[i].look = look }
        return Set(pages.filter(\.needsLayout).map(\.id))
    }

    public mutating func deletePage(_ pageID: UUID) {
        guard let at = pages.firstIndex(where: { $0.id == pageID }) else { return }
        putAside(pages[at].placed, across: across(on: pageID))
        pages.remove(at: at)
    }
    /// Both pages of the double page this one is on go, and their photos to the tray.
    public mutating func deleteSpread(_ pageID: UUID) {
        guard let place = yearPages([self]).firstIndex(where: { $0.id == pageID }) else { return }
        let left = place - place % 2, gone = Array(pages[left..<min(left + 2, pages.count)]), across = across(on: pageID)
        for page in gone { putAside(page.placed, across: across) }
        pages.removeSubrange(left..<left + gone.count)
    }
}
