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
        plain.product = cover.product; plain.template = cover.template; plain.knowsHeight = cover.knowsHeight; plain.isChosen = cover.isChosen; plain.pageNumbers = cover.pageNumbers; plain.length = cover.length; plain.accepted = cover.accepted
        return plain
    }
    /// Nor is what the photo on it shows.
    private func isPlain(_ cover: Cover) -> Bool {
        var a = cover, b = plainCover
        a.front?.subject = nil; b.front?.subject = nil
        return a == b
    }

    /// A photo has gone from the pages to the tray since `old`, and the cover still shows it: only making pages renews a cover, never a change to
    /// a page by hand. One that somebody does not want would stay there unseen, so whoever changes the pages says it.
    public func keepsOnCover(since old: YearBook) -> Bool {
        if old.year != year { return false }
        return [cover.front, cover.back].contains { picture in
            guard let id = picture?.photo.id else { return false }
            return old.page(of: id) != nil && page(of: id) == nil && months.contains { $0.aside.contains { $0.id == id } }
        }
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

    /// An empty page at the end of a month, also of one without pages, where it looks like those of the nearest month. nil when the month's file cannot be read.
    @discardableResult
    public mutating func addPage(in number: Int) -> UUID? {
        var new = [Page(id: UUID(), like: month(number)?.pages.last)]
        if month(number)?.pages.isEmpty ?? true { dress(&new, for: number) }
        return edit(month: number) { $0.pages += new; return new[0].id }
    }
    /// Where a photo joins the pages of its month by itself: on the double page with the photos taken closest to it, the page with fewer photos, rather one
    /// without a title. nil when there is none.
    public func pageToJoin(for photo: Photo, in number: Int) -> UUID? {
        func far(_ spread: Spread) -> Double { [spread.left, spread.right].compactMap { $0 }.flatMap(\.placed).map { abs($0.photo.date.timeIntervalSince(photo.date)) }.min() ?? .infinity }
        let free = spreads.filter { spread in spread.month == number && spread.left.map { !isAcross($0.id) } ?? true }
        guard let near = free.min(by: { far($0) < far($1) }) else { return nil }
        return [near.left, near.right].compactMap { $0 }.min { ($0.placed.count, $0.title.isEmpty ? 0 : 1) < ($1.placed.count, $1.title.isEmpty ? 0 : 1) }?.id
    }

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
            let old = lift(photo.id), kept = old.placed.map { MonthBook.Kept(caption: $0.caption, focus: $0.focus) }
            edit(month: number) { $0.aside.append(photo); $0.keep(kept, for: photo.id) }
            return old.pages
        case .add(let id):
            guard let page = page(id), !page.placed.contains(where: { $0.id == photo.id }) else { return [] }
            let old = lift(photo.id)
            change(id) { $0.placed.append(Placed(photo: photo, slot: .none, focus: old.placed?.focus, caption: old.placed?.caption, subject: old.placed?.subject)); $0.arrangeAtOnce(keepingOrder: false) }
            edit(monthOf: id) { $0.putByHand(photo.id) }
            return old.pages.union([id])
        case .replace(let other):
            guard photo.id != other, let page = page(of: other), let theirs = page.placed.first(where: { $0.id == other }) else { return [] }
            let lay = isAcross(page.id), old = lift(photo.id), copies = lift(other, except: page.id).pages
            change(page.id) { $0.exchange([other: Placed(photo: photo, slot: .none, focus: old.placed?.focus, caption: old.placed?.caption, subject: old.placed?.subject)]) }
            edit(monthOf: page.id) { $0.putAside([theirs], across: lay ? other : nil); $0.putByHand(photo.id) }
            return old.pages.union(copies).union([page.id])
        case .swap(let other):
            guard photo.id != other, let there = page(of: other), let theirs = there.placed.first(where: { $0.id == other }) else { return [] }
            guard let here = there.placed.contains(where: { $0.id == photo.id }) ? there : page(of: photo.id),
                  let mine = here.placed.first(where: { $0.id == photo.id }) else { return move(photo, to: .replace(other)) }
            let copies = lift(photo.id, except: here.id).pages.union(lift(other, except: there.id).pages)
            for id in Set([here.id, there.id]) { change(id) { $0.exchange([photo.id: theirs, other: mine]) } }
            // The other one was not chosen for its new place. In another month its mark would be a stranger's.
            for id in [here.id, there.id] { edit(monthOf: id) { month in for one in [photo.id, other] where month.page(of: one) == nil { month.forgetHand(one) } } }
            edit(monthOf: there.id) { $0.putByHand(photo.id) }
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
            let small = Array(page.placed.sorted { worth($0) < worth($1) }.prefix(page.placed.count - count)), ids = Set(small.map(\.id))
            edit(monthOf: id) { $0.putAside(small) }
            change(id) { $0.placed.removeAll { ids.contains($0.id) } }
        } else {
            let here = page.placed.isEmpty ? pageBefore(id) : page.placed.map(\.photo), used = Set(page.placed.map(\.id))
            func far(_ photo: Photo) -> Double { here.map { abs($0.date.timeIntervalSince(photo.date)) }.min() ?? photo.date.timeIntervalSinceReferenceDate }
            let near = free.filter { !used.contains($0.id) }.map { ($0, far($0)) }.sorted { ($0.1 < Self.twinTime ? 1 : 0, $0.1, $0.0.id) < ($1.1 < Self.twinTime ? 1 : 0, $1.1, $1.0.id) }
            let new = near.prefix(count - page.placed.count).map(\.0)
            if new.isEmpty { return [] }
            let joining = new.map { photo -> Placed in
                let old = lift(photo.id).placed
                return Placed(photo: photo, slot: .none, focus: old?.focus, caption: old?.caption, subject: old?.subject)
            }
            change(id) { $0.placed = ($0.placed + joining).sorted { ($0.photo.date, $0.id) < ($1.photo.date, $1.id) } }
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

    /// Takes a photo off every other page and out of every tray: months saved before there was a year may share one. `placed` is what it had there, or on its page before it came
    /// to the tray. A photo that is gone from its page does not lie across it again when it comes back, and what was chosen for both pages stays behind.
    private mutating func lift(_ id: String, except kept: UUID? = nil) -> (pages: Set<UUID>, placed: Placed?) {
        var pages: Set<UUID> = [], placed: Placed?
        for m in months.indices {
            for p in months[m].pages.indices where months[m].pages[p].id != kept {
                guard let at = months[m].pages[p].placed.firstIndex(where: { $0.id == id }) else { continue }
                let lay = months[m].pages[p].across == id && months[m].across(on: months[m].pages[p].id) != nil
                placed = months[m].pages[p].placed.remove(at: at)
                if lay { placed?.focus = nil }
                if months[m].pages[p].across == id { months[m].pages[p].across = nil }
                months[m].forgetHand(id)
                pages.insert(months[m].pages[p].id)
            }
            guard let photo = months[m].aside.first(where: { $0.id == id }) else { continue }
            if placed == nil, let kept = months[m].kept?[id] { placed = Placed(photo: photo, slot: .none, focus: kept.focus, caption: kept.caption) }
            months[m].aside.removeAll { $0.id == id }
        }
        return (pages, placed)
    }

    // MARK: Filling and arranging

    /// The first page of a month, empty, for whoever makes the pages by hand. `waiting` are the photos that lie there: they go to the tray, for once there are pages only that shows
    /// what is on none. Returns the page; nil when the month has pages, or its file cannot be read.
    public mutating func begin(month number: Int, with waiting: [Photo]) -> UUID? {
        guard month(number)?.pages.isEmpty ?? true else { return nil }
        let known = Set(held(by: months))
        var pages = [Page()]
        dress(&pages, for: number)
        return edit(month: number) { month in
            month.pages = pages
            month.aside += waiting.filter { !known.contains($0.id) }
            return pages[0].id
        }
    }

    /// A new version of a month, not in the book yet: arrange its pages, then `put` it there.
    /// A photo another month already has, on a page or loose, stays there and is left out of this one without an event. So is what was taken off this month's pages: `put` leaves it in the tray.
    /// `favourites` are the ids of the photos marked as such in Apple Photos: they stay, and one of them opens the month. `useful` are those of receipts, documents and the like: where the
    /// photos come by date they wait in the tray. `length`: so many pages are wished for, see `Length.swift`; nil makes as many as the photos need.
    public func fill(month number: Int, from sources: [Source], quality: [String: Double], favourites: Set<String> = [], useful: Set<String> = [], length: Int? = nil,
                     distance: (Photo, Photo) -> Double?) -> (book: MonthBook, events: [FillEvent]) {
        let sources = offered(for: number, sources, favourites, distance), stay = staying(number, favourites)
        let papers = papers(number, sources, useful, stay), rest = papers.isEmpty ? sources : sources.map { $0.filter { !papers.contains($0.id) } }
        var twins = twins(in: rest, quality: quality, favourites: favourites, distance: distance)
        if length != nil { for id in stay { twins[id] = nil } }
        let aside = papers.union(twins.keys), opener = chooseOpener(sources, aside: aside, quality: quality, favourites: favourites, tall: tall)
        var book = draft(year: year, month: number, part: part(number), sources: sources, aside: aside, opener: opener, wish: length.map { Wish(pages: $0, stay: stay, quality: quality) })
        if !papers.isEmpty { book.leaveOut(weaker: book.leftOut?.weaker ?? [], useful: book.aside.map(\.id).filter(papers.contains)) }
        dress(&book.pages, for: number)
        book.fit(pageHeight)
        let offered = Dictionary(sources.flatMap(\.photos).map { ($0.id, $0) }) { first, _ in first }
        let looked = offered.values.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        return (book, looked.map { .lookedAt($0) } + looked.compactMap { photo in twins[photo.id].map { .leftOut(photo, twinOf: $0) } }
            + book.pages.flatMap { page in page.placed.map { .placed($0.photo, page: page.id) } })
    }
    /// What there is for a month's pages.
    func offered(for number: Int, _ sources: [Source], _ favourites: Set<String>, _ distance: (Photo, Photo) -> Double?) -> [Source] {
        let elsewhere = photos(outside: number), here = sources.map { $0.filter { !elsewhere.contains($0.id) } }
        let left = leftOut(of: number, here.flatMap(\.photos), favourites, distance)
        return here.map { $0.filter { !left.contains($0.id) } }
    }
    /// Receipts, documents and the like among photos that nobody chose: they came by date, not from an album. None when there is nothing else.
    private func papers(_ number: Int, _ sources: [Source], _ useful: Set<String>, _ stay: Set<String>) -> Set<String> {
        if useful.isEmpty { return [] }
        let isByDate = part(number)?.isByDate, dated = sources.filter { isByDate ?? $0.name.isEmpty }, chosen = Set(sources.filter { !(isByDate ?? $0.name.isEmpty) }.flatMap(\.photos).map(\.id))
        let papers = Set(dated.flatMap(\.photos).map(\.id)).intersection(useful).subtracting(stay).subtracting(chosen)
        return sources.contains { $0.photos.contains { !papers.contains($0.id) } } ? papers : []
    }
    /// The tray of a month that has photos on its pages: what a hand took off stays off. What only had no room in the pages that were wished for is offered again. Only what became a favourite since comes back, in the place of
    /// the near-identical one that was better before.
    private func leftOut(of number: Int, _ photos: [Photo], _ favourites: Set<String>, _ distance: (Photo, Photo) -> Double?) -> Set<String> {
        guard let old = month(number), old.pages.contains(where: { !$0.placed.isEmpty }) else { return [] }
        let weaker = Set(old.leftOut?.weaker ?? []), loved = Set(old.leftOut?.useful ?? []).intersection(favourites)
        let tray = Set(old.aside.map(\.id)).subtracting(weaker).subtracting(loved), rest = photos.filter { !tray.contains($0.id) }
        return tray.subtracting(photos.filter { photo in tray.contains(photo.id) && favourites.contains(photo.id) && rest.contains { areTwins($0, photo, distance) } }.map(\.id))
    }
    func part(_ number: Int) -> Part? { own.map { $0.chapters.indices.contains(number - 1) ? Part($0.chapters[number - 1]) : Part(name: name(number)) } }

    /// New pages look like those of their month, or else of the nearest month that has any. The border is what most of those have: one photo to the edge is no wish for all.
    private func dress(_ pages: inout [Page], for number: Int) {
        guard let nearest = months.filter({ !$0.pages.isEmpty }).min(by: { (abs($0.month - number), $0.month) < (abs($1.month - number), $1.month) }) else { return }
        func count(_ border: Page.Border) -> Int { nearest.pages.count { $0.border == border && !$0.placed.isEmpty } }
        let border = [Page.Border.thin, .wide, .none].max { count($0) < count($1) } ?? .thin
        for i in pages.indices { pages[i].dress(like: nearest.pages[0]); pages[i].border = border }
    }

    /// Pages only for these photos, which came after the month's pages were made; `add` puts them behind those. Near-identical ones are left out, also when their twin is on a page:
    /// what is there stays.
    public func fillMore(month number: Int, _ new: Set<String>, from sources: [Source], quality: [String: Double], favourites: Set<String> = [], useful: Set<String> = [], distance: (Photo, Photo) -> Double?) -> MonthBook {
        let elsewhere = photos(outside: number), sources = sources.map { $0.filter { new.contains($0.id) && !elsewhere.contains($0.id) } }
        let here = month(number)?.pages.flatMap { $0.placed.map(\.photo) } ?? [], known = Set(here.map(\.id)), old = month(number)?.pages.count ?? 0
        let papers = papers(number, sources, useful, favourites), rest = papers.isEmpty ? sources : sources.map { $0.filter { !papers.contains($0.id) } }
        let twins = twins(in: rest + [Source(name: "on its pages", photos: here)], quality: quality.merging(known.map { ($0, 100) }) { $1 }, favourites: favourites.union(known), distance: distance)
        var book = draftMore(year: year, month: number, part: part(number), sources: sources, aside: papers.union(twins.keys).subtracting(known), others: old)
        if !papers.isEmpty { book.leaveOut(weaker: [], useful: book.aside.map(\.id).filter(papers.contains)) }
        dress(&book.pages, for: number)
        book.fit(pageHeight)
        return book
    }
    /// How many of the photos that lie beside a month's pages came after those were made: its tray does not know them.
    public func countLate(_ loose: [Photo], in number: Int) -> Int {
        guard let month = month(number), !month.pages.isEmpty else { return 0 }
        let tray = Set(month.aside.map(\.id))
        return loose.count { !tray.contains($0.id) }
    }
    /// Puts pages for photos that came later behind those of their month. What was placed anywhere meanwhile stays there.
    @discardableResult
    public mutating func add(_ new: MonthBook) -> Set<UUID> {
        guard new.year == year else { return [] }
        let known = Set(held(by: months))
        var pages = new.pages
        for i in pages.indices { pages[i].placed.removeAll { known.contains($0.id) } }
        pages.removeAll { $0.placed.isEmpty }
        edit(month: new.month) { month in
            month.pages += pages; month.aside += new.aside.filter { !known.contains($0.id) }
            if let left = new.leftOut { month.leaveOut(weaker: month.leftOut?.weaker ?? [], useful: (month.leftOut?.useful ?? []) + (left.useful ?? [])) }
        }
        return Set(pages.filter(\.needsLayout).map(\.id))
    }

    /// Puts a filled month, or an earlier version of it, in the book. Photos another month has by now stay there. What was on this month's pages or
    /// in its tray and is unknown to the new version goes to the tray: it may have come from another month by hand.
    @discardableResult
    public mutating func put(_ new: MonthBook) -> Set<UUID> {
        guard new.year == year else { return [] }
        var new = new, known = Set(new.pages.flatMap { $0.placed.map(\.id) } + new.aside.map(\.id))
        if let old = month(new.month) {
            new.aside += old.aside.filter { known.insert($0.id).inserted }
            for page in old.pages { new.putAside(page.placed.filter { known.insert($0.id).inserted }, across: old.across(on: page.id)) }
            for (id, kept) in old.kept ?? [:] where new.kept?[id] == nil { new.keep(kept, for: id) }
            // Why a photo lies in the tray, and what a hand has put on a page, stays known for as long as it is so.
            if let left = old.leftOut {
                func both(_ mine: [String]?, _ theirs: [String]?) -> [String] { (mine ?? []) + (theirs ?? []).filter { mine?.contains($0) != true } }
                new.leaveOut(weaker: both(new.leftOut?.weaker, left.weaker), useful: both(new.leftOut?.useful, left.useful))
            }
            for id in old.byHand ?? [] { new.putByHand(id) }
        }
        let taken = photos(outside: new.month)
        for p in new.pages.indices { new.pages[p].placed.removeAll { taken.contains($0.id) } }
        new.aside.removeAll { taken.contains($0.id) }
        let coverIsUntouched = !unreadable.contains(.cover) && isPlain(cover)
        // Whoever wrote the title before there was a page gets the photo all the same. One that was taken off later stays off.
        let coverWaits = !unreadable.contains(.cover) && cover.front == nil && plainCover.front == nil
        guard edit(month: new.month, { $0 = new }) != nil else { return [] }
        if coverIsUntouched, !isPlain(cover) { cover = plainCover } else if coverWaits { cover.front = plainCover.front }
        return Set(month(new.month)?.pages.filter(\.needsLayout).map(\.id) ?? [])
    }

    private func held(by months: [MonthBook]) -> [String] { months.flatMap { $0.pages.flatMap { $0.placed.map(\.id) } + $0.aside.map(\.id) } }
    private func photos(outside number: Int) -> Set<String> {
        Set(held(by: months.filter { $0.month != number }))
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

    /// No pages, and the cover as at the beginning. Printer, size and page numbers stay, and so does what cannot be read.
    public mutating func startOver() {
        months = []
        if !unreadable.contains(.cover) { cover = plainCover; cover.accepted = nil }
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
    public mutating func choose(_ product: PrintProduct, forNow: Bool = false) -> Set<UUID> {
        cover.choose(product, forNow: forNow)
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
        // Of two versions of a book one may have more chapters.
        var parts = Set((1...max(numbers.upperBound, old.numbers.upperBound)).filter { month($0) != old.month($0) }.map { YearPart.month($0) })
        if cover != old.cover { parts.insert(.cover) }
        if own != old.own { parts.insert(.name) }
        return parts
    }

    /// How many of the pages that were there before look different now.
    public func changedPages(since old: YearBook) -> Int {
        let before = Dictionary(old.months.flatMap(\.pages).map { ($0.id, $0) }) { first, _ in first }
        return months.lazy.filter { $0 != old.month($0.month) }.flatMap(\.pages).count { page in before[page.id].map { $0 != page } ?? false }
    }

    /// Where this book looks different from `old`: its double pages, in order, and last its cover, which counts as one; and the months where that shows on no
    /// page, because all are gone or only the tray changed. What is in no single place, like the page numbers, is left out.
    public func changedPlaces(since old: YearBook) -> (spreads: [UUID], months: [Int]) {
        let all = spreads, numbers = numbers.filter { month($0) != old.month($0) }
        var places: [UUID] = [], months: [Int] = []
        for number in numbers {
            let mine = all.filter { $0.month == number }, before = old.month(number).map { yearPages([$0]) } ?? []
            let known = Dictionary(before.map { ($0.id, $0) }) { first, _ in first }
            func pages(_ spread: Spread) -> [Page] { [spread.left, spread.right].compactMap { $0 } }
            // An empty page that only fills up the month now is no change by itself.
            let blank = month(number)?.blankEnd?.id
            var found = mine.filter { pages($0).contains { known[$0.id] != $0 && !($0.id == blank && known[$0.id] == nil) } }
            // The same pages in another order.
            if found.isEmpty { found = mine.enumerated().filter { i, spread in pages(spread).map(\.id) != before.dropFirst(2 * i).prefix(2).map(\.id) }.map(\.element) }
            // The last ones are gone.
            if found.isEmpty, before.count > 2 * mine.count { found = mine.suffix(1) }
            if found.isEmpty { months.append(number) }
            places += found.map(\.id)
        }
        func seen(_ cover: Cover) -> Cover {
            var cover = cover
            cover.product = nil; cover.template = nil; cover.knowsHeight = nil; cover.pageNumbers = nil; cover.length = nil; cover.accepted = nil; cover.front?.subject = nil; cover.back?.subject = nil
            return cover
        }
        if seen(cover) != seen(old.cover) || tall != old.tall { places.append(all[0].id) }
        return (places, months)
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
    /// What the next step back, or forward, would change.
    public var undoParts: Set<YearPart> { undoSteps.last?.parts ?? [] }
    public var redoParts: Set<YearPart> { redoSteps.last?.parts ?? [] }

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
