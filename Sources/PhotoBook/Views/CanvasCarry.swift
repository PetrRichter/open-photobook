import AppKit
import BookCore

/// A spread on its way to another place in its month. The book is changed when it is put down.
struct Carried {
    let spread: UUID, month: Int, from: Int
    /// The place it would get now.
    var to: Int
    /// Where on the spread it is held, in fractions.
    let grip: CGPoint
    /// In the window.
    var point: CGPoint
}

extension CanvasPlacement {
    var isCarrying: Bool { carried != nil }

    func pickUp(_ hit: Hit?, at point: CGPoint, stage: Stage) -> Bool {
        let page: PageSpot? = switch hit {
        case .page(let page): page
        case .photo(let photo): if case .page(let id) = photo.home { stage.page(id) } else { nil }
        default: nil
        }
        guard isFar(stage.camera), let page, let month = page.month, !stage.model.isFilling(month), let block = wall?.block(month), block.spreads.count > 1,
              let from = block.spreads.firstIndex(where: { $0.id == page.spread }) else { return false }
        let shown = stage.scene.pages.filter { $0.spread == page.spread }.map(\.place.rect).reduce(CGRect.null) { $0.union($1) }, p = stage.camera.toSpace(point, stage.size)
        carried = Carried(spread: page.spread, month: month, from: from, to: from, grip: CGPoint(x: (p.x - shown.minX) / shown.width, y: (p.y - shown.minY) / shown.height), point: point)
        NSCursor.closedHand.set()
        stage.redraw(springing: true)
        return true
    }

    func carry(to point: CGPoint, stage: Stage) {
        guard let block = wall?.block(carried?.month), let now = carried else { return }
        // The middle of the spread decides, not the pointer; far beside its month it would go back.
        let rect = Self.rect(of: now, at: stage.camera.toSpace(point, stage.size))
        func far(_ i: Int) -> Double { hypot(block.cell(i).midX - rect.midX, (block.cell(i).midY - rect.midY) * 1.4) }
        let to = block.rect.insetBy(dx: -110, dy: -90).contains(rect.middle) ? block.spreads.indices.min { far($0) < far($1) } ?? now.from : now.from
        carried?.point = point; carried?.to = to
        stage.redraw(springing: to != now.to)
    }

    func putDown(isDropped: Bool, stage: Stage) {
        if hasHand || carried != nil { hasHand = false; NSCursor.arrow.set() }
        guard let done = carried else { return }
        carried = nil
        if isDropped, done.to != done.from, let block = wall?.block(done.month), block.spreads.indices.contains(done.to) {
            stage.model.edit { $0.moveSpread(done.spread, to: block.spreads[done.to].id); return [] }
            stage.refresh()
        } else { stage.redraw(springing: true) }
    }

    private static func rect(of carried: Carried, at p: CGPoint) -> CGRect {
        let w = WallShape.spread.width * raise, h = WallShape.spread.height * raise
        return CGRect(x: p.x - carried.grip.x * w, y: p.y - carried.grip.y * h, width: w, height: h)
    }

    /// The month with this spread under the pointer, and the others where they would be.
    func lay(_ now: Carried, over scene: inout StageScene, _ flat: Flat, _ block: Block, _ stage: Stage) {
        guard block.spreads.indices.contains(now.to), let from = block.spreads.firstIndex(where: { $0.id == now.spread }) else { return }
        var order = Array(block.spreads.indices)
        order.insert(order.remove(at: from), at: now.to)
        let cell = block.cell(from), big = Self.rect(of: now, at: stage.camera.toSpace(now.point, stage.size)), k = big.width / cell.width
        var ways: [UUID: CGSize] = [:]
        for (new, old) in order.enumerated() where old != from { ways[block.spreads[old].id] = CGSize(width: block.cell(new).minX - block.cell(old).minX, height: block.cell(new).minY - block.cell(old).minY) }
        func moved(_ place: Place, _ flat: Place, _ spread: UUID?) -> Place {
            var place = place
            if spread == now.spread {
                let r = flat.rect
                place.rect = CGRect(x: big.minX + (r.minX - cell.minX) * k, y: big.minY + (r.minY - cell.minY) * k, width: r.width * k, height: r.height * k)
                place.depth = 80
            } else if let spread, let way = ways[spread] { place.rect = place.rect.offsetBy(dx: way.width, dy: way.height) }
            return place
        }
        for i in scene.pages.indices where scene.pages[i].month == now.month {
            scene.pages[i].place = moved(scene.pages[i].place, flat.scene.pages[i].place, scene.pages[i].spread)
            if scene.pages[i].spread == now.spread { scene.pages[i].place.lift = 1 }
        }
        for i in flat.taken[now.month] ?? [] { scene.photos[i].place = moved(scene.photos[i].place, flat.scene.photos[i].place, flat.spreads[i]) }
        for i in scene.labels.indices { if case .spread(let id) = scene.labels[i].goal {
            if id == now.spread { scene.labels[i].place.opacity = 0 } else if let way = ways[id] { scene.labels[i].place.rect = scene.labels[i].place.rect.offsetBy(dx: way.width, dy: way.height) }
        } }
    }

    // MARK: Everything the view shows on top of its wall

    func staged(_ scene: StageScene, stage: Stage) -> StageScene {
        guard let wall, let flat else { return scene }
        var scene = scene
        if !stage.reduceMotion { for (month, fill) in stage.model.fills { look(at: month, fill.progress, in: &scene, flat) } }
        for show in fills { if let block = wall.block(show.month) { show.lay(over: &scene, flat, block) } }
        if let carried, let block = wall.block(carried.month) { lay(carried, over: &scene, flat, block, stage) }
        else if let pointed, let i = scene.photos.firstIndex(where: { $0.id == pointed }) {
            // The photo that a drag would pick up here.
            scene.photos[i].place.rect = scene.photos[i].place.rect.scaled(1.07)
            scene.photos[i].place.lift = 0.9; scene.photos[i].place.depth += 0.5
        }
        return scene
    }

    func play(_ dt: Double, stage: Stage) -> Bool {
        if dt == 0 { bookChanged(stage); return false }
        if !fills.isEmpty {
            if fills[0].move(dt) { stage.redraw(springing: true) }
            if fills[0].time > fills[0].end { fills.removeFirst(); stage.redraw(springing: true) }
        }
        if let carried, let push = Drag.push(at: carried.point, stage.size, .canvas) {
            stage.camera.x += push.width * dt / stage.camera.zoom; stage.camera.y += push.height * dt / stage.camera.zoom
            carry(to: carried.point, stage: stage)
        }
        point(stage)
        let travels = travel(dt, stage)
        map.show(self, stage, dt)
        return !fills.isEmpty || carried != nil || travels
    }

    /// What a drag would pick up rises, and the pointer becomes a hand: a spread from far, a photo from nearer.
    private func point(_ stage: Stage) {
        guard carried == nil else { return }
        var photo: PhotoID?, isHand = false
        if let p = stage.pointsAt, !stage.focused.isClose {
            if isFar(stage.camera) { isHand = stage.focused.hoveredSpread.map { id in wall?.blocks.contains { $0.spreads.count > 1 && $0.spreads.contains { $0.id == id } } ?? false } ?? false }
            else if case .photo(let spot) = stage.hit(p), spot.home != .cover(.front) { photo = spot.id; isHand = true }
        }
        if isHand != hasHand { hasHand = isHand; (isHand ? NSCursor.openHand : .arrow).set() }
        if photo != pointed { pointed = photo; stage.redraw(springing: true) }
    }
}
