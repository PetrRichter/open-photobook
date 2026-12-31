import AppKit
import BookCore
import SwiftUI

/// Photos on the left, the open book on the right. The camera scrolls the grid; the book stays in the window, so its place in the space
/// moves along. A photo that is on a page is shown twice: on the page under its own name, and in the grid as `PhotoID.inGrid`. A photo
/// that is not on a page has only its own name, so it flies to the page by itself, and its place in the grid is taken by the copy.
final class LivePlacement: Placement {
    enum Source: Hashable { case year, all, album(String), folder(String) }
    /// What the controls show.
    @MainActor @Observable final class Shown {
        var source = Source.year
        var sourceName = ""
        var isLoading = false
        var isOnlyLoose = false
        /// The controls on the stage wait until the book has arrived from another view.
        var isHere = false
        /// The small spread lies over the divider's handle.
        var isCovered = false
        /// The same over the control under the book.
        var arePagesCovered = false
        var height = 0.0
        var isSplitting = false
        var nearSplit = false
        var pages = ""
        var isFirst = true
        var isLast = false
        var peek = (name: "", pages: "")
        var hasThumb = false
        var isThumbHeld = false
        var date = ""
        /// Why the grid shows nothing.
        var empty: Empty?
        /// The month in the middle of the grid, when it has no pages.
        var emptyMonth: Int?
        /// The photos take the window, and the book is a small one in the corner.
        var isSmall = false
        /// The photos' part of the window's width, where the divider was put.
        var share = LiveFrame.normal
    }
    enum Empty { case allUsed, noPhotos }
    let shown = Shown()
    let turner = BookTurner(hasCase: false)
    private weak var stage: Stage?

    // MARK: The book and the list of photos

    private struct Where { let page, spread: UUID, number: Int; var id: PhotoID }
    /// The book in a form that is quick to arrange, with pages one unit wide.
    private struct Book {
        let year: YearBook, loose: [Int: [Photo]], spreads: [Spread]
        /// What the library offered may be more than what is loose: it also shows in the grid.
        let arrivals: Int
        var leaves: [(page: PageSpot, photos: [PhotoSpot])] = []
        var pages: [String: Where] = [:]
        var names: [String: PhotoID] = [:], aside: [(id: PhotoID, photo: Photo, month: Int)] = []
    }
    private var book: Book?
    private(set) var listing = Listing()
    /// The photos of an album or the whole library, and what the filter leaves of them.
    private var outside = Listing()
    private(set) var isOnlyLoose = false
    /// Counts what changes the scene without showing in its input.
    private var version = 0

    private func book(_ year: YearBook, _ loose: [Int: [Photo]]) -> Book {
        let arrivals = stage?.model.arrivals ?? 0
        if let book, book.year == year, book.loose == loose, book.arrivals == arrivals { return book }
        var new = Book(year: year, loose: loose, spreads: year.spreads, arrivals: arrivals), names = PhotoNames()
        let unit = CGRect(x: 0, y: 0, width: 1, height: year.tall), byMonth = Dictionary(grouping: new.spreads, by: { $0.month ?? 0 })
        let cover = year.coverSpots(at: unit), numbers = year.pageNumbers
        new.leaves.append((cover.page, cover.photos))
        for month in year.numbers {
            for spread in byMonth[month] ?? [] {
                for (page, side) in [(spread.left, PageSpot.Side.left), (spread.right, .right)] {
                    guard let page else { continue }
                    let spots = spread.shown(page).spots(at: unit, side: side, month: month, spread: spread.id, number: numbers?[spread, isLeft: side == .left], names: &names)
                    for placed in page.placed { new.pages[placed.id] = Where(page: page.id, spread: spread.id, number: side == .left ? spread.leftNumber : spread.rightNumber, id: PhotoID(photo: placed.id)) }
                    for spot in spots.photos { new.pages[spot.photo.id]!.id = spot.id }
                    new.leaves.append((spots.page, spots.photos))
                }
            }
            for photo in loose[month] ?? [] { let id = names.next(photo.id); new.names[photo.id] = id; new.aside.append((id, photo, month)) }
        }
        book = new; version += 1
        if shown.source == .year { list(yearListing(new), of: new.year.numbers.contains { new.loose[$0]?.isEmpty == false } || !new.pages.isEmpty) }
        return new
    }
    /// Takes over another list; `hasAny` before those in the book were left out of it.
    private func list(_ new: Listing, of hasAny: Bool) {
        listing = new
        let empty: Empty? = !new.photos.isEmpty ? nil : isOnlyLoose && hasAny ? .allUsed : .noPhotos
        if shown.empty != empty { shown.empty = empty }
    }
    /// Month by month: what is on its pages, loose, or in its albums.
    private func yearListing(_ book: Book) -> Listing {
        let offered = stage?.model.offered ?? [:]
        let all = Listing(book.year.numbers.map { month in
            let mine = (book.year.month(month)?.pages.flatMap { $0.placed.map(\.photo) } ?? []) + (book.loose[month] ?? []), extra = (offered[month] ?? []).filter { book.pages[$0.id] == nil && book.names[$0.id] == nil }
            return (book.year.shortName(month), month, (mine + extra).sorted { ($0.date, $0.id) < ($1.date, $1.id) })
        })
        return isOnlyLoose ? all.without(Set(book.pages.keys)) : all
    }

    // MARK: The scene

    /// What the pointer rests on: a photo in the grid, or a page and perhaps a photo on it.
    enum Link: Equatable { case tile(String), page(UUID, photo: String?) }
    private(set) var link: Link?
    /// A small open spread beside a photo in the grid, in the window's coordinates.
    struct Peek: Equatable { let photo: String, spread: UUID, left: CGRect }
    private(set) var peek: Peek?
    private(set) var share = LiveFrame.normal

    private struct Key: Equatable { let version: Int, frame: LiveFrame, open: UUID, link: Link?, peek: Peek?, carried: String?, page: UUID? }
    /// Everything but the grid's copies, as it is when the grid is at its top. What belongs to the window moves with the camera.
    private var still: (key: Key, scene: StageScene, moving: [Int])?
    private var tiles: (key: Key, part: Int, photos: [PhotoSpot], labels: [LabelSpot])?

    func frame(_ size: CGSize) -> LiveFrame { LiveFrame(size: size, share: share, count: listing.photos.count, tall: (book?.year ?? stage?.year)?.tall ?? 1, window: Double(size.width) + (stage?.inset ?? 0)) }

    func scene(_ year: YearBook, loose: [Int: [Photo]], camera: Camera, size: CGSize, focus: Focused) -> StageScene {
        let book = book(year, loose), frame = frame(size), top = camera.y - size.height / 2
        let open = book.spreads.first { $0.id == focus.spread } ?? book.spreads[0]
        let page = [open.left?.id, open.right?.id].contains(focus.page) ? focus.page : nil
        let key = Key(version: version, frame: frame, open: open.id, link: link, peek: peek, carried: stage?.drag?.photo.id, page: page)
        if still?.key != key { still = arranged(book, open, frame, key) }
        // Of a long list only what is near the window becomes part of the scene.
        let step = 600.0, part = Int((top / step).rounded(.down))
        if tiles?.key != key || tiles?.part != part {
            tiles = grid(book, open, frame, key, frame.rows(from: Double(part) * step - 400, to: Double(part + 1) * step + size.height + 400), part)
        }
        var scene = StageScene()
        scene.photos.reserveCapacity(still!.scene.photos.count + tiles!.photos.count)
        scene.photos += still!.scene.photos; scene.photos += tiles!.photos
        for i in still!.moving { scene.photos[i].place.rect.origin.y += top }
        scene.pages = still!.scene.pages
        for i in scene.pages.indices { scene.pages[i].place.rect.origin.y += top }
        scene.labels = tiles!.labels
        scene.veil = still!.scene.veil
        scene.outline = still!.scene.outline?.offsetBy(dx: 0, dy: top)
        scene.glow = still!.scene.glow; scene.glow?.rect.origin.y += top
        scene.content = CGRect(x: 0, y: 0, width: size.width, height: max(frame.height, size.height))
        for (id, flight) in flights { if let i = scene.photos.firstIndex(where: { $0.id == id }) { scene.photos[i] = flight.moved(scene.photos[i], top) } }
        return scene
    }

    private func arranged(_ book: Book, _ open: Spread, _ frame: LiveFrame, _ key: Key) -> (key: Key, scene: StageScene, moving: [Int]) {
        var scene = StageScene(), moving: [Int] = []
        let lit: String? = if case .tile(let id) = link { book.pages[id]?.spread == open.id || open.month == nil && book.year.cover.front?.photo.id == id ? id : nil } else { nil }
        for leaf in book.leaves {
            let isOpen = leaf.page.spread == open.id, isPeek = leaf.page.spread == peek?.spread && !isOpen
            let left = isPeek ? peek!.left : frame.page
            let side = left.width, x = leaf.page.side == .left ? left.minX : leaf.page.side == .right ? left.maxX : left.maxX - leaf.page.place.rect.width * side / 2
            func placed(_ r: CGRect) -> CGRect { CGRect(x: x + r.minX * side, y: left.minY + r.minY * side, width: r.width * side, height: r.height * side) }
            var page = leaf.page
            page.place = Place(rect: placed(page.place.rect), opacity: isOpen || isPeek ? 1 : 0, lift: isPeek ? 1 : 0, depth: isPeek ? 5 : 2, isInWindow: true)
            scene.pages.append(page)
            for var photo in leaf.photos {
                photo.edge?.width *= side
                if isOpen || isPeek {
                    photo.place = Place(rect: placed(photo.place.rect), depth: page.place.depth, isInWindow: true)
                    let id = photo.photo.id
                    if isPeek { if id != peek?.photo { photo.place.opacity = 0.34 } }
                    else if id == lit || link == .page(leaf.page.id, photo: id), key.carried == nil {
                        if leaf.page.side != .front { photo.place.rect = photo.place.rect.scaled(1.03); photo.place.lift = 0.8 }
                        photo.place.depth = 2.3
                    } else if lit != nil { photo.place.opacity = 0.38 }
                    moving.append(scene.photos.count)
                } else if leaf.page.side != .front, let i = listing.index[photo.photo.id] {
                    // A page that is not open: its photos wait, unseen, at their places in the grid.
                    photo.place = Place(rect: frame.rect(i), opacity: 0); photo.crop = Crop()
                } else {
                    photo.place = Place(rect: placed(photo.place.rect), opacity: 0, isInWindow: true)
                    moving.append(scene.photos.count)
                }
                scene.photos.append(photo)
            }
        }
        for aside in book.aside {
            if let i = listing.index[aside.photo.id] { scene.photos.append(tile(i, aside.photo, id: aside.id, home: .loose(aside.month), book, open, frame, key)) }
            else {
                moving.append(scene.photos.count)
                scene.photos.append(PhotoSpot(id: aside.id, photo: aside.photo, home: .loose(aside.month), place: Place(rect: CGRect(x: frame.page.midX, y: frame.page.maxY + 60, width: 60 * aside.photo.aspect, height: 60), opacity: 0, isInWindow: true)))
            }
        }
        // Only for photos that rise out of it: in another album, or behind the edge of the window, there are none.
        if frame.share > 0.1, raised(book).contains(where: { listing.index[$0] != nil }) { scene.veil = 0.5 }
        if case .tile(let id) = link, book.pages[id] == nil, lit == nil, !frame.isSmall, let page = target(open, key.page), let spot = scene.pages.first(where: { $0.id == page }) { scene.outline = spot.place.rect }
        if let photo = open.month == nil ? book.year.cover.front?.photo : [open.left, open.right].compactMap({ $0?.placed.first?.photo }).first {
            scene.glow = .init(photo: photo, rect: CGRect(x: frame.split, y: 0, width: max(frame.size.width - frame.split, 1) + (stage?.inset ?? 0), height: frame.size.height))  // also under the open side bar
        }
        return (key, scene, moving)
    }

    /// The photos that rise in the grid because the pointer is on their page.
    private func raised(_ book: Book) -> Set<String> {
        guard case .page(let id, _) = link else { return [] }
        if let page = book.year.page(id) { return Set(page.placed.map(\.id)) }
        return book.year.cover.front.map { [$0.photo.id] } ?? []
    }

    private func tile(_ i: Int, _ photo: Photo, id: PhotoID, home: Home, _ book: Book, _ open: Spread, _ frame: LiveFrame, _ key: Key) -> PhotoSpot {
        let place = book.pages[photo.id], isOpen = place?.spread == open.id || open.month == nil && book.year.cover.front?.photo.id == photo.id
        var spot = PhotoSpot(id: id, photo: photo, home: home, place: Place(rect: frame.rect(i)))
        spot.mark = Mark(book: place != nil && !isOpen ? 0.95 : 0, ring: isOpen ? 1 : 0, badge: isOpen && place != nil ? 1 : 0, page: place?.number)
        func rise(_ k: Double, corner: Double, lift: Double, depth: Double) {
            var r = spot.place.rect.scaled(k)
            if spot.place.rect.minX < 1, frame.left == 0 { r.origin.x = k > 1.1 ? 5 : 3 }  // the window's edge would cut it
            spot.place = Place(rect: r, corner: corner * frame.cell / 160, lift: lift, depth: depth)
        }
        if key.carried == photo.id { spot.place.opacity = 0.25; return spot }
        switch link {
        case .tile(photo.id):
            rise(1.07, corner: 10, lift: 0.7, depth: 1)
            if !(isOpen && place == nil) { spot.mark.badge = 1 }
        case .page(let page, let pointed) where pointed == photo.id && frame.share > 0.1: rise(1.32, corner: 14, lift: 1, depth: 3.5); _ = page
        case .page(let page, _) where place?.page == page && frame.share > 0.1: rise(1.045, corner: 10, lift: 0.8, depth: 3)
        default: break
        }
        return spot
    }

    /// The part of the grid near the window: photos on pages, photos the year does not know, and the months' names.
    private func grid(_ book: Book, _ open: Spread, _ frame: LiveFrame, _ key: Key, _ range: Range<Int>, _ part: Int) -> (key: Key, part: Int, photos: [PhotoSpot], labels: [LabelSpot]) {
        var photos: [PhotoSpot] = [], labels: [LabelSpot] = []
        for i in range {
            let photo = listing.photos[i]
            // Loose photos of this year are already there; while one is carried, a pale copy keeps its place.
            if book.names[photo.id] != nil, key.carried != photo.id { continue }
            let isCopy = book.pages[photo.id] != nil || key.carried == photo.id
            photos.append(tile(i, photo, id: isCopy ? .inGrid(photo.id) : PhotoID(photo: photo.id), home: .loose(0), book, open, frame, key))
        }
        if let carried = key.carried, book.names[carried] == nil, book.pages[carried] == nil, let photo = stage?.drag?.photo {  // it must stay, wherever the grid is
            photos.append(PhotoSpot(id: PhotoID(photo: carried), photo: photo, home: .loose(0), place: Place(rect: listing.index[carried].map(frame.rect) ?? .zero)))
        }
        for group in listing.groups where range.contains(group.range.lowerBound) && !group.name.isEmpty {
            let r = frame.rect(group.range.lowerBound), k = frame.cell / 160, size = (group.month == nil ? 19 : 23) * k
            let room = min(group.range.count, frame.columns - group.range.lowerBound % frame.columns)
            // While the grid is slid out, the name begins at the window's edge, as long as its photo is there.
            let out: Double = clamp(-Double(r.minX), 0, max(Double(r.width) - 22 * k, 0))
            let name = PagePainter.fitted(group.name, width: Double(room) * frame.pitch - 22 * k - out, height: size)
            let x: Double = Double(r.minX) + out + 11 * k
            labels.append(LabelSpot(id: "grid \(group.range.lowerBound) \(group.name)", text: name, weight: .bold, isOnPhoto: true, place: Place(rect: CGRect(x: x, y: r.minY + 9 * k, width: 0, height: size), depth: 0.1)))
        }
        return (key, part, photos, labels)
    }

    /// Where a click in the grid puts a photo: the selected page, or the open one with fewer photos, rather one without a title. The cover takes only what is
    /// dragged onto it.
    private func target(_ open: Spread, _ selected: UUID?) -> UUID? {
        let pages = [open.left?.id, open.right?.id]
        if let selected, pages.contains(selected) { return selected }
        return [open.left, open.right].compactMap { $0 }.min { ($0.placed.count, $0.title.isEmpty ? 0 : 1) < ($1.placed.count, $1.title.isEmpty ? 0 : 1) }?.id
    }

    // MARK: Flying to the page

    /// A photo on its way from the grid to the page, in an arc. It waits a moment, so that the page can make room.
    struct Trip {
        static let wait = 0.13, duration = 0.56
        let from: CGRect
        var time = -wait

        func moved(_ spot: PhotoSpot, _ top: Double) -> PhotoSpot {
            var spot = spot
            let a = from.offsetBy(dx: 0, dy: top), b = spot.place.rect, u = clamp(time / Self.duration, 0, 1), k = 1 - pow(1 - u, 2.7), s = sin(.pi * u)
            let dx = b.midX - a.midX, dy = b.midY - a.midY, w = mix(a.width, b.width, k) * (1 + 0.07 * s), h = mix(a.height, b.height, k) * (1 + 0.07 * s)
            let at = CGPoint(x: a.midX + dx * k, y: a.midY + dy * k - s * min(110, hypot(dx, dy) * 0.17))
            spot.place = Place(rect: CGRect(x: at.x - w / 2, y: at.y - h / 2, width: w, height: h), turn: s * (dx < 0 ? -0.045 : 0.045), corner: 4 * s, lift: time < 0 ? smooth(1 + time / Self.wait) * 0.6 : max(s, 0.6 * (1 - u)), depth: 8, isInWindow: true)
            spot.crop = Crop(x: mix(0.5, spot.crop.x, k), y: mix(0.5, spot.crop.y, k), zoom: mix(1, spot.crop.zoom, k))
            spot.mark = Mark()
            return spot
        }
    }
    private(set) var flights: [PhotoID: Trip] = [:]

    private func send(_ spot: PhotoSpot, on stage: Stage) {
        guard let book, let open = book.spreads.first(where: { $0.id == stage.focused.spread }) ?? book.spreads.first else { return }
        if let month = open.month, stage.model.isFilling(month) { return stage.refuse() }
        let id = PhotoID(photo: spot.photo.id, copy: spot.id.isInGrid ? 0 : spot.id.copy)
        if !stage.reduceMotion, let from = stage.rect(of: .photo(spot.id)) { flights[id] = Trip(from: from) }
        if open.month != nil {
            guard let page = target(open, stage.focused.page) else { flights[id] = nil; return NSSound.beep() }
            stage.model.drop(spot.photo, on: .add(page))
        } else {
            // At the cover: it goes to its own month, and those pages open.
            guard let page = stage.model.putInItsMonth(spot.photo) else { flights[id] = nil; return }
            stage.refresh()
            if let spread = stage.year.spreads.first(where: { $0.left?.id == page || $0.right?.id == page }), spread.id != stage.focused.spread {
                followed = spread.id  // the photo under the pointer stays there
                turn(to: spread.id, on: stage)
            }
        }
        stage.again()
    }

    // MARK: The camera

    private func at(_ top: Double, _ size: CGSize) -> Camera { Camera(x: size.width / 2, y: top + size.height / 2, zoom: 1, morph: 1) }

    func camera(for goal: Goal, _ year: YearBook, loose: [Int: [Photo]], size: CGSize, from now: Camera) -> Camera {
        let book = book(year, loose), frame = frame(size)
        // Coming from another view, the grid is where it was left.
        let here = now.x == 0 ? lastTop : now.y - size.height / 2
        switch goal {
        case .all: return at(0, size)
        case .month(let month):
            guard let group = listing.groups.first(where: { $0.month == month }) else { break }
            // Its name at the top, or, when it is so short that the eye would rest on the next one, its middle.
            let top = clamp(frame.rect(group.range.lowerBound).minY - LiveFrame.top, 0, frame.end), middle = (group.range.lowerBound + group.range.upperBound) / 2
            return at(group.range.contains(frame.eye(top)) ? top : frame.top(toSee: middle), size)
        case .spread(let id), .around(let id):
            if let top = top(of: id, book, frame) { return at(top, size) }
        }
        return at(clamp(here, 0, frame.end), size)
    }
    /// How far to scroll to see a spread's photos; nil when the grid does not show the book's own year.
    private func top(of spread: UUID, _ book: Book, _ frame: LiveFrame) -> Double? {
        guard shown.source == .year, !isOnlyLoose, let spread = book.spreads.first(where: { $0.id == spread }) else { return nil }
        if spread.month == nil { return 0 }
        let rows = [spread.left, spread.right].compactMap { $0 }.flatMap(\.placed).compactMap { listing.index[$0.id].map { frame.rect($0).midY } }.sorted()
        guard let first = rows.first else { return nil }
        // From the first row on everything is in sight at the very top, where nothing lies under the window's buttons.
        if first < LiveFrame.top + frame.cell, rows[rows.count / 2] < frame.size.height * 0.6 { return 0 }
        let top = frame.top(for: rows[rows.count / 2]), start: Double = Double(first) - frame.cell / 2 - LiveFrame.top, whole = clamp(start, 0, frame.end)
        if whole >= top { return top }
        // The first row whole, clear of the window's buttons, as long as the eye still rests on these pages.
        let eye = frame.eye(whole), ids = [spread.left, spread.right].compactMap { $0 }.flatMap(\.placed).map(\.id)
        return listing.photos.indices.contains(eye) && ids.contains(listing.photos[eye].id) ? whole : top
    }
    /// The spread most of the photos around the eye are on; nil when this month has no pages.
    func spread(top: Double, _ size: CGSize) -> UUID? {
        guard let book, !listing.photos.isEmpty else { return nil }
        let frame = frame(size)
        if top < 10 { return book.spreads[0].id }
        let eye = frame.eye(top), group = listing.group(of: eye).map { listing.groups[$0].range } ?? 0..<listing.photos.count
        var near: [Int] = []
        for d in 0..<12 where near.count < 5 {
            for i in d == 0 ? [eye] : [eye - d, eye + d] where group.contains(i) {
                if let there = book.pages[listing.photos[i].id], let at = book.spreads.firstIndex(where: { $0.id == there.spread }) { near.append(at) }
            }
        }
        return near.isEmpty ? nil : book.spreads[near.sorted()[near.count / 2]].id
    }
    /// The spread is the stage's to keep; the grid only follows it, or makes it change.
    func underTheEye(_ year: YearBook, loose: [Int: [Photo]], camera: Camera, size: CGSize) -> (spread: UUID, isClose: Bool)? { nil }

    // MARK: One frame

    private var lastTop = 0.0, lastY: Double?
    private var goalShare = LiveFrame.normal { didSet { if !isSplitting, shown.share != goalShare { shown.share = goalShare } } }
    private var shareSpeed = 0.0, isSplitting = false
    /// While the divider moves, this photo keeps its height in the window.
    private var hold: (photo: Int, y: Double)?
    private var scrollTo: Double?, jump: Double?, arrived: (() -> Void)?
    private var seen: UUID?, followed: UUID?, wantsFollow = false, sinceTurn = 1.0, sinceScroll = 10.0, wasFlying = false
    private var peekWait = 0.0, mutedAt: CGPoint?
    private var isAtThumb = false, sinceAppear = 0.0

    func settle(_ camera: Camera, content: CGRect, size: CGSize, isFree: Bool, dt: Double) -> Camera {
        var c = camera
        if let stage, stage.kind == .live, let book { c = move(c, size, dt, book, stage) }
        c.x = size.width / 2; c.zoom = 1
        if isFree, scrollTo == nil {
            let low = size.height / 2, high = low + frame(size).end
            c.y += (clamp(c.y, low, high) - c.y) * approach(0.09, dt)
            if abs(clamp(c.y, low, high) - c.y) < 0.05 { c.y = clamp(c.y, low, high) }
        }
        lastTop = c.y - size.height / 2; lastY = c.y
        return c
    }

    /// The pages are too large already for what there is room for: there is nothing to zoom.
    func zoomStep(_ amount: Double, stage: Stage) -> Bool { true }

    /// The month in the middle of the grid, when it has no pages. At its top the grid stands for the cover, if there are pages at all.
    private func emptyMonth(_ top: Double, _ frame: LiveFrame, _ book: Book) -> Int? {
        guard shown.source == .year, !isOnlyLoose, share > 0.1, top >= 10 || book.spreads.count == 1, let group = listing.group(of: frame.eye(top)), let month = listing.groups[group].month else { return nil }
        return book.spreads.contains { $0.month == month } ? nil : month
    }
    /// The grid stays at a month without pages, although this spread is open.
    func stay(with spread: UUID) { followed = spread }

    private func move(_ camera: Camera, _ size: CGSize, _ dt: Double, _ book: Book, _ stage: Stage) -> Camera {
        var c = camera
        let half = size.height / 2
        if shown.height != size.height { shown.height = size.height }
        sinceAppear += dt
        if !shown.isHere { if sinceAppear > 0.3 { shown.isHere = true } else { stage.again() } }
        let isCovered = peek.map { $0.left.minX < share * size.width + 14 && $0.left.maxX + $0.left.width > share * size.width - 14 && $0.left.minY < half + 32 && $0.left.maxY > half - 32 } ?? false
        if shown.isCovered != isCovered { shown.isCovered = isCovered }
        let arePagesCovered = peek.map { isOverPages($0.left, size) } ?? false
        if shown.arePagesCovered != arePagesCovered { shown.arePagesCovered = arePagesCovered }

        // The divider.
        if share != goalShare {
            let old = frame(size)
            if hold == nil { hold = anchor(old, c.y - half, book, stage) }
            if isSplitting || stage.reduceMotion { share = goalShare; shareSpeed = 0 }
            else {
                let s = SpringStep(stiffness: 13, damping: 0.96, dt: dt), away = share - goalShare
                share = goalShare + s.xx * away + s.xv * shareSpeed; shareSpeed = s.vx * away + s.vv * shareSpeed
                if abs(share - goalShare) < 0.0002, abs(shareSpeed) < 0.004 { share = goalShare; shareSpeed = 0 }
            }
            let new = frame(size)
            if let hold, hold.photo < listing.photos.count { c.y = clamp(new.rect(hold.photo).minY - hold.y, 0, new.end) + half }
            if new.columns != old.columns { stage.view.rebase(from: camera, to: c, size); stage.changed() }  // photos change rows: they spring there
            stage.again()
        } else if !isSplitting { hold = nil }

        // Another list.
        if let to = jump {
            jump = nil; scrollTo = nil
            c.y = clamp(to, 0, frame(size).end) + half
            lastY = c.y
            stage.view.rebase(from: camera, to: c, size); stage.changed()
        }

        // The book was turned: the grid comes along.
        if stage.focused.spread != seen {
            seen = stage.focused.spread
            if let seen, seen != followed, !stage.isFlying, let top = top(of: seen, book, frame(size)) { scrollTo = top }
            followed = nil; link = nil; peek = nil
            describe(book)
        }
        if stage.isFlying { scrollTo = nil }
        if let to = scrollTo {
            let goal = clamp(to, 0, frame(size).end) + half
            c.y = stage.reduceMotion || abs(goal - c.y) < 0.4 ? goal : c.y + (goal - c.y) * approach(1.0 / 9, dt)
            if c.y == goal { scrollTo = nil; arrived?(); arrived = nil } else { stage.again() }
        } else if let lastY, abs(c.y - lastY) > 0.3, hold == nil, !stage.isFlying, !wasFlying, stage.drag == nil {
            // The grid was scrolled: the book turns to what it shows.
            sinceScroll = 0
            if link != nil || peek != nil { link = nil; peek = nil; stage.changed() }
            // The first pages may be open at the very top: only the way up to it leads to the cover.
            let isLeaving = c.y - half < 10 && c.y > lastY
            if shown.source == .year, !isOnlyLoose, !isLeaving { wantsFollow = true }
        }
        wasFlying = stage.isFlying
        sinceTurn += dt
        if wantsFollow, sinceTurn < 0.16 { stage.again() }
        else if wantsFollow {
            wantsFollow = false
            if let id = spread(top: c.y - half, size), id != stage.focused.spread { sinceTurn = 0; followed = id; turn(to: id, on: stage) }
        }

        if !flights.isEmpty {
            for id in flights.keys { flights[id]!.time += dt; if flights[id]!.time >= Trip.duration { flights[id] = nil } }
            stage.again()
        }
        showThumb(c.y - half, size, dt, stage)
        let new = frame(size), month = emptyMonth(c.y - half, new, book)
        if shown.isSmall != new.isSmall { shown.isSmall = new.isSmall }
        if shown.emptyMonth != month { shown.emptyMonth = month }
        if stage.idle > 0.13, sinceScroll > 0.13, stage.drag == nil, !stage.isHeld, scrollTo == nil, hold == nil, !stage.isFlying { point(at: stage.view.pointer, c.y - half, size, dt, book, stage) }
        sinceScroll += dt
        return c
    }

    private func anchor(_ frame: LiveFrame, _ top: Double, _ book: Book, _ stage: Stage) -> (photo: Int, y: Double)? {
        if listing.photos.isEmpty || top < 1 { return nil }
        let open = book.pages.filter { $0.value.spread == stage.focused.spread }.keys.compactMap { listing.index[$0] }.sorted()
        let i = open.first { (60...frame.size.height - 120).contains(frame.rect($0).minY - top) } ?? frame.eye(top)
        return (i, frame.rect(i).minY - top)
    }

    private func turn(to id: UUID, on stage: Stage) {
        guard let all = book?.spreads, let from = all.firstIndex(where: { $0.id == stage.focused.spread }), let to = all.firstIndex(where: { $0.id == id }), from != to else { return }
        turner.turn(to: to - from, on: stage)
    }
    private func numbers(_ spread: Spread) -> String { spread.month == nil ? String(localized: "Cover") : "\(spread.leftNumber)–\(spread.rightNumber)" }
    private func describe(_ book: Book) {
        guard let at = book.spreads.firstIndex(where: { $0.id == seen }) else { return }
        shown.pages = numbers(book.spreads[at]); shown.isFirst = at == 0; shown.isLast = at == book.spreads.count - 1
    }

    // MARK: Pointing

    private func point(at p: CGPoint?, _ top: Double, _ size: CGSize, _ dt: Double, _ book: Book, _ stage: Stage) {
        let frame = frame(size), isNear = p.map { abs($0.x - max(frame.split, 9)) < 9 } ?? false
        if isNear != shown.nearSplit { shown.nearSplit = isNear; (isNear ? NSCursor.resizeLeftRight : .arrow).set() }
        var new: Link?
        if let p, p != mutedAt, !isNear {
            mutedAt = nil
            if p.x < frame.split {
                let column = Int((p.x - frame.left) / frame.pitch), row = Int(((p.y + top - LiveFrame.top) / frame.pitch).rounded(.down)), i = row * frame.columns + column
                if row >= 0, column < frame.columns, i < listing.photos.count, !isOverThumb(p, size) { new = .tile(listing.photos[i].id) }
            } else if !frame.isSmall {
                switch stage.hit(p) {
                case .photo(let photo):
                    if case .page(let page) = photo.home { new = .page(page, photo: photo.photo.id) } else if case .cover = photo.home { new = .page(book.spreads[0].id, photo: photo.photo.id) }
                case .page(let page): new = .page(page.id, photo: nil)
                default: break
                }
            }
        }
        if new != link {
            link = new; peekWait = 0
            if case .tile(let id) = new, let there = book.pages[id], there.spread != seen, peek != nil { showPeek(id, there, top, frame, book) } else { peek = nil }
            // The photo's other half may be out of sight.
            if case .page(_, let photo?) = new, shown.source == .year, !isOnlyLoose, let i = listing.index[photo], share > 0.1 {
                let y = frame.rect(i).minY - top
                if y < 100 || y > size.height - frame.cell - 100 { scrollTo = frame.rect(i).midY - size.height / 2 }
            }
            stage.changed()
        } else if case .tile(let id) = link, peek == nil, let there = book.pages[id], there.spread != seen {
            peekWait += dt
            if peekWait > 0.11 { showPeek(id, there, top, frame, book); stage.changed() } else { stage.again() }
        }
    }
    /// Whether a small spread with this left page, and the words under it, meet `LivePages`, which stands under the book.
    private func isOverPages(_ left: CGRect, _ size: CGSize) -> Bool {
        guard let book = rect(of: "book", size: size) else { return false }
        let whole = CGRect(x: left.minX, y: left.minY, width: left.width * 2, height: left.height + 10 + ui(28))
        let control = CGRect(x: book.midX - ui(79), y: book.maxY + 10, width: ui(158), height: ui(42))
        return whole.intersects(control)
    }
    private func showPeek(_ id: String, _ there: Where, _ top: Double, _ frame: LiveFrame, _ book: Book) {
        guard let i = listing.index[id], let spread = book.spreads.first(where: { $0.id == there.spread }) else { return }
        let side = 148 / frame.tall.squareRoot(), high = side * frame.tall, tile = frame.rect(i).offsetBy(dx: 0, dy: -top)
        var x = tile.maxX + 20
        if x + 2 * side > frame.size.width - 12 { x = tile.minX - 20 - 2 * side }
        peek = Peek(photo: id, spread: there.spread, left: CGRect(x: x, y: clamp(tile.midY - high / 2, 72, frame.size.height - high - 150), width: side, height: high))
        shown.peek = (spread.trip?.components(separatedBy: " · ")[0] ?? book.year.name(spread.month ?? 1), numbers(spread))
    }

    // MARK: Coming and going

    func appear(on stage: Stage) {
        self.stage = stage
        book = nil  // the model's albums are known only now
        lastY = nil; seen = nil; link = nil; peek = nil; flights = [:]; scrollTo = nil; arrived = nil; hold = nil; followed = nil; share = goalShare
        shown.height = stage.size.height; shown.isHere = stage.reduceMotion; sinceAppear = 0
        shown.isSmall = frame(stage.size).isSmall; shown.emptyMonth = nil
        let shown = shown
        stage.setPins([
            Pin(id: "live split", anchor: .own("split"), staysInDrag: true, isTouchable: false) { [weak self, weak stage] _ in AnyView(LiveDivider(shown: shown) { self?.nudge($0, stage) }) },
            Pin(id: "live thumb", anchor: .own("thumb"), isTouchable: false) { _ in AnyView(LiveThumb(shown: shown)) },
            Pin(id: "live empty", anchor: .own("empty"), isTouchable: false) { _ in AnyView(LiveEmpty(shown: shown)) },
            Pin(id: "live pages", anchor: .own("book"), side: .below) { [weak self, weak stage] _ in AnyView(LivePages(shown: shown) { step in if let self, let stage { self.turner.turn(to: step, on: stage) } }) },
            Pin(id: "live peek", anchor: .own("peek"), side: .below, isTouchable: false) { _ in AnyView(LiveCaption(shown: shown)) },
        ], for: "live")
    }
    func join(_ stage: Stage) {
        turner.prepare(stage)
        turner.shapeOf = { [unowned self] stage in let left = frame(stage.size).page; return BookTurner.Shape(middle: CGPoint(x: left.maxX, y: left.midY), side: left.width, high: left.height) }
    }
    func step(_ step: Int, stage: Stage) -> Bool { turner.turn(to: step, on: stage); return true }
    func leave(_ stage: Stage) {
        turner.stop(); pushed = nil
        stage.setPins([], for: "live")
        link = nil; peek = nil; flights = [:]
        if shown.nearSplit { shown.nearSplit = false; NSCursor.arrow.set() }
    }
    func bookChanged(on stage: Stage) {
        guard let old = book, stage.kind == .live else { return }
        let new = book(stage.year, stage.loose)
        // The month in the grid just got its pages: they open, and its photos fly there.
        if shown.source == .year, !isOnlyLoose, let group = listing.group(of: frame(stage.size).eye(lastTop)), let month = listing.groups[group].month,
           !old.spreads.contains(where: { $0.month == month }), let first = new.spreads.first(where: { $0.month == month }) {
            stage.open(first.id); seen = first.id
        }
        if shown.source != .year, isOnlyLoose, Set(old.pages.keys) != Set(new.pages.keys) { filterOutside(on: stage, jumping: false) }
        describe(new)
        stage.again()
    }

    func rect(of own: String, size: CGSize) -> CGRect? {
        let frame = frame(size)
        switch own {
        case "split": return !shown.isHere ? nil : CGRect(x: clamp(frame.split, 9, size.width - 9) - 0.5, y: 0, width: 1, height: size.height)
        case "book": return frame.isSmall || !shown.isHere ? nil : CGRect(x: frame.page.minX, y: frame.page.minY, width: frame.page.width * 2, height: frame.page.height + 6)
        case "empty": return shown.empty == nil || shown.isLoading || !shown.isHere || share <= 0.1 ? nil : CGRect(x: 0, y: 0, width: frame.split, height: size.height)
        case "peek": return peek.map { CGRect(x: $0.left.minX, y: $0.left.minY, width: $0.left.width * 2, height: $0.left.height) }
        case "thumb": return frame.end > size.height * 2 && share > 0.1 ? thumb(frame, lastTop) : nil
        default:
            // The empty month in the middle of the grid: over the book, on the other side of the divider.
            guard !frame.isSmall, shown.isHere, own.hasPrefix("month "), let group = listing.groups.first(where: { "month \($0.month ?? 0)" == own }), share > 0.1 else { return nil }
            let first = frame.rect(group.range.lowerBound), last = frame.rect(group.range.upperBound - 1)
            let middle = lastTop + size.height / 2
            return first.minY <= middle && middle < last.maxY ? CGRect(x: frame.page.minX, y: frame.page.minY, width: frame.page.width * 2, height: 0) : nil
        }
    }
    func makePages(_ month: Int) -> (at: Anchor, side: Pin.Side) { (.own("month \(month)"), .above) }

    // MARK: Where the photos come from

    var isLoading: Bool { loading != nil }
    private var loading: Task<Void, Never>?
    /// Shows other photos in the grid. Listing them takes place in the background; until then the old ones stay.
    func show(_ source: Source, name: String, albums: [String?], on stage: Stage) {
        loading?.cancel(); loading = nil
        shown.sourceName = name; shown.source = source; shown.isLoading = false
        if source == .year {
            outside = Listing()
            book = nil; _ = book(stage.year, stage.loose)
            jump = stage.focused.spread.flatMap { id in book.flatMap { top(of: id, $0, frame(stage.size)) } } ?? 0
            return stage.wake()
        }
        shown.isLoading = true
        let library = stage.model.library
        loading = Task { [weak self, weak stage] in
            let work = Task.detached(priority: .userInitiated) {
                var photos: [Photo] = []
                for album in albums { if Task.isCancelled { break }; photos += await library.photos(in: album) }
                return Listing.byDate(photos, clocks: Task.isCancelled ? .home : await library.clocks(photos))
            }
            let list = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, let stage, !Task.isCancelled else { return }
            loading = nil; shown.isLoading = false; outside = list
            if isOnlyLoose { filterOutside(on: stage, jumping: true) } else { use(list, on: stage, jumping: true) }
        }
    }
    func setOnlyLoose(_ isOn: Bool, on stage: Stage) {
        guard isOn != isOnlyLoose else { return }
        let photo = listing.photos.isEmpty ? nil : listing.photos[frame(stage.size).eye(lastTop)]
        isOnlyLoose = isOn; shown.isOnlyLoose = isOn
        if shown.source != .year { return isOn ? filterOutside(on: stage, jumping: true) : use(outside, on: stage, jumping: true) }
        book = nil
        let book = book(stage.year, stage.loose), frame = frame(stage.size)
        // The same time of the year stays in sight.
        jump = isOn ? photo.map { frame.top(for: frame.rect(nearest(to: $0)).midY) } ?? 0 : stage.focused.spread.flatMap { top(of: $0, book, frame) } ?? 0
        stage.wake()
    }
    private func nearest(to photo: Photo) -> Int {
        let month = book?.spreads.first { $0.id == book?.pages[photo.id]?.spread }?.month
        return listing.groups.first { ($0.month ?? .max) >= month ?? .max }?.range.lowerBound ?? 0
    }
    /// Another list, at once.
    func show(_ new: Listing) { shown.source = .all; list(new, of: !new.photos.isEmpty); version += 1 }
    private func use(_ list: Listing, on stage: Stage, jumping: Bool) {
        self.list(list, of: !outside.photos.isEmpty); version += 1
        if jumping {
            // A whole library opens where the open pages' photos were taken, an album at its start.
            let date = seen.flatMap { id in book?.spreads.first { $0.id == id } }.flatMap { [$0.left, $0.right].compactMap { $0?.placed.first?.photo.date }.first }
            let frame = frame(stage.size), i = shown.source == .all ? min(date.map(list.first(from:)) ?? list.photos.count, list.photos.count - 1) : 0
            jump = i > 0 ? frame.top(for: frame.rect(i).midY) : 0
        }
        stage.changed()
    }
    private func filterOutside(on stage: Stage, jumping: Bool) {
        let list = outside, source = shown.source, used = Set((book ?? book(stage.year, stage.loose)).pages.keys)
        Task { [weak self, weak stage] in
            let left = await Task.detached { list.without(used) }.value
            if let self, let stage, isOnlyLoose, shown.source == source { use(left, on: stage, jumping: jumping) }
        }
    }

    // MARK: Hands

    /// Puts the divider there; it springs.
    func setShare(_ new: Double, on stage: Stage) { goalShare = clamp(new, 0, 1); stage.select(nil, page: nil); stage.wake() }
    private func nudge(_ step: Double, _ stage: Stage?) { if let stage { setShare(goalShare + step, on: stage) } }
    private var pulled: (offset: Double, x: Double, time: Double, speed: Double, hasMoved: Bool)?, lastGrab = 0.0

    func press(_ phase: NSEvent.Phase, at point: CGPoint, time: Double, stage: Stage) -> Bool {
        if phase == .began { return grab(at: point, on: stage) }
        if phase == .changed { pull(to: point, time: time, on: stage) } else { letGo(on: stage) }
        return true
    }
    private func grab(at p: CGPoint, on stage: Stage) -> Bool {
        // Nothing can be taken hold of behind a photo that fills the window.
        if (stage.tools as? Tools)?.closer != nil { return false }
        let frame = frame(stage.size)
        scrollTo = nil
        if isOverThumb(p, stage.size) { isAtThumb = true; shown.isThumbHeld = true; thumbOffset = p.y - thumb(frame, lastTop).minY; return true }
        guard abs(p.x - clamp(frame.split, 9, frame.size.width - 9)) < 9 else { return false }
        pulled = (Double(p.x) - frame.split, Double(p.x), CACurrentMediaTime(), 0.0, false)
        isSplitting = true; shown.isSplitting = true; link = nil; peek = nil
        goalShare = share; shareSpeed = 0
        stage.select(nil, page: nil); stage.changed()
        return true
    }
    private func pull(to p: CGPoint, time: Double, on stage: Stage) {
        if isAtThumb {
            let frame = frame(stage.size), r = thumb(frame, lastTop), room = thumbRoom(frame.size)
            stage.camera.y = clamp((p.y - thumbOffset - room.lowerBound) / (room.upperBound - room.lowerBound - r.height), 0, 1) * frame.end + stage.size.height / 2
            return
        }
        guard var now = pulled else { return }
        let dt = max(time - now.time, 0.001)
        now.speed += ((p.x - now.x) / dt - now.speed) * approach(0.04, dt)
        now.x = p.x; now.time = time; now.hasMoved = now.hasMoved || abs(p.x - now.offset - share * stage.size.width) > 2
        pulled = now
        if now.hasMoved { goalShare = clamp((p.x - now.offset) / stage.size.width, 0, 1) }
        stage.wake()
    }
    private func letGo(on stage: Stage) {
        if isAtThumb { isAtThumb = false; shown.isThumbHeld = false; return stage.wake() }
        guard let now = pulled else { return }
        pulled = nil; isSplitting = false; shown.isSplitting = false
        let time = CACurrentMediaTime()
        if now.hasMoved { goalShare = LiveFrame.snapped(goalShare, speed: time - now.time < 0.08 ? now.speed / stage.size.width : 0) }
        else if time - lastGrab < NSEvent.doubleClickInterval { goalShare = abs(goalShare - 0.5) < 0.01 ? LiveFrame.normal : 0.5 }
        lastGrab = now.hasMoved ? 0 : time
        stage.wake()
    }

    // The scroller of a long grid.
    private var thumbOffset = 0.0
    private func thumbRoom(_ size: CGSize) -> ClosedRange<Double> { 68...max(size.height - 96, 200) }
    private func thumb(_ frame: LiveFrame, _ top: Double) -> CGRect {
        let room = thumbRoom(frame.size), h = 54.0
        return CGRect(x: frame.split - 24, y: room.lowerBound + (frame.end > 0 ? clamp(top / frame.end, 0, 1) : 0) * (room.upperBound - room.lowerBound - h), width: 10, height: h)
    }
    private func isOverThumb(_ p: CGPoint, _ size: CGSize) -> Bool { shown.hasThumb && thumb(frame(size), lastTop).insetBy(dx: -5, dy: -6).contains(p) }
    private func showThumb(_ top: Double, _ size: CGSize, _ dt: Double, _ stage: Stage) {
        let frame = frame(size), isLong = frame.end > size.height * 2
        let isOver = stage.view.pointer.map { abs($0.x - thumb(frame, top).midX) < 14 && $0.y > 60 } ?? false
        let isOn = isLong && (sinceScroll < 1 || isAtThumb || isOver && shown.hasThumb)
        if isOn != shown.hasThumb { shown.hasThumb = isOn }
        if isOn, !listing.photos.isEmpty, let group = listing.group(of: frame.eye(top)), shown.date != listing.groups[group].name { shown.date = listing.groups[group].name }
        if sinceScroll < 1 { stage.again() }
    }

    func scroll(_ event: NSEvent, at point: CGPoint, stage: Stage) {
        let frame = frame(stage.size)
        if point.x > frame.split, !frame.isSmall { return swipe(event, stage) }
        scrollTo = nil
        var dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas { return stage.glide(by: CGSize(width: 0, height: dy * 42)) }
        let top = stage.camera.y - stage.size.height / 2, beyond = max(-top, top - frame.end, 0)
        if beyond > 0 {
            if event.momentumPhase != [] { return }  // the end is reached: it springs back
            dy *= 1 / (1 + beyond / 60)
        }
        stage.pan(by: CGSize(width: 0, height: dy))
    }
    /// Two fingers over the book turn its pages, one spread at a time.
    private func swipe(_ event: NSEvent, _ stage: Stage) {
        if event.momentumPhase != [] { return }
        // Sideways, the page follows the fingers.
        if event.phase == .began { pushed = (0, 0, nil) }
        if event.phase != [], var push = pushed {
            push.x += event.scrollingDeltaX; push.y += event.scrollingDeltaY
            if push.step == nil, abs(push.x) > 5, abs(push.x) > abs(push.y), turner.follow(0, step: push.x < 0 ? 1 : -1, on: stage) { push.step = push.x < 0 ? 1 : -1; stage.select(nil, page: nil) }
            pushed = event.phase == .ended || event.phase == .cancelled ? nil : push
            if let step = push.step {
                _ = turner.follow(clamp(-push.x * Double(step) / (frame(stage.size).page.width * 0.95), 0, 1), step: step, on: stage)
                if pushed == nil { turner.drop(turned: event.phase == .cancelled ? false : nil, on: stage) }
                return
            }
        }
        let unit = event.hasPreciseScrollingDeltas ? 1.0 : 30, now = CACurrentMediaTime()
        if now - swiped.time > 0.24 { swiped.way = 0 }
        if now < swiped.rest { return }
        swiped.time = now
        swiped.way -= (abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY) * unit
        if abs(swiped.way) > 70 { stage.select(nil, page: nil); turner.turn(to: swiped.way > 0 ? 1 : -1, on: stage); swiped = (0, now, now + 0.26) }
    }
    private var pushed: (x: Double, y: Double, step: Int?)?
    private var swiped = (way: 0.0, time: 0.0, rest: 0.0)

    func pinch(_ amount: Double, _ phase: NSEvent.Phase, at point: CGPoint, stage: Stage) {
        if phase == .began { pinched = 0 }
        pinched += amount
        if abs(pinched) > 0.35 {
            let next: ViewKind = pinched > 0 ? .book : .flow
            pinched = -.infinity
            stage.show(next)
        }
    }
    private var pinched = 0.0

    func click(_ hit: Hit?, stage: Stage) {
        let frame = frame(stage.size)
        mutedAt = stage.view.pointer; link = nil; peek = nil
        stage.changed()
        switch hit {
        case .photo(let photo) where photo.home.isLoose: clickInGrid(photo, stage)
        case .photo, .page:
            if frame.isSmall { return setShare(LiveFrame.normal, on: stage) }
            if case .page(let page) = hit { return stage.select(nil, page: page.id) }
            if case .photo(let photo) = hit { stage.select(photo.id, page: photo.home.page ?? book?.spreads[0].id) }  // always: it may be the first of two clicks, which crop
        default: stage.select(nil, page: nil)
        }
    }
    private func clickInGrid(_ photo: PhotoSpot, _ stage: Stage) {
        guard let there = book?.pages[photo.photo.id] else { return send(photo, on: stage) }
        if there.spread == stage.focused.spread { return stage.select(there.id, page: there.page) }
        followed = there.spread  // the photo under the pointer stays there
        turn(to: there.spread, on: stage)
    }

    func canDrag(_ camera: Camera, size: CGSize) -> Bool { true }
    private var isFromGrid = false
    func pickedUp(_ photo: PhotoSpot, on stage: Stage) -> PhotoSpot {
        isFromGrid = photo.home.isLoose
        link = nil; peek = nil; mutedAt = nil
        stage.changed()
        if isFromGrid, frame(stage.size).isSmall { setShare(0.5, on: stage) }
        guard photo.id.isInGrid, let there = book?.pages[photo.photo.id], let real = stage.scene.photos.first(where: { $0.id == there.id }) else { return photo }
        // The one on the page is carried, not its copy, but from here.
        stage.view.put(real.id, where: photo.id)
        return real
    }
    /// Only the grid takes a photo off its page, and only one that did not come from there.
    func takesOff(at point: CGPoint) -> Bool { !isFromGrid && point.x < frame(stage?.size ?? .zero).split }

    func back(stage: Stage) { if abs(goalShare - LiveFrame.normal) > 0.01 { setShare(LiveFrame.normal, on: stage) } else { stage.show(.canvas) } }

    func elements(on stage: Stage) -> [(id: String, name: String, rect: CGRect, press: () -> Void)] {
        let frame = frame(stage.size), window = CGRect(x: 0, y: 56, width: frame.split, height: stage.size.height - 56)
        return frame.rows(from: lastTop, to: lastTop + stage.size.height).compactMap { i in
            let photo = listing.photos[i], r = frame.rect(i).offsetBy(dx: 0, dy: -lastTop), page = book?.pages[photo.id]
            guard window.contains(r.middle) else { return nil }
            let name = if let date = stage.model.day(of: photo) { page.map { String(localized: "Photo, \(date), page \($0.number)") } ?? String(localized: "Photo, \(date), add to the open page") }
                else { page.map { String(localized: "Photo, on page \($0.number)") } ?? String(localized: "Photo, add to the open page") }
            return (photo.id, name, r, { [weak self, weak stage] in
                guard let self, let stage, let spot = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home.isLoose }) else { return }
                clickInGrid(spot, stage)
            })
        }
    }

    // For VoiceOver, whose group of photos ends at the edges of the window.
    func canScroll(_ step: Double, on stage: Stage) -> Bool { step < 0 ? lastTop > 1 : lastTop < frame(stage.size).end - 1 }
    /// By most of the window's height; then does something.
    func scroll(_ step: Double, on stage: Stage, then act: @escaping () -> Void) {
        let most: Double = stage.size.height - LiveFrame.top - 100
        scrollTo = clamp(lastTop + step * most, 0, frame(stage.size).end); arrived = act
        stage.wake()
    }

    func controls(stage: Stage) -> AnyView { AnyView(LiveControls(model: stage.model, stage: stage, live: self)) }
}
