import Foundation

/// A part of the year with a file of its own. Only an `OwnBook` has a `name`.
public enum YearPart: Hashable, Sendable { case cover, month(Int), name }

/// Where a dragged photo lands.
public enum DropTarget: Hashable, Sendable {
    /// Changes places with this photo.
    case swap(String)
    /// Takes this photo's place; that one becomes loose.
    case replace(String)
    case add(UUID)
    case loose(Int)
    case cover(Cover.Side)
}

public enum LookTarget: Hashable, Sendable { case page(UUID), month(Int) }

/// Two pages that lie open together, or the cover.
public struct Spread: Hashable, Identifiable, Sendable {
    /// The left page's id, so a spread keeps it while its pages are edited and when it moves.
    public let id: UUID
    /// nil is the cover.
    public let month: Int?
    /// The title of the trip these pages belong to.
    public let trip: String?
    public let left, right: Page?
    /// 0 is the cover, 1 the first pages.
    public let number: Int
    /// The numbers of its pages; those that are printed, when the book has page numbers.
    public let leftNumber: Int
    public var rightNumber: Int { leftNumber + 1 }
}

/// What happened while a month was filled, in this order.
public enum FillEvent: Hashable, Sendable {
    case lookedAt(Photo)
    case leftOut(Photo, twinOf: Photo)
    case placed(Photo, page: UUID)
}

/// One year's book: the cover and its months. A photo is on one page or in one tray of the whole year.
/// An `OwnBook` is one too: its number takes the place of the year, its chapters those of the months.
public struct YearBook: Hashable, Sendable {
    public var cover: Cover
    /// In order. A month that was never filled is missing; one whose pages were all deleted still has its tray.
    public var months: [MonthBook]
    /// Files that exist but cannot be read. Nothing changes them.
    public let unreadable: Set<YearPart>
    public var year: Int { cover.year }
    /// nil for a year.
    public internal(set) var own: OwnBook?

    public init(cover: Cover, months: [MonthBook] = [], unreadable: Set<YearPart> = [], own: OwnBook? = nil) {
        self.cover = cover; self.months = months; self.unreadable = unreadable; self.own = own
    }
    /// The cover as long as nobody changes it.
    private var plainCover: Cover {
        var plain = Cover(year: year, name: own?.name, months: months)
        // Where it is printed, and with which numbers, is no change to the cover.
        plain.product = cover.product; plain.template = cover.template; plain.knowsHeight = cover.knowsHeight; plain.pageNumbers = cover.pageNumbers
        return plain
    }
    /// Nor is what the photo on it shows.
    private func isPlain(_ cover: Cover) -> Bool {
        var a = cover, b = plainCover
        a.front?.subject = nil; b.front?.subject = nil
        return a == b
    }

    // MARK: Looking things up

    public func month(_ number: Int) -> MonthBook? { months.first { $0.month == number } }
    /// All pages as they are printed, with the empty ones that fill up a month.
    public var pages: [Page] { yearPages(months) }
    public func page(_ id: UUID) -> Page? {
        for book in months { if let page = book.pages.first(where: { $0.id == id }) { return page } }
        return months.lazy.compactMap(\.blankEnd).first { $0.id == id }
    }
    public func page(of photoID: String) -> Page? { months.lazy.compactMap { $0.page(of: photoID) }.first }

    /// The cover, then the double pages; a month starts on a left page.
    public var spreads: [Spread] {
        var all = [Spread(id: fixedID(year: year, month: 0), month: nil, trip: nil, left: nil, right: nil, number: 0, leftNumber: 0)]
        let first = firstNumber
        for book in months {
            let pages = yearPages([book])
            var trip: String?
            for i in stride(from: 0, to: pages.count, by: 2) {
                let titles = pages[i...i + 1].filter { $0.style == .normal && !$0.title.isEmpty }.map(\.title)
                all.append(Spread(id: pages[i].id, month: book.month, trip: titles.first ?? trip, left: pages[i], right: pages[i + 1], number: all.count, leftNumber: first + 2 * (all.count - 1)))
                trip = titles.last ?? trip
            }
        }
        return all
    }

    // MARK: Editing. Every edit returns the pages whose photos need a new layout.

    /// `MonthBook`'s edits on the month this page is in. The empty page at the end of a month is kept once something is on it.
    @discardableResult
    public mutating func edit<Result>(monthOf pageID: UUID, _ change: (inout MonthBook) -> Result) -> Result? {
        guard let at = months.firstIndex(where: { $0.pages.contains { $0.id == pageID } || $0.blankEnd?.id == pageID }) else { return nil }
        if let blank = months[at].blankEnd, blank.id == pageID { months[at].pages.append(blank) }
        defer { months[at].dropBlankEnd() }
        return change(&months[at])
    }

    /// The same for a month that may not be in the book yet. nil when its file cannot be read.
    @discardableResult
    public mutating func edit<Result>(month number: Int, _ change: (inout MonthBook) -> Result) -> Result? {
        guard numbers.contains(number), !unreadable.contains(.month(number)) else { return nil }
        let at = months.firstIndex { $0.month >= number } ?? months.count, height = pageHeight
        if at == months.count || months[at].month != number { months.insert(MonthBook(year: year, month: number), at: at) }
        defer { if months[at].isEmpty { months.remove(at: at) } else { months[at].fit(height) } }
        return change(&months[at])
    }

    @discardableResult
    public mutating func setLook(_ look: Look, on target: LookTarget) -> Set<UUID> {
        switch target {
        case .page(let id): edit(monthOf: id) { $0.setLook(look, on: id) } ?? []
        case .month(let number): edit(month: number) { $0.setLook(look) } ?? []
        }
    }

    /// Within its month: puts a page where another one is.
    public mutating func movePage(_ id: UUID, to target: UUID) {
        edit(monthOf: id) { book in
            if let last = book.pages.last, target == book.blankEnd?.id { book.movePage(id, to: last.id) } else { book.movePage(id, to: target) }
        }
    }
    /// Within its month: puts a double page where another one is.
    public mutating func moveSpread(_ id: UUID, to target: UUID) { edit(monthOf: id) { $0.moveSpread(id, to: target) } }

    // MARK: Dropping a photo

    /// The dropping rule: the middle of a photo swaps, or replaces it when the dragged photo is loose; near its edge, or on
    /// free paper, adds. On its own page a photo can only swap. `x` and `y` are millimetres from the top left of the trimmed page.
    /// Ask the book as it was before the drag, not the preview, or the answer flickers.
    public func dropTarget(for photoID: String, x: Double, y: Double, on pageID: UUID) -> DropTarget? {
        guard let page = page(pageID) else { return nil }
        // A photo across both pages is taken from either of them, and nothing joins it there.
        if let there = page.placed.first ?? openPages(with: pageID)?.left.placed.first, isAcross(pageID) {
            return there.id == photoID ? nil : self.page(of: photoID) == nil ? .replace(there.id) : .swap(there.id)
        }
        let isHome = page.placed.contains { $0.id == photoID }
        for placed in page.placed.reversed() where placed.id != photoID {  // the uppermost first
            let s = placed.slot, fromSide = min(x - s.x, s.x + s.width - x), fromTop = min(y - s.y, s.y + s.height - y)
            if fromSide < 0 || fromTop < 0 { continue }
            if isHome || fromSide >= min(s.width * 0.2, 25) && fromTop >= min(s.height * 0.2, 25) {
                return self.page(of: photoID) == nil ? .replace(placed.id) : .swap(placed.id)
            }
        }
        return isHome ? nil : .add(pageID)
    }

    /// Puts a photo there, taking it from wherever it was in the year. A page that gets a photo is arranged at once;
    /// the pages returned lost one, or have too many for a ready-made layout, and wait for the automatic one.
    @discardableResult
    public mutating func drop(_ photo: Photo, on target: DropTarget) -> Set<UUID> {
        let touched = move(photo, to: target)
        return Set(changed(touched).filter(\.needsLayout).map(\.id))
    }

    /// The pages a drop would change, exactly as `drop` leaves them. Fast enough for every move of the pointer.
    /// Empty when nothing would change, and for the cover.
    public func preview(dropping photo: Photo, on target: DropTarget) -> [Page] {
        var after = self
        let touched = after.move(photo, to: target)
        return after.changed(touched)
    }

    private func changed(_ ids: Set<UUID>) -> [Page] { months.flatMap { $0.pages.filter { ids.contains($0.id) } } }

    private mutating func move(_ photo: Photo, to target: DropTarget) -> Set<UUID> {
        switch target {
        case .cover(let side):
            if !unreadable.contains(.cover) { cover.setPhoto(photo, on: side) }
            return []
        case .loose(let number):
            guard numbers.contains(number), !unreadable.contains(.month(number)) else { return [] }
            if page(of: photo.id) == nil, month(number)?.aside.contains(where: { $0.id == photo.id }) == true { return [] }
            let old = lift(photo.id)
            edit(month: number) { $0.aside.append(photo) }
            return old.pages
        case .add(let id):
            guard let page = page(id), !page.placed.contains(where: { $0.id == photo.id }) else { return [] }
            let old = lift(photo.id)
            change(id) { $0.placed.append(Placed(photo: photo, slot: .none, focus: old.placed?.focus, caption: old.placed?.caption, subject: old.placed?.subject)); $0.arrangeAtOnce(keepingOrder: false) }
            return old.pages.union([id])
        case .replace(let other):
            guard photo.id != other, let page = page(of: other), let theirs = page.placed.first(where: { $0.id == other }) else { return [] }
            let old = lift(photo.id), copies = lift(other, except: page.id).pages
            change(page.id) { $0.exchange([other: Placed(photo: photo, slot: .none, focus: old.placed?.focus, caption: old.placed?.caption, subject: old.placed?.subject)]) }
            edit(monthOf: page.id) { $0.aside.append(theirs.photo) }
            return old.pages.union(copies).union([page.id])
        case .swap(let other):
            guard photo.id != other, let there = page(of: other), let theirs = there.placed.first(where: { $0.id == other }) else { return [] }
            guard let here = there.placed.contains(where: { $0.id == photo.id }) ? there : page(of: photo.id),
                  let mine = here.placed.first(where: { $0.id == photo.id }) else { return move(photo, to: .replace(other)) }
            let copies = lift(photo.id, except: here.id).pages.union(lift(other, except: there.id).pages)
            for id in Set([here.id, there.id]) { change(id) { $0.exchange([photo.id: theirs, other: mine]) } }
            return copies.union([here.id, there.id])
        }
    }

    // MARK: How many photos a page has

    /// Those that shared a page with so little time between them are most likely the same picture twice.
    private static let twinTime = 60.0

    /// So many photos on this page, arranged anew. The smallest go to the tray, favourites last; those that join come from `free`, the nearest in time first.
    @discardableResult
    public mutating func setCount(_ count: Int, on id: UUID, from free: [Photo], favourites: Set<String> = []) -> Set<UUID> {
        guard let page = page(id), count > 0, count != page.placed.count else { return [] }
        if count < page.placed.count {
            func worth(_ placed: Placed) -> (Int, Double) { (favourites.contains(placed.id) ? 1 : 0, placed.slot.width * placed.slot.height) }
            let small = page.placed.sorted { worth($0) < worth($1) }.prefix(page.placed.count - count).map(\.photo), ids = Set(small.map(\.id))
            edit(monthOf: id) { $0.aside += small }
            change(id) { $0.placed.removeAll { ids.contains($0.id) } }
        } else {
            let here = page.placed.isEmpty ? pageBefore(id) : page.placed.map(\.photo), used = Set(page.placed.map(\.id))
            func far(_ photo: Photo) -> Double { here.map { abs($0.date.timeIntervalSince(photo.date)) }.min() ?? photo.date.timeIntervalSinceReferenceDate }
            let near = free.filter { !used.contains($0.id) }.map { ($0, far($0)) }.sorted { ($0.1 < Self.twinTime ? 1 : 0, $0.1, $0.0.id) < ($1.1 < Self.twinTime ? 1 : 0, $1.1, $1.0.id) }
            let new = near.prefix(count - page.placed.count).map(\.0)
            if new.isEmpty { return [] }
            for photo in new { _ = lift(photo.id) }
            change(id) { $0.placed = ($0.placed + new.map { Placed(photo: $0, slot: .none) }).sorted { ($0.photo.date, $0.id) < ($1.photo.date, $1.id) } }
        }
        change(id) { $0.endAcross(); $0.template = nil; $0.fitAtOnce() }
        return self.page(id)?.needsLayout == true ? [id] : []
    }
    private func pageBefore(_ id: UUID) -> [Photo] {
        let all = pages
        return all.firstIndex { $0.id == id }.flatMap { at in all[..<at].last { !$0.placed.isEmpty } }?.placed.suffix(1).map(\.photo) ?? []
    }

    mutating func change(_ pageID: UUID, _ change: (inout Page) -> Void) {
        edit(monthOf: pageID) { book in if let at = book.pages.firstIndex(where: { $0.id == pageID }) { change(&book.pages[at]) } }
    }

    /// Takes a photo off every other page and out of every tray: months saved before there was a year may share one.
    private mutating func lift(_ id: String, except kept: UUID? = nil) -> (pages: Set<UUID>, placed: Placed?) {
        var pages: Set<UUID> = [], placed: Placed?
        for m in months.indices {
            for p in months[m].pages.indices where months[m].pages[p].id != kept {
                guard let at = months[m].pages[p].placed.firstIndex(where: { $0.id == id }) else { continue }
                placed = months[m].pages[p].placed.remove(at: at)
                pages.insert(months[m].pages[p].id)
            }
            if months[m].aside.contains(where: { $0.id == id }) { months[m].aside.removeAll { $0.id == id } }
        }
        return (pages, placed)
    }

    // MARK: Filling and arranging

    /// A new version of a month, not in the book yet: arrange its pages, then `put` it there.
    /// A photo another month already has, on a page or loose, stays there and is left out of this one without an event.
    /// `favourites` are the ids of the photos marked as such in Apple Photos: they stay, and one of them opens the month.
    public func fill(month number: Int, from sources: [Source], quality: [String: Double], favourites: Set<String> = [],
                     distance: (Photo, Photo) -> Double?) -> (book: MonthBook, events: [FillEvent]) {
        let taken = photos(outside: number)
        let sources = sources.map { Source(name: $0.name, photos: $0.photos.filter { !taken.contains($0.id) }) }
        let twins = twins(in: sources, quality: quality, favourites: favourites, distance: distance), aside = Set(twins.keys)
        var book = draft(year: year, month: number, chapter: own.map { _ in name(number) }, sources: sources, aside: aside, opener: chooseOpener(sources, aside: aside, quality: quality, favourites: favourites))
        if let first = month(number)?.pages.first { for i in book.pages.indices { book.pages[i].dress(like: first) } }
        book.fit(pageHeight)
        let offered = Dictionary(sources.flatMap(\.photos).map { ($0.id, $0) }) { first, _ in first }
        let looked = offered.values.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        return (book, looked.map { .lookedAt($0) } + looked.compactMap { photo in twins[photo.id].map { .leftOut(photo, twinOf: $0) } }
            + book.pages.flatMap { page in page.placed.map { .placed($0.photo, page: page.id) } })
    }

    /// Puts a filled month, or an earlier version of it, in the book. Photos another month has by now stay there, and photos
    /// that are loose in this month and unknown to the new version stay loose: they may have come from another month by hand.
    @discardableResult
    public mutating func put(_ new: MonthBook) -> Set<UUID> {
        guard new.year == year else { return [] }
        var new = new
        let known = Set(new.pages.flatMap { $0.placed.map(\.id) } + new.aside.map(\.id))
        new.aside += month(new.month)?.aside.filter { !known.contains($0.id) } ?? []
        let taken = photos(outside: new.month)
        for p in new.pages.indices { new.pages[p].placed.removeAll { taken.contains($0.id) } }
        new.aside.removeAll { taken.contains($0.id) }
        let coverIsUntouched = !unreadable.contains(.cover) && isPlain(cover)
        guard edit(month: new.month, { $0 = new }) != nil else { return [] }
        if coverIsUntouched, !isPlain(cover) { cover = plainCover }
        return Set(month(new.month)?.pages.filter(\.needsLayout).map(\.id) ?? [])
    }

    private func photos(outside number: Int) -> Set<String> {
        Set(months.filter { $0.month != number }.flatMap { $0.pages.flatMap { $0.placed.map(\.id) } + $0.aside.map(\.id) })
    }

    /// Takes over positions that were worked out for `asked` in the background, unless that page has changed since.
    /// Returns the month to save.
    public mutating func take(_ arranged: Page, for asked: Page) -> Int? {
        for m in months.indices {
            guard let p = months[m].pages.firstIndex(where: { $0.id == asked.id }) else { continue }
            let now = months[m].pages[p]
            guard now.placed.map(\.photo) == asked.placed.map(\.photo), now.photoArea == asked.photoArea, now.template == asked.template else { return nil }
            months[m].pages[p].take(arranged)
            return months[m].month
        }
        return nil
    }

    // MARK: The printer and the shape

    /// How high all pages are, in the app's mm; nil for square ones. When the cover cannot be read, or names a product of a later version,
    /// the pages themselves say it.
    public var pageHeight: Double? {
        let isKnown = !unreadable.contains(.cover) && (cover.product == nil || PrintProduct.all.contains { $0.id == cover.product })
        return isKnown ? cover.format.pageHeight : months.lazy.flatMap(\.pages).first?.height
    }
    /// The same for a page one wide.
    public var tall: Double { (pageHeight ?? PageSize.trim) / PageSize.trim }

    /// Makes the book for another product. In another shape all pages are laid out anew; photos, their order, texts, looks and chosen layouts stay.
    @discardableResult
    public mutating func choose(_ product: PrintProduct) -> Set<UUID> {
        cover.choose(product)
        return fit()
    }
    /// The numbers from the printer's own template. A page of another height than its name says moves the photos a little.
    @discardableResult
    public mutating func setSizes(_ sizes: TemplateSizes?) -> Set<UUID> {
        cover.template = sizes
        return fit()
    }
    /// Gives every page the height of the book.
    @discardableResult
    mutating func fit() -> Set<UUID> {
        let height = pageHeight
        var changed: Set<UUID> = []
        for m in months.indices { changed.formUnion(months[m].fit(height)) }
        return changed
    }

    // MARK: Undo and saving

    public func changes(since old: YearBook) -> Set<YearPart> {
        var parts = Set(numbers.filter { month($0) != old.month($0) }.map { YearPart.month($0) })
        if cover != old.cover { parts.insert(.cover) }
        if own != old.own { parts.insert(.name) }
        return parts
    }

    /// How many of the pages that were there before look different now.
    public func changedPages(since old: YearBook) -> Int {
        let before = Dictionary(old.months.flatMap(\.pages).map { ($0.id, $0) }) { first, _ in first }
        return months.lazy.filter { $0 != old.month($0.month) }.flatMap(\.pages).count { page in before[page.id].map { $0 != page } ?? false }
    }

    fileprivate mutating func restore(_ part: YearPart, from old: YearBook) {
        switch part {
        case .cover: cover = old.cover
        case .name: own = old.own
        case .month(let number):
            months.removeAll { $0.month == number }
            if let book = old.month(number) { months.insert(book, at: months.firstIndex { $0.month > number } ?? months.count) }
        }
    }
}

extension MonthBook {
    var isEmpty: Bool { pages.isEmpty && aside.isEmpty }

    /// Makes its pages this high, with their photos in the room there is now. Returns those that wait for the automatic layout.
    @discardableResult
    mutating func fit(_ height: Double?) -> Set<UUID> {
        var waiting: Set<UUID> = []
        for i in pages.indices where pages[i].height != height {
            pages[i].height = height
            pages[i].fitAtOnce()
            if pages[i].needsLayout { waiting.insert(pages[i].id) }
        }
        return waiting
    }
}

private extension Page {
    /// Puts other photos in the places of these, which keep their slots if the shapes allow it.
    mutating func exchange(_ new: [String: Placed]) {
        if let old = across, let other = new[old] { across = other.photo.id }
        for i in placed.indices {
            if let other = new[placed[i].id] { placed[i] = Placed(photo: other.photo, slot: placed[i].slot, focus: other.focus, caption: other.caption, captionHeight: placed[i].captionHeight, subject: other.subject) }
        }
        arrangeAtOnce(keepingOrder: true)
    }
}

/// Undo and redo for the whole year. A step only brings back the parts it changed.
public struct YearHistory: Sendable {
    private typealias Step = (parts: Set<YearPart>, year: YearBook)
    private var undoSteps: [Step] = [], redoSteps: [Step] = []
    private var typing: String?

    public init() {}
    public var canUndo: Bool { !undoSteps.isEmpty }
    public var canRedo: Bool { !redoSteps.isEmpty }

    /// Call after every edit, not after `take`. Typing in one `field` is one step. Returns what has to be saved.
    @discardableResult
    public mutating func record(_ old: YearBook, _ new: YearBook, typing field: String? = nil) -> Set<YearPart> {
        let parts = new.changes(since: old)
        if parts.isEmpty { return [] }
        if field != nil, field == typing, let last = undoSteps.indices.last { undoSteps[last].parts.formUnion(parts) }
        else { undoSteps.append((parts, old)) }
        redoSteps = []; typing = field
        return parts
    }

    /// The next letter starts a new step.
    public mutating func endTyping() { typing = nil }

    /// The photos lie somewhere else now, also those of the books an undo brings back.
    public mutating func move(_ photos: [String: String], albums: [String: String] = [:]) {
        for i in undoSteps.indices { undoSteps[i].year.move(photos, albums: albums) }
        for i in redoSteps.indices { redoSteps[i].year.move(photos, albums: albums) }
    }

    /// Returns what has to be saved, and arranged where a page `needsLayout`; empty when there was nothing to undo.
    @discardableResult
    public mutating func undo(_ year: inout YearBook) -> Set<YearPart> { typing = nil; return Self.step(&year, from: &undoSteps, to: &redoSteps) }
    @discardableResult
    public mutating func redo(_ year: inout YearBook) -> Set<YearPart> { typing = nil; return Self.step(&year, from: &redoSteps, to: &undoSteps) }

    private static func step(_ year: inout YearBook, from: inout [Step], to: inout [Step]) -> Set<YearPart> {
        guard let step = from.popLast() else { return [] }
        to.append((step.parts, year))
        for part in step.parts { year.restore(part, from: step.year) }
        return step.parts
    }
}
