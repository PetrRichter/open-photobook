import Foundation

// One photo across a double page. The book only remembers which one was laid so (`Page.across`, on the left page); its place on that page alone stays as it is.
// Whether it lies across, and what the two pages look like then, is worked out here and nowhere else: `pages` and `Spread.left` are what is edited,
// `shownPages`, `Spread.shown` and `YearBook.shownPage` what is drawn, printed and checked. Never put a shown page back into the book.

extension Slot {
    /// Over both pages. Nothing else, not even a side of the cover, is much wider than a page.
    var isAcross: Bool { width > 1.5 * PageSize.trim }
    /// Where the fold runs under a photo that lies across: it reaches equally far on both pages.
    var fold: Double { x + width / 2 }
}

extension Page {
    /// A photo lies over this page and the one beside it. Only true for a page as it is shown.
    public var isAcross: Bool { placed.first?.slot.isAcross ?? false }
    /// The paper its photos can lie on, counted from its own corner: the page, or both pages.
    public var ground: Slot {
        guard let slot = placed.first?.slot, slot.isAcross else { return Slot(x: 0, y: 0, width: PageSize.trim, height: tall) }
        return Slot(x: slot.fold < PageSize.trim / 2 ? -PageSize.trim : 0, y: 0, width: 2 * PageSize.trim, height: tall)
    }

    /// Its photo shows on this page alone again, with a first crop for its place there.
    public mutating func endAcross() {
        guard across != nil else { return }
        across = nil
        for i in placed.indices { placed[i].focus = nil }
    }
    /// The same for a photo that does not lie across any more, because the pages have changed: it will not do so again by itself. Every crop stays.
    public mutating func forgetAcross() { across = nil }
}

extension MonthBook {
    /// The photo that lies over this page and the one beside it.
    func across(on pageID: UUID) -> String? {
        let pages = yearPages([self])
        guard let at = pages.firstIndex(where: { $0.id == pageID }) else { return nil }
        return laidAcross(pages[at - at % 2], pages[at - at % 2 + 1])?.left.across
    }
}

/// Two pages that lie open together, as they show while the left one's photo lies across; nil when it does not. That takes a photo that was laid so, alone on
/// a left page, and a right page without photos. Wherever pages were moved or photos came in between, it simply shows on its page again.
/// Title and text need paper: they wait in the book. Notes and the photo's caption lie on it.
func laidAcross(_ left: Page, _ right: Page) -> (left: Page, right: Page)? {
    guard let id = left.across, left.placed.count == 1, left.placed[0].id == id, right.placed.isEmpty else { return nil }
    func half(_ page: Page, _ photo: Placed, from x: Double) -> Page {
        var page = page, photo = photo
        page.title = ""; page.text = ""; page.border = .none
        photo.slot = Slot(x: x, y: 0, width: 2 * PageSize.trim, height: page.tall).grown(PageSize.bleed)
        page.placed = [photo]
        page.setCaptionOnPhoto()
        // No layout is waited for.
        page.template = "across"; page.arrangement = page.arrangement(in: page.photoArea)
        return page
    }
    let first = half(left, left.placed[0], from: 0)
    // Both halves are cropped by the same number, not by two that were worked out alike.
    var other = left.placed[0]
    other.focus = first.placed[0].shown; other.caption = nil
    return (first, half(right, other, from: -PageSize.trim))
}

/// The pages as they are drawn and printed. The first one is a left page.
public func shownPages(_ pages: [Page]) -> [Page] {
    var shown = pages
    for i in stride(from: 0, to: pages.count - 1, by: 2) where pages[i].across != nil {
        if let pair = laidAcross(pages[i], pages[i + 1]) { shown[i] = pair.left; shown[i + 1] = pair.right }
    }
    return shown
}

extension Spread {
    private var pair: (left: Page, right: Page)? { if let left, let right, left.across != nil { laidAcross(left, right) } else { nil } }
    public var isAcross: Bool { pair != nil }
    /// One of its two pages as it is drawn.
    public func shown(_ page: Page) -> Page { pair.map { page.id == $0.left.id ? $0.left : $0.right } ?? page }
}

extension YearBook {
    /// The two pages that lie open together there, as they are in the book.
    public func openPages(with id: UUID) -> (left: Page, right: Page)? {
        for book in months {
            let pages = yearPages([book])
            if let at = pages.firstIndex(where: { $0.id == id }) { return (pages[at - at % 2], pages[at - at % 2 + 1]) }
        }
        return nil
    }
    /// Whether a photo lies over this page and the one beside it.
    public func isAcross(_ id: UUID) -> Bool { openPages(with: id).map { laidAcross($0.left, $0.right) != nil } ?? false }
    /// A page as it is drawn.
    public func shownPage(_ id: UUID) -> Page? {
        guard let pages = openPages(with: id) else { return nil }
        let shown = laidAcross(pages.left, pages.right) ?? pages
        return shown.left.id == id ? shown.left : shown.right
    }
    /// How other versions of some pages would show. Where a photo lies across, now or then, the page beside is there too.
    public func shown(with changed: [UUID: Page]) -> [UUID: Page] {
        var all = changed
        for spread in spreads {
            guard let left = spread.left, let right = spread.right, changed[left.id] != nil || changed[right.id] != nil else { continue }
            let new = (left: changed[left.id] ?? left, right: changed[right.id] ?? right), pair = laidAcross(new.left, new.right)
            if pair == nil, !spread.isAcross { continue }
            all[left.id] = (pair ?? new).left; all[right.id] = (pair ?? new).right
        }
        return all
    }

    /// Lays a photo of this page across the double page. The others of both pages go to the tray. Returns the page if it waits for a layout of its own,
    /// for the day the photo no longer lies across.
    @discardableResult
    public mutating func layAcross(_ photoID: String, of pageID: UUID) -> Set<UUID> {
        guard let (left, right) = openPages(with: pageID), laidAcross(left, right) == nil, var mine = page(pageID)?.placed.first(where: { $0.id == photoID }) else { return [] }
        let others = (left.placed + right.placed).filter { $0.id != photoID }, isAlone = left.placed.map(\.id) == [photoID]
        mine.focus = nil  // chosen for a place of another shape
        if !isAlone { mine.slot = .none; mine.captionHeight = nil }
        change(left.id) { page in
            page.placed = [mine]; page.across = photoID
            if !isAlone { page.template = nil }
            page.fitAtOnce()
        }
        if !right.placed.isEmpty { change(right.id) { $0.placed = [] } }
        if !others.isEmpty { edit(monthOf: left.id) { $0.putAside(others) } }
        return page(left.id)?.needsLayout == true ? [left.id] : []
    }
    /// A visible part that was chosen for both pages fits no place on one: photos that lay across in `old` and do not any more show whole again, or as the app chooses.
    /// Only where they still have the same crop; one that was chosen since stays.
    public mutating func forgetCrops(since old: YearBook) {
        for before in old.months.lazy.flatMap(\.pages) {
            guard let id = before.across, let focus = before.placed.first?.focus, old.isAcross(before.id), let now = page(of: id), !isAcross(now.id) else { continue }
            edit(monthOf: now.id) { month in if month.page(of: id)?.placed.first(where: { $0.id == id })?.focus == focus { month.setFocus(id, nil) } }
        }
    }
    /// The photo goes back to the left page. `pageID` is either of the two.
    @discardableResult
    public mutating func endAcross(_ pageID: UUID) -> Set<UUID> {
        guard let left = openPages(with: pageID)?.left, isAcross(pageID) else { return [] }
        change(left.id) { $0.endAcross(); $0.fitAtOnce() }
        return page(left.id)?.needsLayout == true ? [left.id] : []
    }
}
