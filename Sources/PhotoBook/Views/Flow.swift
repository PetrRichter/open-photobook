import AppKit
import BookCore
import SwiftUI

/// All months below each other, one unit per point. With `camera.morph` at 0 every photo stands in rows, at 1 on its page or, dimmed,
/// under the pages it was taken with, at -1 in the wall that shows the whole year at once; in between each photo is on its way.
final class FlowPlacement: Placement {
    /// Where the photos can stand. Rows and wall count from their own top; `camera.rows` moves them.
    enum Stand { case rows, pages, wall }
    /// A photo's three places, and a small one on its page in the wall, for the month under the pointer.
    private struct Way { var spot: PhotoSpot; let row: CGRect; let month: Int; var wall = CGRect.zero, small: PhotoSpot? }
    private struct Leaf { var spot: PageSpot; let row: CGRect; var wall = CGRect.zero }
    /// `width` is for a font of one point.
    private struct Name { let spot: LabelSpot; let row, page: CGRect; let width: Double; var isMonth: Bool { spot.weight == .bold } }
    /// Where the scrubber stops: a spread, or a month without pages.
    struct Stop: Equatable { let spread: Spread?, month: Int?, name: String, photos: Int; let row, page: Double }
    private struct Sheet {
        let year: YearBook, loose: [Int: [Photo]], size: CGSize, side: Double
        var photos: [Way] = [], pages: [Leaf] = [], names: [Name] = []
        typealias Leaves = (id: UUID, row: CGRect, page: CGRect, hasLoose: Bool, rest: ClosedRange<Double>)
        var spreads: [Leaves] = [], stops: [Stop] = []
        var months: [Int: (row: Double, page: Double)] = [:], cells: [Int: CGRect] = [:], isFilled: Set<Int> = []
        var rowsHeight = 0.0, pagesHeight = 0.0
        /// Kept for the ends, where only names depend on the camera.
        var atRows = StageScene(), atPages = StageScene(), atWall = StageScene()
        func height(_ stand: Stand) -> Double { switch stand { case .rows: rowsHeight; case .pages: pagesHeight; case .wall: size.height } }
    }
    private var sheet: Sheet?
    /// Where in the window the top of a double page may come to rest, so that the names around it are whole: below those that stay at the top;
    /// under a later trip's name so far down that the name stands at its own place; and first in its month so high that the month before is gone.
    private static let rest = (below: 90.0...Double.infinity, trip: 134.0...Double.infinity, month: 0.0...126.0)
    static let dimmed = 0.42

    /// Set by the stage: the open side bar has room of its own, the folded one stands beside the pages.
    var hasOpenBar = false
    /// How wide a page is.
    func pageSide(_ size: CGSize, _ tall: Double = 1) -> Double {
        let beside = hasOpenBar ? 85 : Rail.trailing(.flow) + Rail.width + 6
        return max(min(size.width / 2 - beside, (size.height - 190) * 0.8 / tall), 120).rounded()
    }
    /// How high the cover is.
    private func coverHeight(_ size: CGSize, _ tall: Double) -> Double { (pageSide(size, tall) * tall * 0.86).rounded() }

    // MARK: The places

    private func sheet(_ year: YearBook, _ loose: [Int: [Photo]], _ size: CGSize) -> Sheet {
        let tall = year.tall, side = pageSide(size, tall)
        if let sheet, sheet.size == size, sheet.side == side, sheet.year == year, sheet.loose == loose { return sheet }
        var new = Sheet(year: year, loose: loose, size: size, side: side)
        let high = side * tall, left = (size.width / 2 - side).rounded(), base = clamp(size.width * 0.17, 150, 250)
        var names = PhotoNames(), row = 96.0, page = 86.0

        /// Rows from edge to edge, each photo whole.
        func stand(_ photos: [Photo]) -> [CGRect] {
            let total = photos.map(\.aspect).reduce(0, +), lines = max(1, Int((total * base / size.width).rounded()))
            var rects: [CGRect] = [], done = 0.0, i = 0
            for line in 1...lines {
                var end = i, sum = 0.0
                while end < photos.count, line == lines || done + sum + photos[end].aspect / 2 < total * Double(line) / Double(lines) { sum += photos[end].aspect; end += 1 }
                done += sum
                if end == i { continue }
                let width = size.width - 3 * Double(end - i - 1), height = min(width / sum, size.height * 0.5)
                var x = 0.0
                for photo in photos[i..<end] { rects.append(CGRect(x: x, y: row, width: height * photo.aspect, height: height)); x += height * photo.aspect + 3 }
                row += height + 3; i = end
            }
            return rects
        }
        /// Loose photos under their pages, all of one height.
        func line(_ photos: [Photo], height: Double) -> [CGRect] {
            var x = left
            let rects = photos.map { photo -> CGRect in
                let w = height * photo.aspect
                if x > left, x + w > left + 2 * side { x = left; page += height + 9 }
                defer { x += w + 9 }
                return CGRect(x: x, y: page, width: w, height: height)
            }
            if !photos.isEmpty { page += height }
            return rects
        }

        // The cover.
        let big = coverHeight(size, tall), small = min(size.height * 0.36, big)
        let cover = year.coverSpots(at: CGRect(x: size.width / 2 - big / tall / 2, y: page, width: big / tall, height: big))
        let shrunk = year.coverSpots(at: CGRect(x: size.width / 2 - small / tall / 2, y: row, width: small / tall, height: small))
        let shut = year.coverSpots(at: FlowWall.cover(size, tall)), numbers = year.pageNumbers
        new.pages.append(Leaf(spot: cover.page, row: shrunk.page.place.rect, wall: shut.page.place.rect))
        for (photo, before) in zip(cover.photos, shrunk.photos) { new.photos.append(Way(spot: photo, row: before.place.rect, month: 0, wall: shut.photos[0].place.rect)) }
        new.stops.append(Stop(spread: year.spreads[0], month: nil, name: String(localized: "Cover"), photos: 0, row: 0, page: 0))
        new.spreads.append((cover.page.spread, shrunk.page.place.rect, cover.page.place.rect, false, 0...Double.infinity))
        page += big + 44; row += small + 20

        for month in year.numbers {
            let book = year.month(month), aside = loose[month] ?? [], isBroken = year.unreadable.contains(.month(month))
            let spreads = book.map { yearPages([$0]) } ?? []
            if spreads.isEmpty && aside.isEmpty && !isBroken { continue }
            row += 74; page += 104
            new.months[month] = (row, page)
            let title = LabelSpot(id: "month \(month)", text: year.name(month), detail: isBroken ? String(localized: "cannot be read") : spreads.isEmpty ? String(localized: "\(aside.count) photos") : "", weight: .bold, goal: .month(month), place: Place(rect: .zero))
            new.names.append(Name(spot: title, row: CGRect(x: 20, y: row - 44, width: 0, height: 26), page: CGRect(x: left, y: page - 50, width: 0, height: 28), width: Self.width(of: title.text, 1)))
            if spreads.isEmpty {
                new.stops.append(Stop(spread: nil, month: month, name: year.name(month), photos: aside.count, row: row, page: page))
                let rows = stand(aside), rects = line(aside, height: (size.height * 0.15).rounded())
                for ((photo, before), rect) in zip(zip(aside, rows), rects) {
                    new.photos.append(Way(spot: PhotoSpot(id: names.next(photo.id), photo: photo, home: .loose(month), place: Place(rect: rect, corner: 6)), row: before, month: month))
                }
                continue
            }

            new.isFilled.insert(month)
            // Every loose photo belongs to the spread with the photo taken closest to it, or for now to the one it was just taken off.
            let mine = year.spreads.filter { $0.month == month }
            var beside: [UUID: [Photo]] = [:]
            for photo in aside {
                let before = takenOff[photo.id], nearest = mine.first { $0.id == before } ?? mine.min { $0.gap(to: photo) < $1.gap(to: photo) }
                if let nearest { beside[nearest.id, default: []].append(photo) }
            }
            var ids: [UUID: [PhotoID]] = [:]  // named in the order all placements share: pages first, then loose
            for leaf in spreads { ids[leaf.id] = leaf.placed.map { names.next($0.id) } }
            let looseIDs = Dictionary(aside.map { ($0.id, names.next($0.id)) }) { a, _ in a }

            var at = 0
            while at < mine.count {
                var end = at
                while end < mine.count, mine[end].trip == mine[at].trip { end += 1 }
                let group = mine[at..<end]
                if at > 0 { row += 54; page += 74 }
                if let trip = group.first?.trip {
                    let label = LabelSpot(id: "trip \(group.first!.id)", text: trip, weight: .medium, goal: .spread(group.first!.id), place: Place(rect: .zero))
                    // The first trip stands next to the month's name.
                    new.names.append(Name(spot: label, row: CGRect(x: 20, y: row - (at == 0 ? 40 : 36), width: 0, height: 20), page: CGRect(x: left, y: page - (at == 0 ? 46 : 40), width: 0, height: 22), width: 0))
                }
                let all = (group.flatMap { [$0.left, $0.right].compactMap { $0 }.flatMap(\.placed).map(\.photo) + (beside[$0.id] ?? []) }).sorted { ($0.date, $0.id) < ($1.date, $1.id) }
                let rows = Dictionary(zip(all.map(\.id), stand(all))) { a, _ in a }
                for spread in group {
                    var box = CGRect.null
                    for (leaf, side2) in [(spread.left, PageSpot.Side.left), (spread.right, .right)] {
                        guard let leaf else { continue }
                        var unused = PhotoNames()
                        let rect = CGRect(x: left + (side2 == .right ? side : 0), y: page, width: side, height: high)
                        let spots = spread.shown(leaf).spots(at: rect, side: side2, month: month, spread: spread.id, number: numbers?[spread, isLeft: side2 == .left], names: &unused)
                        var middle = CGPoint.zero
                        for photo in spots.photos {
                            let index = leaf.placed.firstIndex { $0.id == photo.photo.id }!, before = rows[photo.photo.id] ?? rect
                            new.photos.append(Way(spot: PhotoSpot(id: ids[leaf.id]![index], photo: photo.photo, home: photo.home, place: photo.place, crop: photo.crop, edge: photo.edge), row: before, month: month))
                            middle.x += before.midX / Double(spots.photos.count); middle.y += before.midY / Double(spots.photos.count)
                            box = box.union(before)
                        }
                        if spots.photos.isEmpty { middle = CGPoint(x: size.width / 2, y: row) }
                        let seed = side * 0.54
                        new.pages.append(Leaf(spot: spots.page, row: CGRect(x: middle.x - seed / 2, y: middle.y - seed * tall / 2, width: seed, height: seed * tall)))
                    }
                    new.stops.append(Stop(spread: spread, month: month, name: year.name(month), photos: 0, row: box.isNull ? row : box.midY, page: page + high / 2))
                    let place = CGRect(x: left, y: page, width: 2 * side, height: high), under = beside[spread.id] ?? []
                    let rest = spread.id != group.first?.id ? Self.rest.below : at == 0 ? Self.rest.month : spread.trip != nil ? Self.rest.trip : Self.rest.below
                    new.spreads.append((spread.id, box.isNull ? CGRect(x: 0, y: row, width: size.width, height: 1) : box, place, !under.isEmpty, rest))
                    page += high
                    if under.isEmpty { page += 54 } else {
                        // Under a later trip's pages, which rest lowest, they still end above the bar.
                        page += 28
                        for (photo, rect) in zip(under, line(under, height: (size.height * 0.104).rounded())) {
                            new.photos.append(Way(spot: PhotoSpot(id: looseIDs[photo.id]!, photo: photo, home: .loose(month), place: Place(rect: rect, opacity: Self.dimmed, corner: 6, depth: 0.5)), row: rows[photo.id] ?? rect, month: month))
                        }
                        page += 40
                    }
                }
                at = end
            }
        }
        new.rowsHeight = row + 110; new.pagesHeight = page + 90
        hang(&new)
        new.atPages = Self.scene(new, Camera(morph: 1)); new.atRows = Self.scene(new, Camera(morph: 0)); new.atWall = Self.scene(new, Camera(morph: -1))
        sheet = new
        return new
    }

    /// The wall: every month a cell full of its photos in the order they were taken, and in it, unseen, its pages in miniature.
    private func hang(_ sheet: inout Sheet) {
        let months = sheet.months.keys.sorted()
        for (month, cell) in zip(months, FlowWall.cells(months.count, sheet.size)) {
            sheet.cells[month] = cell
            let mine = sheet.photos.indices.filter { sheet.photos[$0].month == month }.sorted { a, b in
                let a = sheet.photos[a].spot.photo, b = sheet.photos[b].spot.photo
                return (a.date, a.id) < (b.date, b.id)
            }
            for (i, rect) in zip(mine, FlowWall.mosaic(mine.map { sheet.photos[$0].spot.photo.aspect }, in: FlowWall.photos(cell))) { sheet.photos[i].wall = rect }
            var small: [PhotoID: PhotoSpot] = [:]
            let spreads = sheet.stops.compactMap(\.spread).filter { $0.month == month }
            for (spread, rect) in zip(spreads, FlowWall.spreads(spreads.count, in: cell, sheet.year.tall)) {
                for (page, side) in [(spread.left, PageSpot.Side.left), (spread.right, .right)] {
                    guard let page, let leaf = sheet.pages.firstIndex(where: { $0.spot.id == page.id }) else { continue }
                    var unused = PhotoNames()
                    sheet.pages[leaf].wall = CGRect(x: side == .left ? rect.minX : rect.midX, y: rect.minY, width: rect.width / 2, height: rect.height)
                    for spot in spread.shown(page).spots(at: sheet.pages[leaf].wall, side: side, month: month, spread: spread.id, number: nil, names: &unused).photos { small[PhotoID(photo: spot.photo.id)] = spot }
                }
            }
            for i in mine where !sheet.photos[i].spot.home.isLoose { sheet.photos[i].small = small[PhotoID(photo: sheet.photos[i].spot.photo.id)] }
        }
    }

    static func width(of text: String, _ size: Double) -> Double { NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold)]).size().width }

    /// Photos that were just taken off a double page, and which one: they lie under it as long as it is in sight, or they would seem lost.
    private var takenOff: [String: UUID] = [:]
    func bookChanged(on stage: Stage) { noteTakenOff(stage.year, stage.loose, stage.camera, stage.size) }
    func noteTakenOff(_ year: YearBook, _ loose: [Int: [Photo]], _ camera: Camera, _ size: CGSize) {
        guard let sheet, sheet.year != year || sheet.loose != loose else { return }
        let seen = camera.visible(size), inRows = camera.morph < 0.5
        let inSight = Set(sheet.spreads.filter { (inRows ? $0.row : $0.page).intersects(seen) }.map(\.id)), free = Set(loose.values.joined().map(\.id))
        takenOff = takenOff.filter { inSight.contains($0.value) && free.contains($0.key) }
        for way in sheet.photos where free.contains(way.spot.photo.id) {
            guard let page = way.spot.home.page, let spread = sheet.pages.first(where: { $0.spot.id == page })?.spot.spread, inSight.contains(spread) else { continue }
            takenOff[way.spot.photo.id] = spread
        }
    }

    // MARK: In between

    /// The two places the photos are between, and how far they are from the first to the second. Only the first one is ever moved by `camera.rows`.
    static func leg(_ morph: Double) -> (from: Stand, to: Stand, part: Double) {
        morph <= 0 ? (.rows, .wall, -morph) : morph <= 1 ? (.rows, .pages, morph) : (.wall, .pages, 2 - morph)
    }
    /// How much of a wall it is, 0 to 1.
    static func wallness(_ morph: Double) -> Double { morph < 0 ? -morph : max(morph - 1, 0) }

    func scene(_ year: YearBook, loose: [Int: [Photo]], camera: Camera, size: CGSize, focus: Focused) -> StageScene {
        let sheet = sheet(year, loose, size)
        var scene = camera.morph == 1 ? sheet.atPages : camera.rows != 0 ? Self.scene(sheet, camera) : camera.morph == 0 ? sheet.atRows : camera.morph == -1 ? sheet.atWall : Self.scene(sheet, camera)
        scene.labels = Self.names(sheet, camera)
        shown = (scene.labels, camera)
        scene.edge = clamp((camera.y - size.height / 2 - scene.content.minY - 16) / 60, 0, 1) * clamp(1 - 3 * Self.wallness(camera.morph), 0, 1)
        return scene
    }

    private static func content(_ sheet: Sheet, _ camera: Camera) -> CGRect {
        let (from, to, part) = leg(camera.morph)
        return CGRect(x: 0, y: mix(camera.rows, 0, part), width: sheet.size.width, height: mix(sheet.height(from), sheet.height(to), part))
    }

    private static func scene(_ sheet: Sheet, _ camera: Camera) -> StageScene {
        let late = 0.4, (from, to, part) = leg(camera.morph), isWall = from == .wall || to == .wall
        /// Things near the anchor leave first, the others follow.
        func share(_ rect: CGRect) -> Double {
            part <= 0 ? 0 : part >= 1 ? 1 : smooth(part * (1 + late) - late * min(hypot(rect.midX - camera.anchorX, rect.midY - camera.anchorY) / 900, 1))
        }
        func between(_ a: CGRect, _ b: CGRect, _ p: Double) -> CGRect {
            let a = a.offsetBy(dx: 0, dy: camera.rows)
            if p <= 0 { return a }
            if p >= 1 { return b }
            return CGRect(x: mix(a.minX, b.minX, p), y: mix(a.minY, b.minY, p), width: mix(a.width, b.width, p), height: mix(a.height, b.height, p))
        }
        func rect(_ way: Way, _ stand: Stand) -> CGRect { switch stand { case .rows: way.row; case .pages: way.spot.place.rect; case .wall: way.wall } }
        func rect(_ leaf: Leaf, _ stand: Stand) -> CGRect { switch stand { case .rows: leaf.row; case .pages: leaf.spot.place.rect; case .wall: leaf.wall } }
        /// In the wall, months without pages are paler.
        func opacity(_ way: Way, _ stand: Stand) -> Double { stand == .wall && way.month > 0 && !sheet.isFilled.contains(way.month) ? FlowWall.pale : way.spot.place.opacity }

        var scene = StageScene()
        scene.content = content(sheet, camera)
        scene.pages = sheet.pages.map { leaf in
            var spot = leaf.spot
            let p = share(isWall ? leaf.wall : leaf.row)
            spot.place.rect = between(rect(leaf, from), rect(leaf, to), p)
            if leaf.spot.side != .front { spot.place.opacity = to == .pages ? smooth((p - 0.12) / 0.32) : 0 }
            return spot
        }
        scene.photos = sheet.photos.map { way in
            var spot = way.spot
            let p = share(isWall ? way.wall : way.row), isCover = way.month == 0
            if p >= 1, to == .pages { return spot }
            let a = rect(way, from), b = rect(way, to), onPage = to == .pages ? p : 0
            var place = between(a, b, p)
            spot.place.opacity = mix(opacity(way, from), opacity(way, to), p)
            if !isCover {
                spot.crop = Crop(x: mix(0.5, spot.crop.x, onPage), y: mix(0.5, spot.crop.y, onPage), zoom: mix(1, spot.crop.zoom, onPage))
                spot.place.corner = spot.place.corner * onPage
                spot.edge?.width *= onPage
            }
            if p > 0, p < 1, !isCover {  // photos fly in a slight arc, lifted off the table
                let dx = b.midX - a.midX, dy = b.midY - a.midY - camera.rows, length = max(hypot(dx, dy), 1)
                let s = sin(.pi * p), side = dx > 0 ? 1.0 : -1.0, bow = min(46, length * 0.09) * s * side
                place = place.offsetBy(dx: -dy / length * bow, dy: dx / length * bow * 0.6).scaled(1 + 0.07 * s * min(1, length / 260))
                spot.place.turn = s * side * 0.055 * min(1, length / 420)
                spot.place.lift = s * min(1, length / 160)
                spot.place.depth = (spot.home.isLoose ? 1 : 2) + p * 0.5
            }
            spot.place.rect = place
            return spot
        }
        // The colours of the cover spread out from behind it.
        let wall = wallness(camera.morph)
        if wall > 0, let photo = sheet.photos.first, photo.month == 0 {
            let far = FlowWall.hero(sheet.size).offsetBy(dx: 0, dy: from == .wall ? camera.rows : 0)
            scene.glow = StageScene.Glow(photo: photo.spot.photo, rect: wall >= 1 ? far : {
                let near = scene.pages[0].place.rect, k = smooth(wall)
                return CGRect(x: mix(near.minX, far.minX, k), y: mix(near.minY, far.minY, k), width: mix(near.width, far.width, k), height: mix(near.height, far.height, k))
            }())
        }
        return scene
    }

    /// Names stay at the top, under the window's own title and buttons, until the next one pushes them away.
    private static let stuck = (top: 60.0, size: 21.0, small: 17.0)
    /// So far below that a name begins to change into the one that stays.
    private static let glide = 34.0

    private static func names(_ sheet: Sheet, _ camera: Camera) -> [LabelSpot] {
        let (from, to, part) = leg(camera.morph), wall = wallness(camera.morph), p = smooth(part)
        var labels: [LabelSpot] = []
        if wall < 1 {
            let top = camera.y - sheet.size.height / 2 + stuck.top
            // Names would cross pages on the way, light on white in dark mode.
            let away = wall > 0 ? clamp(1 - 4 * wall, 0, 1) : part <= 0 || part >= 1 ? 1 : clamp(1 - 2.2 * sin(.pi * p), 0, 1)
            let places = sheet.names.map { name -> CGRect in
                if from == .wall { return name.page }
                let row = name.row.offsetBy(dx: 0, dy: camera.rows)
                if to == .wall { return row }
                return CGRect(x: mix(row.minX, name.page.minX, p), y: mix(row.minY, name.page.minY, p), width: 0, height: mix(row.height, name.page.height, p))
            }
            var month = 0, x = 0.0  // the month's name before this one, and where a trip's name stands beside it
            var nextMonth = Array(repeating: Double.infinity, count: places.count + 1)
            for i in places.indices.reversed() { nextMonth[i] = sheet.names[i].isMonth ? places[i].minY : nextMonth[i + 1] }
            for (i, name) in sheet.names.enumerated() {
                var spot = name.spot, r = places[i]
                let free = clamp((r.minY - top) / glide, 0, 1), isMonth = name.isMonth, line = isMonth ? top : top + 3, end = nextMonth[i + 1] - 36
                r.size.height = mix(isMonth ? stuck.size : stuck.small, r.height, free)
                if isMonth { month = i; x = r.minX + name.width * r.height + 12 }
                r.origin.x = isMonth || i == month + 1 ? (isMonth ? r.minX : x) : mix(x, r.minX, free)
                let next = !isMonth && i + 1 < places.count && !sheet.names[i + 1].isMonth ? places[i + 1].minY - 30 : .infinity
                let y = min(max(r.minY, line), end + (isMonth ? 0 : 3), next), isStuck = y > places[i].minY
                // A trip's name goes before the next trip's comes near: nothing of its own is left below it then.
                let isOwn = isStuck && next < .infinity ? clamp((next - 20 - line) / 20, 0, 1) : 1
                spot.place = Place(rect: CGRect(x: r.minX, y: y, width: 0, height: r.height), opacity: (isMonth ? 0.94 : 0.6) * away * isOwn * clamp(1 - (line - y) / 20, 0, 1), depth: 5, isInWindow: isStuck)
                labels.append(spot)
            }
        }
        if wall > 0.7 {
            for (month, cell) in sheet.cells.sorted(by: { $0.key < $1.key }) {
                labels.append(LabelSpot(id: "wall \(month)", text: PagePainter.fitted(sheet.year.name(month), width: cell.width - 64, height: 17), weight: .bold, goal: .month(month),
                                        place: Place(rect: CGRect(x: cell.minX + 10, y: cell.minY + 5 + (from == .wall ? camera.rows : 0), width: 0, height: 17), opacity: 0.94 * (wall - 0.7) / 0.3, depth: 5)))
            }
        }
        return labels
    }

    // MARK: The camera

    private static func isWall(_ morph: Double) -> Bool { morph < -0.5 || morph > 1.5 }

    func camera(for goal: Goal, _ year: YearBook, loose: [Int: [Photo]], size: CGSize, from now: Camera) -> Camera {
        let sheet = sheet(year, loose, size), inRows = now.morph < 0.5
        var c = Camera(x: size.width / 2, y: size.height / 2, zoom: 1, morph: inRows ? 0 : 1)
        switch goal {
        case .all: if Self.isWall(now.morph) { c.morph = -1 }
        case .month(let number):
            guard let top = sheet.months[number] else { break }
            // Its name comes to rest just below the place where names stay, so that the one before it is gone.
            c.y = (inRows ? top.row - 120 : top.page - 126) + size.height / 2
            // After a short month the next name would already be above the middle, and the title would call it that month.
            if let next = sheet.months.filter({ $0.key > number }).min(by: { $0.key < $1.key })?.value { c.y = min(c.y, inRows ? next.row - 45 : next.page - 51) }
        case .spread(let id), .around(let id):
            guard let spread = sheet.spreads.first(where: { $0.id == id }) else { break }
            c.y = inRows ? spread.row.midY + 14 : Self.landing(spread, size)
        }
        c.y = Self.limits(Self.content(sheet, c), size).clamped(c.y)
        return c
    }

    /// The height of the camera that shows this double page.
    private static func landing(_ spread: Sheet.Leaves, _ size: CGSize) -> Double {
        // Loose photos below come out from under the bar, as far as the page stays below the names.
        let top: Double = size.height / 2 - 14 - spread.page.height / 2, higher: Double = spread.hasLoose ? min(top, max(top - 30, 90)) : top
        return spread.page.midY + 14 + top - clamp(higher, spread.rest.lowerBound, spread.rest.upperBound)
    }

    private static func limits(_ content: CGRect, _ size: CGSize) -> ClosedRange<Double> {
        let low = content.minY + size.height / 2
        return low...max(low, content.maxY - size.height / 2)
    }

    /// The last one before the wall, where nothing is nearer than anything else.
    private var eye: UUID?
    func underTheEye(_ year: YearBook, loose: [Int: [Photo]], camera: Camera, size: CGSize) -> (spread: UUID, isClose: Bool)? {
        let spreads = sheet(year, loose, size).spreads, inRows = camera.morph < 0.5
        if camera.morph < 0 || camera.morph > 1, let eye, spreads.contains(where: { $0.id == eye }) { return (eye, false) }
        eye = spreads.min { a, b in abs((inRows ? a.row.midY + camera.rows : a.page.midY) - camera.y) < abs((inRows ? b.row.midY + camera.rows : b.page.midY) - camera.y) }?.id
        return eye.map { ($0, camera.morph == 1) }
    }

    /// While the photos are on their way, the camera is somewhere between the heights where it stood or will stand at both ends. `low` is the
    /// smaller of the two ends' `morph`, `y` where this has put the camera: whoever moved it since moves both ends.
    private var way: (low: Double, from: Double, to: Double, y: Double)?
    /// A morph that runs by itself.
    private var run: (from: Double, to: Double, time: Double, duration: Double)?

    func settle(_ camera: Camera, content: CGRect, size: CGSize, isFree: Bool, dt: Double) -> Camera {
        var c = camera
        if var now = run {
            now.time += dt
            let x = min(now.time / now.duration, 1), eased = x < 0.5 ? 2 * x * x * 0.9 + x * 0.1 : 1 - (2 * (1 - x) * (1 - x) * 0.9 + (1 - x) * 0.1)
            run = x >= 1 ? nil : now
            c = moved(c, to: x >= 1 ? now.to : mix(now.from, now.to, eased), stays: false, size)
        }
        guard isFree, run == nil, let sheet else { return c }
        let e = approach(0.09, dt)
        c.x += (size.width / 2 - c.x) * e
        c.zoom += (1 - c.zoom) * e
        c.y += (Self.limits(Self.content(sheet, c), size).clamped(c.y) - c.y) * e
        return c
    }

    /// Goes to this `morph`, through the places in between. With `stays` the photo under the point keeps its height in the window;
    /// otherwise its page or row comes to the middle.
    func moved(_ camera: Camera, to morph: Double, at point: CGPoint? = nil, stays: Bool, _ size: CGSize) -> Camera {
        var c = camera
        while c.morph != morph {
            let isUp = morph > c.morph
            c = started(c, isUp: isUp, at: point, stays: stays, size)
            guard var now = way else { return c }
            c.morph = isUp ? min(morph, now.low + 1) : max(morph, now.low)
            let by = c.y - now.y, part = Self.leg(c.morph).part
            now.from += by; now.to += by
            c.y = mix(now.from, now.to, smooth(part)); now.y = c.y
            way = now
            if c.morph != c.morph.rounded() { continue }
            // Arrived where things were moved down: they start at zero again.
            way = nil
            if c.morph == 0 || c.morph == 2 { c.y -= c.rows }
            c.rows = 0
            if c.morph == 2 { c.morph = -1; if morph == 2 { break } }
        }
        return c
    }

    /// Before photos leave a place, puts rows, wall and pages where the photo under the point has the same height in both.
    private func started(_ camera: Camera, isUp: Bool, at point: CGPoint?, stays: Bool, _ size: CGSize) -> Camera {
        let low = isUp ? camera.morph.rounded(.down) : camera.morph.rounded(.up) - 1
        if let way, way.low == low { return camera }
        guard let sheet else { return camera }
        var c = camera
        // Prepared for the other direction, but not left.
        if c.morph == 0 || c.morph == 2 { c.y -= c.rows; c.rows = 0 }
        let (from, to, _) = Self.leg(low + 0.5), isFirst = c.morph == (low == 1 ? 2 : 0), now = isFirst ? from : to
        func rect(_ way: Way, _ stand: Stand) -> CGRect { switch stand { case .rows: way.row; case .pages: way.spot.place.rect; case .wall: way.wall } }
        let eye = c.toSpace(point ?? CGPoint(x: size.width / 2, y: size.height / 2), size)
        func far(_ way: Way) -> Double {
            let r = rect(way, now)
            return hypot(max(r.minX - eye.x, 0, eye.x - r.maxX), max(r.minY - eye.y, 0, eye.y - r.maxY)) + (way.spot.home.isLoose ? 60 : 0)
        }
        guard let anchor = sheet.photos.min(by: { far($0) < far($1) }) else {  // a year without photos has nothing to fly
            way = (low, c.y, c.y, c.y)
            return c
        }
        let a = rect(anchor, from), b = rect(anchor, to), basis = from == .wall || to == .wall ? anchor.wall : anchor.row
        c.rows = b.midY - a.midY
        if isFirst { c.y += c.rows }
        let other = isFirst ? to : from, spread = anchor.spot.home.page.flatMap { id in sheet.pages.first { $0.spot.id == id }?.spot.spread }
        let open = spread.flatMap { id in sheet.spreads.first { $0.id == id } }
        let onPages: Double = open.map { Self.landing($0, size) } ?? Double(anchor.spot.place.rect.midY) + 14
        let wanted: Double = stays || other == .rows && now == .pages ? c.y : other == .pages ? onPages : b.midY
        let end = Self.limits(CGRect(x: 0, y: isFirst ? 0 : c.rows, width: 1, height: sheet.height(other)), size).clamped(wanted)
        way = isFirst ? (low, c.y, end, c.y) : (low, end, c.y, c.y)
        c.anchorX = basis.midX; c.anchorY = basis.midY
        return c
    }

    /// Sets how far the photos are on their way. What lies at `point` (or in the middle) keeps its height.
    func setMorph(_ morph: Double, at point: CGPoint? = nil, stage: Stage) {
        run = nil; goal = nil
        stage.stop()
        // Taken over on the straight way between pages and wall, it stays on that way.
        let morph = stage.camera.morph > 1 && morph < 1 ? (3 - morph) / 2 : morph
        // Close to an end is the end: hands and sums are never exact.
        stage.camera = moved(stage.camera, to: clamp(abs(morph - morph.rounded()) < 0.002 ? morph.rounded() : morph, -1, 2), at: point, stays: true, stage.size)
    }
    /// A place in the book can be shown only among its pages. False when they are there already.
    @discardableResult func openPages(_ stage: Stage) -> Bool {
        if stage.camera.morph >= 1 { return false }
        stage.fade(); setMorph(1, stage: stage)
        return true
    }
    /// Lets the photos fly by themselves, to land at this height.
    func morph(to goal: Double, at point: CGPoint? = nil, landing: Double? = nil, stage: Stage) {
        guard let sheet else { return }
        stage.stop(); stage.select(nil, page: nil); self.goal = nil; run = nil
        var c = stage.camera, goal = goal, point = point, landing = landing
        if goal == 1, c.morph == -1 { c.morph = 2 } else if goal == -1, c.morph >= 1 { goal = 2 }
        if c.morph == goal { return }
        if c.morph == -1 || c.morph == 2, point == nil, let id = stage.focused.spread {
            // Out of the wall, back to where the user was, unless the goal says otherwise.
            landing = landing ?? self.camera(for: .spread(id), stage.year, loose: stage.loose, size: stage.size, from: Camera(morph: goal)).y
            point = sheet.photos.first { way in stage.year.spreads.first { $0.id == id }.map { [$0.left?.id, $0.right?.id].contains(way.spot.home.page) } ?? false }?.wall.middle
        }
        if stage.reduceMotion {
            stage.fade()
            stage.camera = moved(c, to: goal, at: point, stays: false, stage.size)
            if let landing { stage.camera.y = landing }
            return
        }
        c = started(c, isUp: goal > c.morph, at: point, stays: false, stage.size)
        if let landing, var now = way, goal == now.low || goal == now.low + 1 {
            // The other end gives way, so that the camera leaves from where it is.
            let s = smooth(Self.leg(c.morph).part)
            if goal == (now.low == 1 ? 2 : 0) { now.from = landing + c.rows; if s > 0 { now.to = (c.y - now.from * (1 - s)) / s } }
            else { now.to = landing; if s < 1 { now.from = (c.y - now.to * s) / (1 - s) } }
            now.y = c.y
            way = now
        }
        stage.camera = c
        run = (c.morph, goal, 0, max(0.32, 1.05 * pow(abs(goal - c.morph), 0.7)))
        stage.wake()
    }

    /// From the wall, or from halfway, the photos fly to where the goal is.
    func go(to goal: Goal, stage: Stage) -> Bool {
        let now = stage.camera.morph
        if now == 0 || now == 1 || goal == .all && now == -1 { return false }
        let end = goal == .all && Self.isWall(now) ? -1.0 : now < 0.5 ? 0 : 1, there = camera(for: goal, stage.year, loose: stage.loose, size: stage.size, from: Camera(morph: end))
        let first = sheet?.photos.first { way in
            switch goal {
            case .all: false
            case .month(let month): way.month == month
            case .spread(let id), .around(let id): sheet?.pages.contains { $0.spot.spread == id && ($0.spot.id == way.spot.home.page || $0.spot.side == .front && way.month == 0) } ?? false
            }
        }
        morph(to: end, at: now == -1 ? first?.wall.middle : nil, landing: there.y, stage: stage)
        return true
    }
    func zoomStep(_ amount: Double, stage: Stage) -> Bool {
        let now = stage.camera.morph, place = now > 1 ? 3 - 2 * now : now
        if amount < 0, now == -1 { showCanvas(stage) } else { morph(to: clamp(amount > 0 ? place.rounded(.down) + 1 : place.rounded(.up) - 1, -1, 1), stage: stage) }
        return true
    }
    private func showCanvas(_ stage: Stage) { stage.showCanvas(whole: Self.isWall(stage.camera.morph)) }

    // MARK: What it adds to the scene

    /// The closed book on the wall. On the way to rows and pages it becomes the flat cover of the stage.
    private(set) lazy var book = BookTurner(hasCase: true) { stage in
        guard stage.kind == .flow, let cover = stage.scene.pages.first, stage.camera.toScreen(cover.place.rect, stage.size).maxY > -40 else { return 0 }
        return smooth(Self.wallness(stage.camera.morph))
    }
    let rail = RailMapView()
    private var isAtWall = false
    /// The month in the wall, or the dimmed photo, that the pointer is on.
    private enum Pointed: Equatable { case month(Int), photo(PhotoID) }
    private var pointed: Pointed?, waiting = (for: Pointed?.none, time: 0.0)

    func join(_ stage: Stage) {
        let real = (stage.placement(for: .book) as! BookPlacement).turner
        real.prepare(stage)
        book.prepare(stage, sharing: real.small)
        book.shapeOf = { [unowned self] stage in
            let r = stage.scene.pages.first.map { stage.camera.toScreen($0.place.rect, stage.size) } ?? .zero, big = self.coverHeight(stage.size, stage.year.tall), high = r.height / 0.92
            return BookTurner.Shape(middle: r.middle, side: high / stage.year.tall, high: high, cover: r, picture: CGSize(width: big * r.width / max(r.height, 1), height: big))
        }
        rail.flow = self; rail.stage = stage
    }
    func leave(_ stage: Stage) { run = nil; way = nil; goal = nil; pointed = nil; takenOff = [:]; rail.point(to: nil) }

    func play(_ dt: Double, stage: Stage) -> Bool {
        guard stage.kind == .flow, let sheet else { return false }
        var moves = rail.step(dt, sheet.stops, place: place(of: stage.camera, sheet), isHere: !Self.isWall(stage.camera.morph), small: book.small)
        // The camera follows the hand on the scrubber, a little softly.
        if let goal {
            let there = height(of: goal, stage.camera, sheet), d = there - stage.camera.y
            stage.camera.y += d * approach(stage.reduceMotion ? 0.001 : 0.07, dt)
            if abs(d) < 0.5, !rail.isHeld { self.goal = nil }
            moves = true
        }
        if (stage.camera.morph == -1) != isAtWall { isAtWall.toggle(); stage.changed() }
        var new: Pointed?
        if let p = stage.pointsAt, run == nil {
            if isAtWall { new = sheet.cells.first { $0.value.contains(p) && sheet.isFilled.contains($0.key) }.map { .month($0.key) } }
            else if case .photo(let photo) = stage.hit(p), photo.place.opacity < 1 || pointed == .photo(photo.id) { new = .photo(photo.id) }
        }
        if new != waiting.for { waiting = (new, 0) }
        if new != pointed {
            waiting.time += dt; moves = true
            if waiting.time > (new == nil ? 0.03 : 0.09) || !isAtWall { pointed = new; stage.changed() }
        }
        return moves
    }

    func staged(_ scene: StageScene, stage: Stage) -> StageScene {
        guard let sheet else { return scene }
        var scene = scene
        if book.isShowing, Self.wallness(stage.camera.morph) > 0 {
            scene.pages[0].place.opacity = 0
            if sheet.photos.first?.month == 0 { scene.photos[0].place.opacity = 0 }
        }
        switch pointed {
        case .month(let month) where isAtWall:  // its pages show
            for i in scene.pages.indices where scene.pages[i].month == month { scene.pages[i].place.opacity = 1 }
            for i in scene.photos.indices where sheet.photos[i].month == month {
                if let small = sheet.photos[i].small { scene.photos[i].place = small.place; scene.photos[i].crop = small.crop } else { scene.photos[i].place.opacity = 0 }
            }
        case .photo(let id): if let i = scene.photos.firstIndex(where: { $0.id == id }) { scene.photos[i].place.opacity = 1 }
        default: break
        }
        // Over the rows no page is to be seen, so the one a drop would change comes up beside the photo.
        if let drag = stage.drag, let card = card(drag, sheet, stage), let i = scene.pages.firstIndex(where: { $0.id == card.page }) {
            scene.pages[i].place = Place(rect: card.rect, lift: 1, depth: 20)
        }
        return scene
    }

    // MARK: Dragging in the rows

    func canDrag(_ camera: Camera, size: CGSize) -> Bool { camera.morph == 0 || camera.morph == 1 }
    func takesOff(at point: CGPoint) -> Bool { dragsInRows != true }
    private var dragsInRows: Bool?
    func pickedUp(_ photo: PhotoSpot, on stage: Stage) -> PhotoSpot { dragsInRows = stage.camera.morph == 0; pointed = nil; return photo }

    /// Over a photo that is on a page, the same as over its place on the page.
    func target(of drag: Drag, at point: CGPoint, stage: Stage) -> DropTarget? {
        guard dragsInRows == true, let sheet, let way = sheet.photos.first(where: { $0.month > 0 && $0.row.contains(point) }), way.spot.photo.id != drag.photo.id, !stage.model.isFilling(way.month),
              let page = way.spot.home.page, let slot = drag.base.page(page)?.placed.first(where: { $0.id == way.spot.photo.id })?.slot else { return nil }
        return drag.base.dropTarget(for: drag.photo.id, x: slot.x + (point.x - way.row.minX) / way.row.width * slot.width, y: slot.y + (point.y - way.row.minY) / way.row.height * slot.height, on: page)
    }
    private func card(_ drag: Drag, _ sheet: Sheet, _ stage: Stage) -> (page: UUID, rect: CGRect)? {
        guard dragsInRows == true, stage.camera.morph == 0 else { return nil }
        let page: UUID?, photo: String?
        switch drag.goal {
        case .swap(let id), .replace(let id): page = drag.base.page(of: id)?.id; photo = id
        case .add(let id):
            page = id
            // Of the photos on this page, the one under the pointer.
            photo = sheet.photos.filter { $0.spot.home.page == id }.min { a, b in Self.far(a.row, drag, stage) < Self.far(b.row, drag, stage) }?.spot.photo.id
        default: return nil
        }
        guard let page, let row = sheet.photos.first(where: { $0.spot.photo.id == photo && $0.spot.home.page == page })?.row else { return nil }
        let window = stage.camera.visible(stage.size), side = clamp(stage.size.height * 0.27, 150, 250).rounded(), hasRoom = row.minY - side - 8 > window.minY + 56
        let x = clamp(row.midX - side / 2, 16, stage.size.width - side - 50)
        return (page, CGRect(x: x.rounded(), y: (hasRoom ? row.minY - side - 8 : min(row.maxY + 8, window.maxY - side - 16)).rounded(), width: side, height: side))
    }
    private static func far(_ r: CGRect, _ drag: Drag, _ stage: Stage) -> Double {
        let p = stage.camera.toSpace(drag.point, stage.size)
        return hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }

    // MARK: The scrubber

    /// A place between two stops that the camera is on its way to.
    private(set) var goal: Double?
    func travel(to place: Double, stage: Stage) { run = nil; stage.stop(); stage.select(nil, page: nil); goal = place; stage.wake() }

    private func height(_ stop: Stop, _ camera: Camera) -> Double {
        let (from, to, part) = Self.leg(camera.morph)
        return from == .rows && to == .pages ? mix(stop.row + camera.rows, stop.page + 14, smooth(part)) : from == .rows ? stop.row + camera.rows : stop.page + 14
    }
    /// Where the camera stands for a place on the scrubber.
    private func height(of place: Double, _ camera: Camera, _ sheet: Sheet) -> Double {
        let limits = Self.limits(Self.content(sheet, camera), sheet.size), last = sheet.stops.count - 1, i = Int(clamp(place, 0, Double(last)))
        func y(_ i: Int) -> Double { i == 0 ? limits.lowerBound : limits.clamped(height(sheet.stops[i], camera)) }
        return mix(y(i), y(min(i + 1, last)), place - Double(i))
    }
    private func place(of camera: Camera, _ sheet: Sheet) -> Double {
        let limits = Self.limits(Self.content(sheet, camera), sheet.size), last = sheet.stops.count - 1
        if camera.y <= limits.lowerBound + 1 || last < 1 { return 0 }
        if camera.y >= limits.upperBound - 1 { return Double(last) }
        let i = min((1...last).last { height(sheet.stops[$0], camera) <= camera.y } ?? 0, last - 1), a = i == 0 ? limits.lowerBound : height(sheet.stops[i], camera), b = height(sheet.stops[i + 1], camera)
        return Double(i) + (b > a ? clamp((camera.y - a) / (b - a), 0, 1) : 0)
    }

    // MARK: Controls and VoiceOver

    /// In the wall in the middle of the month's photos, otherwise beside its name; in a month with pages beside its trip's name, which stands there first.
    func makePages(_ month: Int) -> (at: Anchor, side: Pin.Side) {
        if isAtWall { return (.own("month \(month)"), .end) }
        return sheet?.isFilled.contains(month) == true ? (.own("beside \(month)"), .end) : (.label("month \(month)"), .trailing)
    }
    func rect(of own: String, size: CGSize) -> CGRect? {
        guard let sheet else { return nil }
        if !isAtWall, let month = sheet.isFilled.first(where: { own == "beside \($0)" || own == "room \($0)" }) { return beside(month, sheet, size, isRoom: own.hasPrefix("room")) }
        return sheet.cells.first { "month \($0.key)" == own }.map { FlowWall.button($0.value, after: sheet.year.name($0.key)) }
    }
    private var shown: (labels: [LabelSpot], camera: Camera)?
    /// What the names in a month's line leave free: a point to begin at, or as room all of it up to the right edge of the pages.
    private func beside(_ month: Int, _ sheet: Sheet, _ size: CGSize, isRoom: Bool) -> CGRect? {
        guard let shown, let at = shown.labels.firstIndex(where: { $0.id == "month \(month)" }), shown.labels[at].place.opacity > 0.3 else { return nil }
        let name = shown.labels[at].place.rect
        var x: Double = Double(name.minX) + Self.wide(shown.labels[at])
        for trip in shown.labels[(at + 1)...].prefix(while: { $0.weight != .bold }) where trip.place.opacity > 0.05 {
            let r = trip.place.rect
            if r.minY < name.maxY, r.maxY > name.minY { x = max(x, Double(r.minX) + Self.wide(trip)) }
        }
        // It begins 8 points before its place, see `StageView.placePins`.
        x += 20
        let end: Double = isRoom ? size.width / 2 + sheet.side : x + 1
        return shown.camera.toScreen(CGRect(x: x, y: name.minY, width: max(end - x, 1), height: name.height), size)
    }
    private static func wide(_ label: LabelSpot) -> Double { PagePainter.width(of: .label(label.text, detail: label.detail, weight: label.weight.rawValue, dark: false)) * label.place.rect.height }

    func elements(on stage: Stage) -> [(id: String, name: String, rect: CGRect, press: () -> Void)] {
        isAtWall ? [("book", String(localized: "Open the book"), FlowWall.cover(stage.size), { [weak self, weak stage] in if let stage { self?.openBook(stage) } })] : []
    }

    func controls(stage: Stage) -> AnyView { AnyView(FlowControl(stage: stage, flow: self)) }
    func overlay(stage: Stage) -> AnyView { AnyView(FlowRail(rail: rail)) }

    // MARK: Gestures

    func scroll(_ event: NSEvent, at point: CGPoint, stage: Stage) {
        if stage.camera.morph == -1 { return }  // all of it is there
        goal = nil
        var dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas { return stage.glide(by: CGSize(width: 0, height: dy * 42)) }
        let limits = Self.limits(stage.scene.content, stage.size), beyond = max(limits.lowerBound - stage.camera.y, stage.camera.y - limits.upperBound, 0)
        if beyond > 0 {
            if event.momentumPhase != [] { return }  // the end is reached: it springs back
            dy *= 1 / (1 + beyond / 60)
        }
        stage.pan(by: CGSize(width: 0, height: dy))
    }

    func pinch(_ amount: Double, _ phase: NSEvent.Phase, at point: CGPoint, stage: Stage) {
        let now = stage.camera.morph
        if phase == .began { past = 0; held = point; stage.select(nil, page: nil) }
        if phase == .ended || phase == .cancelled {
            if now != now.rounded(), abs(now - now.rounded()) < 0.08 { morph(to: now.rounded(), stage: stage) }
            return
        }
        // Fingers that go on past an end go on to the view beyond it.
        past = now == -1 && amount < 0 && past <= 0 || now == 1 && amount > 0 && past >= 0 ? past + amount : 0
        if past < -0.35 { past = -.infinity; return showCanvas(stage) }
        if past > 0.35 { past = .infinity; return stage.show(.live) }
        if past == 0 { setMorph(now > 1 ? clamp(now - amount * 1.1, 1, 2) : min(now + amount * 1.1, 1), at: held, stage: stage) }
    }
    private var past = 0.0, held = CGPoint.zero

    /// The wall stays where it is, so a press there is only ever a click.
    private var pressed: CGPoint?
    func press(_ phase: NSEvent.Phase, at point: CGPoint, time: Double, stage: Stage) -> Bool {
        if phase == .began { run = nil; goal = nil; pressed = stage.camera.morph == -1 ? point : nil; return pressed != nil }
        guard phase == .ended, let start = pressed else { return pressed != nil }
        pressed = nil
        if hypot(point.x - start.x, point.y - start.y) > 4 { return true }
        if FlowWall.cover(stage.size).insetBy(dx: -12, dy: -12).contains(point) { openBook(stage); return true }
        switch stage.hit(point) {
        case .photo(let photo) where photo.home.isLoose || pointed == nil: morph(to: 0, at: sheet?.photos.first { $0.spot.id == photo.id }?.wall.middle, stage: stage)
        case .photo(let photo): morph(to: 1, at: sheet?.photos.first { $0.spot.id == photo.id }?.wall.middle, stage: stage)  // its page was to be seen
        case .page(let page): stage.select(nil, page: nil); if let open = sheet?.spreads.first(where: { $0.id == page.spread }) { morph(to: 1, at: point, landing: Self.landing(open, stage.size), stage: stage) }
        case .label(let label): if case .month(let month) = label.goal { stage.fly(to: .month(month)) }
        case nil: break
        }
        return true
    }
    private func openBook(_ stage: Stage) { stage.open(stage.year.spreads[0].id); stage.show(.book) }

    func click(_ hit: Hit?, stage: Stage) {
        let isResting = canDrag(stage.camera, size: stage.size)
        switch hit {
        case .photo(let photo) where isResting: stage.select(photo.id, page: photo.home.page)
        case .photo(let photo): morph(to: 1, at: stage.camera.toScreen(photo.place.rect.middle, stage.size), stage: stage)
        case .page(let page): stage.select(nil, page: page.id)
        case .label(let label):
            switch label.goal {
            case .month(let month): stage.fly(to: .month(month))
            case .spread(let id): stage.fly(to: .spread(id))
            case .nothing: break
            }
        case nil: stage.select(nil, page: nil)
        }
    }
    /// From the rows, a photo takes you to its page.
    func doubleClick(_ hit: Hit?, stage: Stage) {
        if case .photo(let photo) = hit, stage.camera.morph == 0 { morph(to: 1, at: stage.camera.toScreen(photo.place.rect.middle, stage.size), stage: stage) } else { click(hit, stage: stage) }
    }

    func back(stage: Stage) { showCanvas(stage) }
}

/// The year, the photos, the pages: a click on one of them, or the piece of glass over them drawn to anywhere in between.
struct FlowControl: View {
    let stage: Stage, flow: FlowPlacement
    @State private var start: Double?
    private static var width: Double { ui(58) }
    private var steps: [(LocalizedStringResource, String, Double)] {
        // A trip or an album is no year.
        let all: LocalizedStringResource = stage.model.year.own == nil ? "Year" : "All"
        return [(all, "rectangle.grid.3x2.fill", -1), ("Photos", "photo.on.rectangle", 0), ("Pages", "book.pages", 1)]
    }

    var body: some View {
        let place = stage.morph > 1 ? 3 - 2 * stage.morph : stage.morph
        HStack(spacing: 0) {
            ForEach(steps, id: \.2) { name, icon, goal in
                let isOn = abs(place - goal) < 0.5
                Button { flow.morph(to: goal, stage: stage) } label: {
                    NamedIcon(name, icon, isOn: isOn).foregroundStyle(isOn ? .primary : .secondary).frame(width: Self.width, height: ui(36)).contentShape(.capsule)
                }
                .buttonStyle(.plain).pointed(Capsule(), unless: isOn).accessibilityLabel(Text(name)).accessibilityAddTraits(isOn ? .isSelected : []).help(Text(name))
            }
        }
        .background(alignment: .leading) { Ground(Capsule(), 0.09).frame(width: Self.width, height: ui(36)).offset(x: (place + 1) * Self.width) }
        .highPriorityGesture(DragGesture(minimumDistance: 3).onChanged { drag in
            if start == nil { start = place; stage.select(nil, page: nil) }
            flow.setMorph(clamp((start ?? 0) + drag.translation.width / Self.width, -1, 1), stage: stage)
        }.onEnded { _ in
            start = nil
            let now = stage.camera.morph
            if now != now.rounded(), abs(now - now.rounded()) < 0.08 { flow.morph(to: now.rounded(), stage: stage) }
        })
        .padding(5).glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityElement(children: .contain).accessibilityLabel(stage.model.year.own == nil ? "Year, photos or pages" : "All, photos or pages")
    }
}

extension Home {
    var isLoose: Bool { if case .loose = self { true } else { false } }
    var page: UUID? { if case .page(let id) = self { id } else { nil } }
}
extension ClosedRange where Bound == Double { func clamped(_ x: Double) -> Double { Swift.max(lowerBound, Swift.min(upperBound, x)) } }
