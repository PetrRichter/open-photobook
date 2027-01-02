import AppKit
import BookCore
import SwiftUI

/// One spread of the finished book. While nothing turns, the stage's own pages lie on the book that `BookTurner` draws around and below
/// them; the cover lies there flat too, for the tools, while the turner shows it closed and leaning.
final class BookPlacement: Placement {
    private var last: (year: YearBook, loose: [Int: [Photo]], size: CGSize, spread: UUID?, isAtBack: Bool, scene: StageScene)?
    let turner = BookTurner(hasCase: true)
    private(set) lazy var strip = StripView()
    private var known: (year: YearBook, spreads: [Spread])?

    private func spreads(_ year: YearBook) -> [Spread] {
        if let known, known.year == year { return known.spreads }
        known = (year, year.spreads)
        return known!.spreads
    }
    private func place(_ stage: Stage) -> Int {
        let all = spreads(stage.year)
        return stage.focused.isAtBack && all.count > 1 ? all.count : all.firstIndex { $0.id == stage.focused.spread } ?? 0
    }

    func join(_ stage: Stage) {
        turner.prepare(stage)
        turner.wanted = { [unowned self] in place($0) }
        turner.shapeOf = { [unowned self] in Self.shape($0.size, $0.year, pages: (spreads($0.year).count - 1) * 2) }
        turner.alongside = { [unowned self] dt, stage in peek(stage); return strip.step(dt, stage, spreads(stage.year), open: place(stage), turner.small) }
        strip.opens = { [unowned self, unowned stage] in open($0, stage) }
        strip.wakes = { [unowned stage] in stage.wake() }
    }

    // MARK: Where things are

    /// The boards stand out beside the pages, and between them and the folded side bar is some air.
    private static let rim = 24.0
    static func shape(_ size: CGSize, _ year: YearBook, pages: Int) -> BookTurner.Shape {
        let top = 60.0, room = max(size.height - top - 138, 100), tall = year.tall
        // Of the widths that nearly fit the one whose height is closest to whole points: the turner's pictures then lie pixel on pixel.
        let most = max(min((size.width - 2 * (Rail.room + Self.rim)) / 2, room / tall), 100).rounded(.down)
        let side = (0..<12).map { most - Double($0) }.min { abs($0 * tall - ($0 * tall).rounded()) < abs($1 * tall - ($1 * tall).rounded()) }!, high = (side * tall).rounded(), middle = (top + room / 2).rounded()
        let front = CoverSheet(pages: pages, year.cover.format).trimmedFront, height = (min(high, room) * 0.92).rounded(), width = (height * front.width / front.height).rounded()
        return BookTurner.Shape(middle: CGPoint(x: (size.width / 2).rounded(), y: (middle - high / 2).rounded() + high / 2), side: side, high: high,
                                cover: CGRect(x: ((size.width - width) / 2).rounded(), y: (middle - height / 2).rounded(), width: width, height: height))
    }

    func scene(_ year: YearBook, loose: [Int: [Photo]], camera: Camera, size: CGSize, focus: Focused) -> StageScene {
        if let last, last.size == size, last.spread == focus.spread, last.isAtBack == focus.isAtBack, last.year == year, last.loose == loose { return last.scene }
        let shape = Self.shape(size, year, pages: year.pages.count)
        var scene = openSpread(year, loose, focus.spread, left: CGRect(x: shape.middle.x - shape.side, y: shape.middle.y - shape.high / 2, width: shape.side, height: shape.high))
        // The cover lies in the middle of the window, in whole points like the turner's: with half a point more or less it would get
        // wider or blurred as it comes to lie flat, on a screen that is no Retina one.
        let cover = year.coverSpots(at: shape.cover, isFitted: true)
        scene.pages[0].place.rect = cover.page.place.rect
        for photo in cover.photos { if let i = scene.photos.firstIndex(where: { $0.id == photo.id }) { scene.photos[i].place.rect = photo.place.rect } }
        // The spreads before and after lie unseen under the open one, so their photos are there before anyone turns a page.
        let all = spreads(year), open = all.firstIndex { $0.id == focus.spread } ?? 0
        // Under the closed back the last one waits like them, so that nobody touches what cannot be seen.
        let beside: [Int] = focus.isAtBack ? [open - 1, open, open + 1] : [open - 1, open + 1]
        let near = Set(beside.filter(all.indices.contains).map { all[$0].id })
        var pages: Set<UUID> = []
        for i in scene.pages.indices {
            scene.pages[i].isBound = true
            if near.contains(scene.pages[i].spread) { pages.insert(scene.pages[i].id); scene.pages[i].place.opacity = 0.005; scene.pages[i].place.depth = -2 }
        }
        for i in scene.photos.indices {
            let isNear = switch scene.photos[i].home { case .page(let id): pages.contains(id); case .cover: near.contains(all[0].id); case .loose: false }
            if isNear { scene.photos[i].place.opacity = 0.005; scene.photos[i].place.depth = -2 }
        }
        // All others stand in a row to both sides, so that coming from another view they fly past and not through each other.
        func aside(_ spread: UUID) -> Double { let i = all.firstIndex { $0.id == spread } ?? open; return near.contains(spread) ? 0 : Double(clamp(i - open, -3...3)) * 2.2 * shape.side }
        var shifts: [UUID: Double] = [:]
        for i in scene.pages.indices { let x = aside(scene.pages[i].spread); shifts[scene.pages[i].id] = x; scene.pages[i].place.rect.origin.x += x }
        for i in scene.photos.indices {
            switch scene.photos[i].home { case .page(let id): scene.photos[i].place.rect.origin.x += shifts[id] ?? 0; case .cover: scene.photos[i].place.rect.origin.x += aside(all[0].id); case .loose: break }
        }
        scene.content = CGRect(origin: .zero, size: size)
        last = (year, loose, size, focus.spread, focus.isAtBack, scene)
        return scene
    }
    func camera(for goal: Goal, _ year: YearBook, loose: [Int: [Photo]], size: CGSize, from now: Camera) -> Camera { Camera(x: size.width / 2, y: size.height / 2, zoom: 1) }
    func underTheEye(_ year: YearBook, loose: [Int: [Photo]], camera: Camera, size: CGSize) -> (spread: UUID, isClose: Bool)? { nil }
    func settle(_ camera: Camera, content: CGRect, size: CGSize, isFree: Bool, dt: Double) -> Camera { camera }
    func canDrag(_ camera: Camera, size: CGSize) -> Bool { turner.isFlat }
    /// The turner draws the book for the window, whatever the camera does: zoomed pages would grow over it.
    func zoomStep(_ amount: Double, stage: Stage) -> Bool { true }

    // MARK: Going to a page

    func go(to goal: Goal, stage: Stage) -> Bool {
        let all = spreads(stage.year)
        let spread: UUID? = switch goal { case .all: all[0].id; case .month(let month): all.first { $0.month == month }?.id; case .spread(let id), .around(let id): id }
        if let spread { stage.open(spread) }
        return true
    }
    func step(_ step: Int, stage: Stage) -> Bool { open(place(stage) + step, stage); return true }
    /// 0 is the front, one more than there are spreads the back.
    func open(_ place: Int, _ stage: Stage) {
        let all = spreads(stage.year), to = clamp(place, 0...(all.count > 1 ? all.count : 0))
        if to == all.count { (stage.tools as? Tools)?.endTyping() }  // the last pages stay the open ones, under the back
        stage.open(all[min(to, all.count - 1)].id, isAtBack: to == all.count)
    }
    func back(stage: Stage) {
        if place(stage) == 0 || stage.focused.isAtBack { stage.show(.canvas) } else { open(0, stage) }
    }
    /// A hand that still holds a page lets go of it in another view.
    func leave(_ stage: Stage) { held = nil; swipe = nil }
    /// A book that has lost its last page is no longer open behind it.
    func bookChanged(on stage: Stage) { if stage.focused.isAtBack, spreads(stage.year).count < 2 { open(0, stage) } }

    // MARK: Hands

    /// Which way the leaf under this point of the window goes, and where on its edge it is held.
    private func leaf(at p: CGPoint, corner: Double, edge: Double, beside: Double = 0) -> (forward: Bool, at: CGPoint)? {
        let forward = p.x > turner.shape.middle.x, at = turner.onLeaf(p, forward: forward), half = turner.leaves.tall / 2
        guard abs(at.y) < half + beside / 2, at.x < 1 + beside else { return nil }
        return at.x > 1 - edge || at.x > 1 - corner && abs(at.y) > half - corner ? (forward, at) : nil
    }
    private func isFree(_ stage: Stage) -> Bool { stage.drag == nil && stage.focused.photo == nil && stage.focused.page == nil }

    /// A corner rises towards the pointer.
    private func peek(_ stage: Stage) {
        guard held == nil, swipe == nil else { return }
        let near = stage.view.pointer.flatMap { p in isFree(stage) && !turner.isClosed && !stage.reduceMotion && !stage.isHeld ? leaf(at: p, corner: 0.12, edge: 0.02) : nil }
        if let near, abs(near.at.y) > turner.leaves.tall / 2 - 0.12, near.at.x <= 1 {
            let isNew = turner.leaves.isResting && turner.lift(forward: near.forward, at: near.at.y, hand: .peeking)
            if isNew || turner.leaves.isPeeking, turner.leaves.leaves.last?.isForward == near.forward, let corner = turner.leaves.leaves.last?.corner, corner.y * near.at.y > 0 {
                return turner.move(to: CGPoint(x: near.at.x - 0.07, y: near.at.y - (corner.y < 0 ? -0.06 : 0.06)))
            }
        }
        if turner.leaves.isPeeking { _ = turner.letGo(turned: false) }
    }

    private var held: (forward: Bool, start: CGPoint, offset: CGVector, isLifted: Bool, hasMoved: Bool, way: HandWay)?

    func press(_ phase: NSEvent.Phase, at point: CGPoint, time: Double, stage: Stage) -> Bool {
        if phase == .began {
            let at = place(stage), isShut = at == 0 || stage.focused.isAtBack, forward: Bool, on: CGPoint
            if isShut {
                guard spreads(stage.year).count > 1, isFree(stage), turner.shape.cover.insetBy(dx: -20, dy: -20).contains(point) else { return false }
                forward = at == 0; on = CGPoint(x: 1, y: 0)
            } else {
                guard let leaf = leaf(at: point, corner: 0.12, edge: 0.05, beside: 0.08) else { return false }
                forward = leaf.forward; on = leaf.at
            }
            stage.select(nil, page: nil)
            let isLifted = !stage.reduceMotion && turner.lift(forward: forward, at: on.y, hand: .holding)
            // While another leaf is still falling this one cannot be lifted yet; its edge lies where it always does.
            let now = isLifted ? turner.leaves.leaves.last?.at ?? on : CGPoint(x: 1, y: on.y), from = isShut ? turner.onLeaf(point, forward: forward) : on
            var way = HandWay(); way.add(now.x, at: time)
            held = (forward, point, CGVector(dx: now.x - from.x, dy: now.y - from.y), isLifted, false, way)
            return true
        }
        guard var now = held else { return false }
        if hypot(point.x - now.start.x, point.y - now.start.y) > 4 { now.hasMoved = true }
        // The leaf before has landed meanwhile: this one comes to the hand.
        if phase == .changed, !now.isLifted, now.hasMoved, !stage.reduceMotion {
            let start = turner.onLeaf(now.start, forward: now.forward)
            if turner.lift(forward: now.forward, at: start.y, hand: .holding), let at = turner.leaves.leaves.last?.at {
                now.isLifted = true; now.offset = CGVector(dx: at.x - start.x, dy: at.y - start.y)
            }
        }
        let p = turner.onLeaf(point, forward: now.forward)
        now.way.add(p.x + now.offset.dx, at: time)
        held = now
        if phase == .changed, now.isLifted, now.hasMoved {
            turner.move(to: CGPoint(x: p.x + now.offset.dx, y: p.y + now.offset.dy))
        }
        if phase == .ended {
            held = nil
            if now.isLifted { land(turner.letGo(turned: !now.hasMoved || now.way.turns), stage) }
            else if !now.hasMoved || now.way.turns { _ = step(now.forward ? 1 : -1, stage: stage) }
        }
        return true
    }
    /// A leaf that a hand has turned takes the eye along.
    private func land(_ place: Int, _ stage: Stage) { if place != self.place(stage) { open(place, stage) } else { stage.wake() } }

    /// Two fingers push the page over; it follows them.
    private var swipe: (x: Double, y: Double, forward: Bool?, isLifted: Bool)?
    private var wheel = (x: 0.0, time: 0.0)

    func scroll(_ event: NSEvent, at point: CGPoint, stage: Stage) {
        if event.phase == [] {
            // The rest of a swipe rolls on by itself, and a wheel turns in steps.
            if event.momentumPhase != [] { return }
            if event.timestamp - wheel.time > 0.25 { wheel.x = 0 }
            wheel.time = event.timestamp
            let d = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY, limit = event.hasPreciseScrollingDeltas ? 60.0 : 1
            wheel.x += d
            if abs(wheel.x) >= limit { _ = step(wheel.x < 0 ? 1 : -1, stage: stage); wheel.x = 0 }
            return
        }
        if event.phase == .began { swipe = (0, 0, nil, false) }
        guard var now = swipe else { return }
        now.x += event.scrollingDeltaX; now.y += event.scrollingDeltaY
        if now.forward == nil, abs(now.x) > 5, abs(now.x) > abs(now.y) {
            now.forward = now.x < 0
            stage.select(nil, page: nil)
            now.isLifted = !stage.reduceMotion && turner.lift(forward: now.x < 0, at: 0.5, hand: .holding)
            if !now.isLifted { _ = step(now.x < 0 ? 1 : -1, stage: stage) }
        }
        swipe = now
        if let forward = now.forward, now.isLifted { turner.move(to: clamp(now.x * (forward ? -1 : 1) / (turner.shape.side * 0.95), 0, 1)) }
        if event.phase == .ended || event.phase == .cancelled {
            swipe = nil
            if now.isLifted { land(turner.letGo(turned: event.phase == .cancelled ? false : nil), stage) }
        }
        stage.wake()
    }

    /// Fingers that close go back to the view with more overview.
    func pinch(_ amount: Double, _ phase: NSEvent.Phase, at point: CGPoint, stage: Stage) {
        if phase == .began { pinched = 0 }
        pinched = min(pinched + amount, 0)
        if pinched < -0.3 { pinched = .infinity; stage.show(.live) }
    }
    private var pinched = 0.0

    func click(_ hit: Hit?, stage: Stage) {
        switch hit {
        case .page(let page): stage.select(nil, page: page.id)
        case .photo(let photo): stage.select(photo.id, page: photo.home.page ?? stage.scene.pages.first?.id)
        default:
            // Beside the book, a click turns the page.
            if isFree(stage), !turner.isClosed, let p = stage.view.pointer, abs(p.y - turner.shape.middle.y) < turner.shape.high / 2 { _ = step(p.x > turner.shape.middle.x ? 1 : -1, stage: stage) }
            else { stage.select(nil, page: nil) }
        }
    }

    // MARK: Controls

    func controls(stage: Stage) -> AnyView { AnyView(CoverButton(stage: stage)) }
    func shelf(stage: Stage) -> AnyView { AnyView(BookStrip(stage: stage, book: self)) }
}

/// Lays the closed book straight, so that the cover can be changed on the cover itself.
struct CoverButton: View {
    let stage: Stage
    var body: some View {
        if let cover = stage.model.year.spreads.first?.id, stage.focused.spread == cover || stage.focused.isAtBack {
            let isOn = stage.focused.page != nil || stage.focused.photo != nil
            Button {
                if stage.focused.isAtBack { (stage.tools as? Tools)?.editBack(); return }
                if isOn { stage.tools?.finish() }
                stage.select(nil, page: isOn ? nil : cover)
            } label: {
                Label(isOn ? "Done" : "Edit Cover", systemImage: isOn ? "checkmark" : "pencil").font(.ui(size: 13, weight: .medium)).padding(.horizontal, ui(15)).frame(height: ui(46)).contentShape(.capsule)
            }
            .buttonStyle(.plain).pointed(Capsule()).glassEffect(.regular.interactive(), in: .capsule)
        }
    }
}

/// The year with only this spread to be seen; everything else waits, hidden, where it will be needed.
@MainActor func openSpread(_ year: YearBook, _ loose: [Int: [Photo]], _ open: UUID?, left: CGRect) -> StageScene {
    var scene = StageScene(), names = PhotoNames()
    let spreads = year.spreads, open = spreads.first { $0.id == open } ?? spreads[0], right = left.offsetBy(dx: left.width, dy: 0)
    func add(_ page: PageSpot, _ photos: [PhotoSpot]) {
        var page = page
        page.place.opacity = page.spread == open.id ? 1 : 0
        scene.pages.append(page)
        scene.photos += photos.map { var photo = $0; photo.place.opacity = page.place.opacity; return photo }
    }
    let cover = year.coverSpots(at: right), numbers = year.pageNumbers
    add(cover.page, cover.photos)
    for month in year.numbers {
        for spread in spreads where spread.month == month {
            for (page, rect, side) in [(spread.left, left, PageSpot.Side.left), (spread.right, right, .right)] {
                guard let page else { continue }
                let spots = spread.shown(page).spots(at: rect, side: side, month: month, spread: spread.id, number: numbers?[spread, isLeft: side == .left], names: &names)
                add(spots.page, spots.photos)
            }
        }
        for photo in loose[month] ?? [] {
            let rect = CGRect(x: left.midX, y: left.maxY + 100, width: 60 * photo.aspect, height: 60)
            scene.photos.append(PhotoSpot(id: names.next(photo.id), photo: photo, home: .loose(month), place: Place(rect: rect, opacity: 0, corner: 4, depth: 1)))
        }
    }
    return scene
}
