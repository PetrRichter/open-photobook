import BookCore
import Foundation

/// How a month fills itself, played from the events of the fill. The book is already changed and saved; this only holds back what shows.
/// It says where everything is at a moment, the stage's springs make the way there.
struct FillShow {
    let month: Int
    /// When a page appears, and when a photo leaves for it.
    private var pages: [UUID: Double] = [:], leaves: [String: Double] = [:]
    /// Near-identical photos, with the one that stays.
    private let twins: [String: Photo]
    let end: Double
    private(set) var time = 0.0
    /// The moments at which something changes, in order.
    private let moments: [Double]
    /// One of its pages: when that is gone, the fill was undone.
    let page: UUID

    private static let gathering = 0.5, sliding = 0.6, flight = 0.3

    /// `isAgain`: the month had pages before, so its photos gather first.
    init?(_ month: Int, _ events: [FillEvent], isAgain: Bool) {
        var order: [(page: UUID, photos: [String])] = [], twins: [String: Photo] = [:]
        for event in events {
            switch event {
            case .lookedAt: break
            case .leftOut(let photo, let twin): twins[photo.id] = twin
            case .placed(let photo, let page):
                if order.last?.page == page { order[order.count - 1].photos.append(photo.id) } else { order.append((page, [photo.id])) }
            }
        }
        guard let first = order.first else { return nil }
        self.month = month; self.twins = twins; page = first.page
        let start = (isAgain ? Self.gathering : 0.05) + (twins.isEmpty ? 0 : Self.sliding), step = min(1.5 / Double(order.count), 0.35)
        for (i, (page, photos)) in order.enumerated() {
            let now = start + Double(i) * step
            pages[page] = now
            for (k, photo) in photos.enumerated() { leaves[photo] = now + 0.08 + min(Double(k) * 0.035, 0.3) }
        }
        slide = isAgain ? Self.gathering : 0.05
        last = start + Double(order.count - 1) * step
        let landed = leaves.values.map { $0 + Self.flight }
        end = (landed.max() ?? 0) + 0.15
        moments = (Array(pages.values) + leaves.values + landed + [slide]).sorted()
    }
    private let slide, last: Double

    /// True when something changes now.
    mutating func move(_ dt: Double) -> Bool {
        let before = time
        time += dt
        return moments.contains { $0 > before && $0 <= time } || before == 0
    }

    /// Several months run through the wall like a wave: each begins shortly after the one before it.
    static func move(_ shows: inout [FillShow], _ dt: Double) -> Bool {
        var isNew = false, before = Double.infinity
        for i in shows.indices where before >= 0.4 {
            before = shows[i].time
            isNew = shows[i].move(dt) || isNew
        }
        let count = shows.count
        shows.removeAll { $0.time > $0.end }
        return isNew || shows.count < count
    }

    /// The scene as it is now, instead of `flat`, which shows the finished month.
    @MainActor func lay(over scene: inout StageScene, _ flat: CanvasPlacement.Flat, _ block: CanvasPlacement.Block) {
        for i in scene.pages.indices where scene.pages[i].month == month && time < pages[scene.pages[i].id] ?? last {
            scene.pages[i].place.opacity = 0
            scene.pages[i].place.rect = scene.pages[i].place.rect.scaled(0.9)
        }
        for i in scene.labels.indices { if case .spread(let id) = scene.labels[i].goal, time < pages[id] ?? 0 { scene.labels[i].place.opacity = 0 } }
        let taken = flat.taken[month] ?? [], photos = taken.map { scene.photos[$0].photo }
        let pile = Dictionary(zip(photos.map(\.id), CanvasPlacement.pile(photos, in: block))) { a, _ in a }
        for i in taken {
            let photo = scene.photos[i].photo
            guard let waiting = pile[photo.id] else { continue }
            if let twin = twins[photo.id] {
                // It hides behind the one that stays, and shows again when that one leaves.
                guard time < (leaves[twin.id] ?? last) + 0.12 else { continue }
                scene.photos[i].place = waiting
                if time >= slide, let other = pile[twin.id] {
                    let side = max(other.rect.width, other.rect.height), long = max(waiting.rect.width, waiting.rect.height)
                    scene.photos[i].place = Place(rect: waiting.rect.offsetBy(dx: other.rect.midX - waiting.rect.midX + side * 0.05, dy: other.rect.midY - waiting.rect.midY + side * 0.05).scaled(side / long),
                                                  turn: other.turn + 0.07, corner: other.corner, lift: other.lift, depth: other.depth - 0.0005)
                }
            } else if let leaves = leaves[photo.id] {
                if time < leaves { scene.photos[i].place = waiting; scene.photos[i].crop = Crop() }
                else if time < leaves + Self.flight {
                    scene.photos[i].place.rect = scene.photos[i].place.rect.scaled(1.12)
                    scene.photos[i].place.turn = (steady(photo.id, 5) - 0.5) * 0.24
                    scene.photos[i].place.lift = 1
                    scene.photos[i].place.depth = 5
                }
            }
        }
    }
}

extension CanvasPlacement {
    /// The photos that are being looked at rise under a lens of glass, which goes where the work really is.
    func look(at month: Int, _ progress: Double, in scene: inout StageScene, _ flat: Flat) {
        guard let taken = flat.taken[month], !taken.isEmpty, progress > 0, progress < BookModel.Fill.looking else { return }
        let now = min(Int(progress / BookModel.Fill.looking * Double(taken.count)), taken.count - 1), few = taken[now..<min(now + 3, taken.count)]
        var middle = CGPoint.zero, side = 0.0
        for i in few { let at = scene.photos[i].place.rect.middle; middle.x += at.x / Double(few.count); middle.y += at.y / Double(few.count) }
        for i in taken { let r = scene.photos[i].place.rect; side += max(r.width, r.height) / Double(taken.count) }
        let radius = side * 1.15
        for i in taken {
            var place = scene.photos[i].place
            let near = smooth(1 - hypot(place.rect.midX - middle.x, place.rect.midY - middle.y) / (radius * 1.5))
            if near <= 0 { continue }
            place.rect = place.rect.scaled(1 + 0.4 * near)
            place.lift = max(place.lift, near); place.depth += near; place.turn *= 1 - near
            scene.photos[i].place = place
        }
        scene.lenses.append(LensSpot(id: month, place: Place(rect: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius), depth: 3)))
    }

    func skip(_ hit: Hit?, stage: Stage) -> Bool {
        if fills.isEmpty { return false }
        let months = Set(fills.map(\.month))
        fills = []
        stage.redraw(springing: true)
        return switch hit {
        case .page(let page): page.month.map(months.contains) ?? false
        case .photo(let photo): switch photo.home { case .loose(let its): months.contains(its); case .page(let page): stage.page(page)?.month.map(months.contains) ?? false; case .cover: false }
        case .label(let label): months.contains { label.goal == .month($0) }
        case nil: true
        }
    }

    /// The book changed. A month that was just filled gets its show; one that was undone loses it.
    func bookChanged(_ stage: Stage) {
        fills.removeAll { stage.year.page($0.page) == nil }
        guard let new = stage.model.lastFill, !stage.reduceMotion else { return }
        let old = Set(stage.scene.pages.map(\.id))
        guard let show = FillShow(new.month, new.events, isAgain: stage.scene.pages.contains { $0.month == new.month }), show.page != seen else { return }
        seen = show.page
        if stage.year.page(show.page) != nil, !old.contains(show.page) { fills.append(show) }
    }
}
