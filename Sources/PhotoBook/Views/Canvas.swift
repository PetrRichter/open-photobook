import AppKit
import BookCore
import SwiftUI

/// The whole year on one wall: the cover, then every month with its spreads and, after them, its loose photos.
/// A page is 100 units wide, and `Wall.high` high. How a month fills itself, how a spread is carried and the small map are in files of their own.
final class CanvasPlacement: Placement {
    struct Block {
        /// `nameWidth` is for a height of one.
        let month: Int, name: String, nameHeight: Double, nameWidth: Double, isEmpty: Bool, pages: Int, spreads: [Spread], loose: [Photo]
        let rect: CGRect, columns: Int, rows: Int, gap: Double, high: Double

        func cell(_ i: Int) -> CGRect {
            CGRect(x: rect.minX + Double(i % columns) * (WallShape.wide + gap), y: rect.minY + WallShape.title + Double(i / columns) * (high + WallShape.gapY),
                   width: WallShape.wide, height: high)
        }
        /// For a month without pages.
        var whole: CGRect { CGRect(x: rect.minX, y: rect.minY + WallShape.title, width: rect.width, height: rect.height - WallShape.title).insetBy(dx: 6, dy: 6) }
        /// What the pages leave free: beside the last ones, or below.
        var free: CGRect {
            let next = cell(spreads.count), below = spreads.count % columns == 0 ? next : cell((spreads.count / columns + 1) * columns)
            func room(from p: CGPoint) -> CGRect { CGRect(x: p.x, y: p.y, width: max(rect.maxX - p.x, 0), height: max(rect.maxY - p.y, 0)) }
            let a = room(from: next.origin), b = room(from: below.origin)
            return a.width * a.height >= b.width * b.height ? a : b
        }
    }
    struct Wall {
        let year: YearBook, loose: [Int: [Photo]], shape: Double, high: Double
        var cover = CGRect.zero, blocks: [Block] = [], content = CGRect.zero, lines: WallShape?
        var spreads: [(spread: Spread, rect: CGRect)] = []
        func block(_ month: Int?) -> Block? { blocks.first { $0.month == month } }
    }
    private(set) var wall: Wall?
    private var last: (wall: Double, year: YearBook, loose: [Int: [Photo]], focus: Focused, size: CGSize, scene: StageScene)?

    // What the view does by itself; see the files next to this one.
    var fills: [FillShow] = [], seen: UUID?
    var carried: Carried?
    var pointed: PhotoID?
    let map = MapView()
    /// Where the hand on the map sends the camera.
    var goal: CGPoint?
    var hasHand = false
    /// What the side bar takes: the wall keeps its lines when it opens.
    var inset = 0.0
    /// The first click of two already went somewhere.
    private var flew = false

    // MARK: The wall

    /// How far a name may reach past its block. What is left up to the next one has to look like more than the space between two words.
    private static let pastBlock = 23.0
    private func wall(_ year: YearBook, _ loose: [Int: [Photo]], _ size: CGSize) -> Wall {
        let shape = max(size.width + inset - 88, 100) / max(size.height - 176, 100)
        if let wall, wall.shape == shape, wall.year == year, wall.loose == loose { return wall }
        var new = Wall(year: year, loose: loose, shape: shape, high: WallShape.high * year.tall)
        let numbers = year.numbers.filter { !(year.month($0)?.pages.isEmpty ?? true) || !(loose[$0]?.isEmpty ?? true) || year.unreadable.contains(.month($0)) }
        let spreads = Dictionary(grouping: year.spreads, by: { $0.month ?? 0 })
        let places = numbers.map { WallShape.places(spreads: spreads[$0]?.count ?? 0, placed: year.month($0)?.pages.map(\.placed.count).reduce(0, +) ?? 0, loose: loose[$0]?.count ?? 0) }
        // Within one book and window the wall keeps its lines if it can: here, and only here, it matters what was before.
        let old = wall.flatMap { $0.shape == shape && $0.high == new.high && $0.year.year == year.year && $0.blocks.map(\.month) == numbers ? $0.lines : nil }
        let best = WallShape(places: places, shape: shape, high: new.high, keeping: old)
        new.lines = best
        var y = 0.0
        for line in best.lines {
            var x = 0.0
            for item in line.items {
                if item == 0 {
                    let high = WallShape.cover(line.rows, new.high), side = high / year.tall
                    new.cover = CGRect(x: 0, y: y + WallShape.title, width: side, height: high)
                    new.spreads.append((spreads[0]![0], new.cover))
                    x = side
                } else {
                    let month = numbers[item - 1], need = places[item - 1], columns = WallShape.columns(need, line.rows), rows = WallShape.columns(need, columns), gap = WallShape.gapX + line.stretch
                    let width = Double(columns) * (WallShape.wide + gap) - gap, list = spreads[month] ?? []
                    // A long name of a chapter gets smaller, then shorter.
                    let name = year.name(month), nameHeight = 34 * clamp((width + Self.pastBlock) / PagePainter.nameWidth(name, height: 34), 0.62, 1)
                    let shown = PagePainter.fitted(name, width: width + Self.pastBlock, height: nameHeight)
                    let block = Block(month: month, name: shown, nameHeight: nameHeight, nameWidth: PagePainter.nameWidth(shown, height: 1), isEmpty: list.isEmpty, pages: list.count * 2, spreads: list, loose: loose[month] ?? [],
                                      rect: CGRect(x: x, y: y, width: width, height: WallShape.title + WallShape.height(rows, new.high)), columns: columns, rows: rows, gap: gap, high: new.high)
                    new.blocks.append(block)
                    for (i, spread) in list.enumerated() { new.spreads.append((spread, block.cell(i))) }
                    x += width
                }
                x += WallShape.betweenX + line.stretch * WallShape.monthStretch
            }
            y += WallShape.title + WallShape.height(line.rows, new.high) + best.between
        }
        new.content = CGRect(x: 0, y: 0, width: best.width, height: y - best.between)
        wall = new; flat = nil
        return new
    }

    /// Photos strewn over an area, close enough together to fill it, to and fro in the order they were taken.
    static func strewn(_ photos: [Photo], over area: CGRect, largest: Double, turned: Double) -> [Place] {
        if photos.isEmpty { return [] }
        let columns = max(Int((Double(photos.count) * area.width / area.height).squareRoot().rounded()), 1), rows = (photos.count + columns - 1) / columns
        let side = min((area.width * area.height / Double(photos.count)).squareRoot() * 1.22, largest)
        return photos.enumerated().map { i, photo in
            // Every row gets as many as the others, give or take one.
            let row = (i * rows + rows - 1) / photos.count, first = row * photos.count / rows, inRow = (row + 1) * photos.count / rows - first, column = row % 2 == 0 ? i - first : inRow - 1 - (i - first)
            let x = area.minX + area.width * (Double(column) + 0.5 + (steady(photo.id, 1) - 0.5) * 0.34) / Double(inRow)
            let y = area.minY + area.height * (Double(row) + 0.5 + (steady(photo.id, 2) - 0.5) * 0.34) / Double(rows)
            let long = side * (0.9 + steady(photo.id, 3) * 0.24), w = photo.aspect > 1 ? long : long * photo.aspect, h = w / photo.aspect
            return Place(rect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), turn: (steady(photo.id, 4) - 0.5) * turned, corner: long * 0.035, lift: 0.3, depth: 1 + Double(i) * 0.001)
        }
    }
    /// How the photos of a month lie there before it has pages: never over its name, nor over the one below.
    static func pile(_ photos: [Photo], in block: Block) -> [Place] {
        let area = block.whole, top = area.minY - 6, room = area.height + 26
        return strewn(photos, over: area, largest: 120, turned: 0.22).map { place in
            var place = place
            func high() -> Double { place.rect.width * abs(sin(place.turn)) + place.rect.height * cos(place.turn) }
            if high() > room { place.rect = place.rect.scaled(room / high()) }
            place.rect.origin.y += max(top - (place.rect.midY - high() / 2), 0)
            return place
        }
    }

    // MARK: The scene

    func scene(_ year: YearBook, loose: [Int: [Photo]], camera: Camera, size: CGSize, focus: Focused) -> StageScene {
        let wall = wall(year, loose, size), close = Self.closeZoom(size, year)
        // Selecting a photo or a page moves nothing.
        var key = focus; key.photo = nil; key.page = nil
        if !key.isClose { key.spread = nil }
        if !isFar(camera) { key.hoveredSpread = nil }
        var scene: StageScene
        if let last, last.wall == wall.shape, last.focus == key, last.size == size, last.year == year, last.loose == loose { scene = last.scene }
        else {
            scene = arranged(wall, close: close, size, key)
            last = (wall.shape, year, loose, key, size, scene)
        }
        scene.labels = labels(wall, camera, size, key)
        place = (wall, camera, scene.labels)
        return scene
    }

    /// The wall as it lies there when nothing is open or pointed at. `spreads` and `months` tell where each photo belongs.
    struct Flat {
        var scene = StageScene()
        /// For every photo: its spread, unless it is loose, and its month; 0 is the cover.
        var spreads: [UUID?] = [], months: [Int] = []
        /// A month's photos in the order they were taken, as positions in the scene.
        var taken: [Int: [Int]] = [:]
    }
    private(set) var flat: Flat?

    private func laidFlat(_ wall: Wall) -> Flat {
        if let flat { return flat }
        var new = Flat(), names = PhotoNames()
        new.scene.content = wall.content
        func add(_ page: PageSpot, _ photos: [PhotoSpot]) {
            new.scene.pages.append(page)
            new.scene.photos += photos
            new.spreads += photos.map { _ in page.spread }; new.months += photos.map { _ in page.month ?? 0 }
        }
        let cover = wall.year.coverSpots(at: wall.cover), numbers = wall.year.pageNumbers
        add(cover.page, cover.photos)
        for block in wall.blocks {
            for (i, spread) in block.spreads.enumerated() {
                let cell = block.cell(i)
                for (page, side) in [(spread.left, PageSpot.Side.left), (spread.right, .right)] {
                    guard let page else { continue }
                    let half = CGRect(x: cell.minX + (side == .right ? cell.width / 2 : 0), y: cell.minY, width: cell.width / 2, height: cell.height)
                    let spots = spread.shown(page).spots(at: half, side: side, month: block.month, spread: spread.id, number: numbers?[spread, isLeft: side == .left], names: &names)
                    add(spots.page, spots.photos)
                }
            }
            let places = block.isEmpty ? Self.pile(block.loose, in: block) : Self.strewn(block.loose, over: block.free.insetBy(dx: 12, dy: 6), largest: 48, turned: 0.26)
            for (photo, place) in zip(block.loose, places) {
                new.scene.photos.append(PhotoSpot(id: names.next(photo.id), photo: photo, home: .loose(block.month), place: place))
                new.spreads.append(nil); new.months.append(block.month)
            }
        }
        new.taken = Dictionary(grouping: new.months.indices, by: { new.months[$0] }).mapValues { list in
            list.sorted { a, b in let a = new.scene.photos[a].photo, b = new.scene.photos[b].photo; return (a.date, a.id) < (b.date, b.id) }
        }
        flat = new
        return new
    }

    private func arranged(_ wall: Wall, close: Double, _ size: CGSize, _ focus: Focused) -> StageScene {
        let flat = laidFlat(wall)
        var scene = flat.scene
        if focus.isClose, let open = wall.spreads.first(where: { $0.spread.id == focus.spread }) {
            // The open spread and its month's loose photos lie above the veil.
            scene.veil = 0.78
            for i in scene.pages.indices where scene.pages[i].spread == open.spread.id { scene.pages[i].place.depth = 2 }
            for i in scene.photos.indices where flat.spreads[i] == open.spread.id { scene.photos[i].place.depth = 2 }
            let loose = scene.photos.indices.filter { flat.months[$0] == open.spread.month && flat.spreads[$0] == nil }
            let near = open.spread.nearest(Self.mostInTray, of: loose.map { scene.photos[$0].photo }), mine = loose.filter { near.contains(scene.photos[$0].photo.id) }
            // What comes next below the open pages; the row stays above it.
            let left = open.rect.midX - size.width / 2 / close, right = open.rect.midX + size.width / 2 / close
            let below = (wall.spreads.map(\.rect) + wall.blocks.map(\.rect)).filter { $0.minY >= open.rect.maxY && $0.maxX > left && $0.minX < right }.map(\.minY).min()
            for (i, place) in zip(mine, Self.tray(mine.map { scene.photos[$0].photo }, under: open.rect, above: below ?? .infinity, zoom: close, room: rowWidth(size, hasRest: loose.count > Self.mostInTray))) { scene.photos[i].place = place }
        } else if let pointed = wall.spreads.first(where: { $0.spread.id == focus.hoveredSpread }) {
            // Under the pointer a spread comes closer, but never out of the wall.
            let cell = pointed.rect, k = Self.raise, big = cell.scaled(k)
            let dx = clamp(big.minX, -20, max(wall.content.maxX + 20 - big.width, -20)) - big.minX
            func raised(_ place: Place) -> Place {
                var p = place
                p.rect = CGRect(x: big.minX + dx + (p.rect.minX - cell.minX) * k, y: big.minY + (p.rect.minY - cell.minY) * k, width: p.rect.width * k, height: p.rect.height * k)
                p.depth = 3
                return p
            }
            for i in scene.pages.indices where scene.pages[i].spread == pointed.spread.id { scene.pages[i].place = raised(scene.pages[i].place); scene.pages[i].place.lift = 1 }
            for i in scene.photos.indices where flat.spreads[i] == pointed.spread.id { scene.photos[i].place = raised(scene.photos[i].place) }
        }
        return scene
    }

    /// More than these would lie so close together that none could be picked; the others stay in their place on the wall.
    static let mostInTray = 25
    /// How much of the window the row may take: it keeps clear of the small map, or where there is none of the folded side bar.
    private func rowWidth(_ size: CGSize, hasRest: Bool) -> Double {
        let beside: Double = Self.showsMap(size, hasRest: hasRest) ? Self.mapSize(size).width + 44 : inset > 0 ? 16 : Rail.room + 8
        let room: Double = Double(size.width) - 2 * beside - 90
        return clamp(room, 150, 1040)
    }
    /// Close up, a month's loose photos lie in a row under the open pages, and above what comes next on the wall.
    private static func tray(_ photos: [Photo], under spread: CGRect, above next: Double, zoom: Double, room wide: Double) -> [Place] {
        // In points on screen: under the page numbers, as high as there is room.
        let number = 22.0, room = (next - spread.maxY) * zoom - number, high = clamp((room - 4) / 1.1, 48, 82), middle = min(76, number + max(room, high) / 2), shift = clamp(room - 4 - high * 1.1, 0, 12) / zoom
        let height = high / zoom, step = min(94, wide / Double(max(photos.count, 1))) / zoom
        return photos.enumerated().map { i, photo in
            let long = height * (0.94 + steady(photo.id, 3) * 0.12), w = photo.aspect > 1 ? long * 1.05 : long * photo.aspect, h = w / photo.aspect
            return Place(rect: CGRect(x: spread.midX + (Double(i) - Double(photos.count - 1) / 2) * step - w / 2, y: spread.maxY + middle / zoom + (steady(photo.id, 2) - 0.5) * shift - h / 2, width: w, height: h),
                         turn: (steady(photo.id, 4) - 0.5) * 0.14, corner: 4 / zoom, lift: 0.3, depth: 4 + Double(i) * 0.001)
        }
    }

    /// Names keep a readable size on screen, so they depend on the camera.
    private var place: (wall: Wall, camera: Camera, labels: [LabelSpot])?
    func makePages(_ month: Int) -> (at: Anchor, side: Pin.Side) { (.own("month \(month)"), .end) }
    /// What the name of a month leaves free up to the right edge of its block; as "room", up to the next name or the edge of the window.
    func rect(of own: String, size: CGSize) -> CGRect? {
        guard let place, let block = place.wall.blocks.first(where: { "month \($0.month)" == own || "room \($0.month)" == own }), let label = place.labels.first(where: { $0.id == "month \(block.month)" }) else { return nil }
        let r = label.place.rect, x = r.minX + Self.width(block.name, label.detail, r.height) + 8 / place.camera.zoom
        let end = own.hasPrefix("room") ? Self.reach(of: block, place.wall, place.camera, size) : block.rect.maxX
        return place.camera.toScreen(CGRect(x: x, y: r.minY, width: max(end - x, 1 / place.camera.zoom), height: r.height), size)
    }
    /// How far what stands beside a month's name may go: the gap to the next name is there for it, and after the last one the rest of the window.
    private static func reach(of block: Block, _ wall: Wall, _ camera: Camera, _ size: CGSize) -> Double {
        let next = wall.blocks.filter { $0.rect.minY == block.rect.minY && $0.rect.minX > block.rect.minX }.map(\.rect.minX).min()
        let window: Double = camera.visible(size).maxX, end: Double = next.map { Double($0) - 12 / camera.zoom } ?? window - 10 / camera.zoom  // the panels and the bar at the top end there too
        return max(block.rect.maxX, end)
    }
    /// A name with its detail at this height, as wide as the stage draws it.
    private static func width(_ name: String, _ detail: String, _ height: Double) -> Double {
        PagePainter.width(of: .label(name, detail: detail, weight: NSFont.Weight.bold.rawValue, dark: false)) * height
    }
    private static let button = String(localized: "Make Pages"), shortButton = String(localized: "Pages")
    /// How high a month's name can be where its button takes this many points beside it.
    private static func fitting(_ block: Block, _ button: Double, _ wall: Wall, _ camera: Camera, _ size: CGSize) -> Double {
        let room: Double = reach(of: block, wall, camera, size) - block.rect.minX - button / camera.zoom
        return room / max(block.nameWidth, 0.1)
    }
    private static func plain(_ block: Block, _ zoom: Double) -> Double { min(block.nameHeight, 60 / zoom) }
    /// How high a month's name is. In a small window it is no smaller than the button beside it, where there is room; and it gives way a little
    /// when that leaves the button its short word, or one month would have only the symbol. `home` shows the whole wall.
    private static func title(of block: Block, _ wall: Wall, _ camera: Camera, _ size: CGSize, home: Camera) -> Double {
        // With its symbol and the air in it, see `MakePages`. The letters of a name stand closer than those of the button, hence a few points more.
        let word: Double = PagePainter.nameWidth(shortButton, height: ui(12)) + ui(16) + 27
        let plain = plain(block, camera.zoom), full: Double = max(plain, min(ui(13) / camera.zoom, 46)), fitting = fitting(block, word, wall, camera, size)
        if fitting >= full { return full }
        guard block.isEmpty else { return max(fitting, plain) }
        // Where the name would get too small for the word, it helps nothing: then it is as high as its neighbours, beside the symbol alone. That is decided for the
        // whole wall and not for each zoom, or a camera at rest could find a name halfway between.
        if Self.fitting(block, word, wall, home, size) >= 0.8 * Self.plain(block, home.zoom) { return max(fitting, 0.8 * plain) }
        return min(full, max(plain, Self.fitting(block, ui(16) + 14, wall, camera, size)))
    }
    /// The longest detail that leaves the next name alone, and the words of the button that may stand beside this one.
    private func detail(of block: Block, _ title: Double, _ wall: Wall, _ camera: Camera, _ size: CGSize) -> String {
        var choice: [String] = [], end = block.rect.maxX + 20
        /// The symbol, the gaps and a little air; see `MakePages` and `NewPhotos`.
        func before(_ button: String) -> Double { Self.reach(of: block, wall, camera, size) - (PagePainter.nameWidth(button, height: ui(12)) + ui(18) + 30) / camera.zoom }
        if block.isEmpty {
            choice = [String(localized: "\(block.loose.count) photos")]
            end = before(Self.button)
        } else {
            let pages = String(localized: "\(block.pages) pages")
            let late = wall.year.countLate(block.loose, in: block.month)
            if late > 0 { end = before(String(localized: "\(late) new photos")) }
            choice = block.loose.isEmpty ? [pages] : [pages + "  ·  " + String(localized: "\(block.loose.count) in Tray"), pages]
        }
        return choice.first { block.rect.minX + Self.width(block.name, $0, title) <= end } ?? ""
    }
    private func labels(_ wall: Wall, _ camera: Camera, _ size: CGSize, _ focus: Focused) -> [LabelSpot] {
        let z = camera.zoom, quiet = focus.isClose ? 0.0 : 1.0, near = clamp((z - 1.0) * 4, 0, 1)
        let above = mix(13, max(13, 27 / z), near)  // room for the trip's name between the month's and the pages
        let home = all(wall.content, size)
        var labels: [LabelSpot] = []
        for block in wall.blocks {
            let isEmpty = block.isEmpty, isBroken = wall.year.unreadable.contains(.month(block.month))
            let title = Self.title(of: block, wall, camera, size, home: home)
            let detail = isBroken ? String(localized: "cannot be read") : z > 0.85 || focus.isClose ? self.detail(of: block, title, wall, camera, size) : ""
            labels.append(LabelSpot(id: "month \(block.month)", text: block.name, detail: detail, weight: .bold, goal: .month(block.month),
                                    place: Place(rect: CGRect(x: block.rect.minX, y: block.rect.minY + WallShape.title - above - title, width: 0, height: title), opacity: quiet * (isEmpty && !isBroken ? 0.7 : 0.94), depth: 0.5)))
        }
        // Trips, once there is room for them.
        let small = 13 / z
        var before: (month: Int?, trip: String?) = (nil, nil)
        for (spread, rect) in wall.spreads {
            if let trip = spread.trip, trip != before.trip || spread.month != before.month {
                labels.append(LabelSpot(id: "trip \(spread.id)", text: trip.components(separatedBy: " · ")[0], goal: .spread(spread.id),
                                        place: Place(rect: CGRect(x: rect.minX, y: rect.minY - small - min(6 / z, 5), width: 0, height: small), opacity: near * quiet * 0.6, depth: 0.4)))
            }
            before = (spread.month, spread.trip)
        }
        if focus.isClose, let open = wall.spreads.first(where: { $0.spread.id == focus.spread }), open.spread.month != nil {
            for side in [0, 1] {
                labels.append(LabelSpot(id: "number \(side)", text: String(open.spread.leftNumber + side), weight: .medium,
                                        place: Place(rect: CGRect(x: side == 0 ? open.rect.minX : open.rect.maxX - 14 / z, y: open.rect.maxY + 8 / z, width: 0, height: 11 / z), opacity: 0.7, depth: 2)))
            }
        }
        return labels
    }

    // MARK: Dragging

    /// A month without pages takes a photo among its own; on pages the drop is the same in every view.
    func target(of drag: Drag, at point: CGPoint, stage: Stage) -> DropTarget? {
        guard let block = place?.wall.blocks.first(where: { $0.isEmpty && $0.rect.contains(point) }), drag.from != .loose(block.month), !stage.model.isFilling(block.month) else { return nil }
        return .loose(block.month)
    }

    // MARK: The tray

    /// How many photos wait for the open pages when more than the row can hold do; 0 otherwise.
    func waiting(on stage: Stage) -> Int {
        guard stage.kind == .canvas, stage.focused.isClose, let month = stage.month, let count = stage.model.loose[month]?.count else { return 0 }
        return count > Self.mostInTray ? count : 0
    }
    func controls(stage: Stage) -> AnyView { waiting(on: stage) > 0 ? AnyView(TrayRest(stage: stage, count: waiting(on: stage))) : AnyView(EmptyView()) }

    // MARK: The camera

    /// Up close a spread is this wide on screen.
    static func openWidth(_ size: CGSize, _ year: YearBook) -> Double { max(min(size.width * 0.8, (size.height - 290) * 2 / year.tall), 300) }
    static func closeZoom(_ size: CGSize, _ year: YearBook) -> Double { openWidth(size, year) / WallShape.wide }

    private func all(_ content: CGRect, _ size: CGSize) -> Camera {
        func framed(_ most: Double) -> Camera { .framing(content.insetBy(dx: 0, dy: 8), in: CGRect(x: 44, y: 62, width: max(size.width - 88, 100), height: max(size.height - 160, 100)), of: size, atMost: most) }
        let home = framed(.infinity)
        // A book of one or two photos would fill the window so much that its cover counts as open.
        guard let wall, let eye = underTheEye(wall, home, size), eye.isClose else { return home }
        return framed(Self.openWidth(size, wall.year) / 2 * wall.year.tall * 0.66 / eye.height)
    }

    private func framed(_ month: Block, _ size: CGSize, _ year: YearBook) -> Camera {
        .framing(month.rect, in: CGRect(x: 90, y: 72, width: max(size.width - 180, 100), height: max(size.height - 180, 100)), of: size, atMost: Self.closeZoom(size, year) * 0.62)
    }

    func camera(for goal: Goal, _ year: YearBook, loose: [Int: [Photo]], size: CGSize, from now: Camera) -> Camera {
        let wall = wall(year, loose, size), width = Self.openWidth(size, year), high = width / 2 * year.tall
        switch goal {
        case .all: break
        case .month(let number):
            guard let block = wall.blocks.first(where: { $0.month == number }) else { break }
            return framed(block, size, year)
        case .spread(let id):
            guard let open = wall.spreads.first(where: { $0.spread.id == id }) else { break }
            return .framing(open.rect, in: CGRect(x: (size.width - width) / 2, y: 70 + max(size.height - 270 - high, 0) / 2, width: width, height: high), of: size)
        case .around(let id):
            guard let open = wall.spreads.first(where: { $0.spread.id == id }) else { break }
            let home = all(wall.content, size), zoom = max(Self.closeZoom(size, year) * 0.4, home.zoom)
            return zoom < home.zoom * 1.1 ? home : Camera(x: open.rect.midX, y: open.rect.midY, zoom: zoom)
        }
        return all(wall.content, size)
    }

    func spread(at point: CGPoint, camera: Camera) -> UUID? { isFar(camera) ? wall?.spreads.first { $0.rect.contains(point) }?.spread.id : nil }

    func underTheEye(_ year: YearBook, loose: [Int: [Photo]], camera: Camera, size: CGSize) -> (spread: UUID, isClose: Bool)? {
        underTheEye(wall(year, loose, size), camera, size).map { ($0.spread, $0.isClose) }
    }
    private func underTheEye(_ wall: Wall, _ camera: Camera, _ size: CGSize) -> (spread: UUID, isClose: Bool, height: Double)? {
        let middle = camera.toSpace(CGPoint(x: size.width / 2, y: 70 + (size.height - 270) / 2), size)
        func distance(_ r: CGRect) -> Double { hypot(max(0, abs(r.midX - middle.x) - r.width * 0.3), max(0, abs(r.midY - middle.y) - r.height * 0.34)) }
        guard let nearest = wall.spreads.min(by: { distance($0.rect) < distance($1.rect) }) else { return nil }
        let height = nearest.rect.height * camera.zoom, full = Self.openWidth(size, wall.year) / 2 * wall.year.tall
        return (nearest.spread.id, height > full * 0.7 && distance(nearest.rect) * camera.zoom < full * 0.55, Double(nearest.rect.height))
    }

    /// From far whole spreads rise and move, from nearer their photos do.
    func isFar(_ camera: Camera) -> Bool { WallShape.wide * camera.zoom < 180 }

    func settle(_ camera: Camera, content: CGRect, size: CGSize, isFree: Bool, dt: Double) -> Camera {
        guard isFree else { return camera }
        var c = camera
        let home = all(content, size)
        if c.zoom < home.zoom * 1.02 {  // the whole wall glides back to its place
            let e = approach(0.2, dt)
            c.x += (home.x - c.x) * e; c.y += (home.y - c.y) * e; c.zoom *= pow(home.zoom / c.zoom, e)
            return c
        }
        let free = bounds(c, home, content, size), e = approach(0.16, dt)
        c.x += (clamp(c.x, free.left, free.right) - c.x) * e
        c.y += (clamp(c.y, free.top, free.bottom) - c.y) * e
        return c
    }
    /// Where the middle of the window may rest on the wall.
    private func bounds(_ c: Camera, _ home: Camera, _ content: CGRect, _ size: CGSize) -> (left: Double, right: Double, top: Double, bottom: Double) {
        // All of it from where `Stage.isHome` ends: in a small book a month is hardly larger than the wall, and one at the edge must not slide back until its neighbour is meant.
        let near: Double = clamp((c.zoom / home.zoom - 1) * 10, 0, 1), wide: Double = size.width / c.zoom, high: Double = size.height / c.zoom
        let roomX: Double = max(0, content.width / 2 - wide / 2) + wide * 0.45 * near
        let roomY: Double = max(0, content.height / 2 - high / 2) + high * 0.45 * near
        var left: Double = home.x - roomX, right: Double = home.x + roomX, top: Double = home.y - roomY, bottom: Double = home.y + roomY
        // A month at the edge of a small wall may be in the middle too: pulled back from it, the camera would rest over the month beside it.
        if let wall {
            for block in wall.blocks {
                let there = framed(block, size, wall.year)
                if there.zoom > c.zoom * 1.001 { continue }
                left = min(left, there.x); right = max(right, there.x); top = min(top, there.y); bottom = max(bottom, there.y)
            }
        }
        return (left, right, top, bottom)
    }

    static let raise = 1.42

    func canDrag(_ camera: Camera, size: CGSize) -> Bool { !isFar(camera) }

    // MARK: Gestures

    private func zoomLimits(_ stage: Stage) -> ClosedRange<Double> {
        let lowest = all(stage.scene.content, stage.size).zoom
        return lowest...max(Self.closeZoom(stage.size, stage.year) * 3.2, lowest)
    }

    func zoomStep(_ amount: Double, stage: Stage) -> Bool {
        stage.zoom(by: amount, at: CGPoint(x: stage.size.width / 2, y: stage.size.height / 2), within: zoomLimits(stage), quickly: false)
        return true
    }

    /// Two fingers move the wall every way; with Command they zoom, and so does a mouse wheel, which has only one way to turn.
    func scroll(_ event: NSEvent, at point: CGPoint, stage: Stage) {
        let isWheel = !event.hasPreciseScrollingDeltas, unit: Double = isWheel ? 18 : 1, dx: Double = event.scrollingDeltaX * unit, dy: Double = event.scrollingDeltaY * unit
        // What rolls on by itself goes on with what the fingers did, also when Command is let go meanwhile.
        if event.momentumPhase.isEmpty { zooms = event.modifierFlags.contains(.command) || isWheel && abs(dx) <= abs(dy) * 1.2 }
        if zooms { return stage.zoom(by: clamp(dy, -240, 240) * 0.003, at: point, within: zoomLimits(stage), quickly: false) }
        if isWheel { return stage.pan(by: CGSize(width: dx, height: 0)) }
        // Past the end of the wall it follows less and less, and what rolls on stops there, so that it springs back at once.
        let camera = stage.camera, free = bounds(camera, all(stage.scene.content, stage.size), stage.scene.content, stage.size)
        func held(_ d: Double, _ at: Double, _ low: Double, _ high: Double) -> Double {
            let beyond: Double = max(low - at, at - high) * camera.zoom
            // On the way back it follows as always.
            if beyond <= 0 || (at > high) == (d > 0) { return d }
            return event.momentumPhase.isEmpty ? d / (1 + beyond / 60) : 0
        }
        let step = CGSize(width: held(dx, camera.x, free.left, free.right), height: held(dy, camera.y, free.top, free.bottom))
        if step != .zero { stage.pan(by: step) }
    }
    /// What the fingers on the trackpad are doing.
    private var zooms = false

    func pinch(_ amount: Double, _ phase: NSEvent.Phase, at point: CGPoint, stage: Stage) {
        let limits = zoomLimits(stage)
        if phase == .began { past = 0 }
        if stage.camera.zoom >= limits.upperBound * 0.98, amount > 0 { past += amount } else if amount < 0 { past = 0 }
        if past > 0.5 { past = -.infinity; return stage.show(.flow) }
        stage.zoom(by: log(max(1 + amount, 0.2)) * 1.25, at: point, within: limits, quickly: true)
    }
    /// How far the fingers went on after the closest zoom.
    private var past = 0.0

    /// Twice on a month's name flies to the month, which the first click did; anywhere else it flies back out.
    func doubleClick(_ hit: Hit?, stage: Stage) {
        if flew { return }
        // In the row under the open pages the first click has selected it.
        if stage.focused.isClose, case .photo(let photo) = hit, photo.home.isLoose { return }
        stage.select(nil, page: nil)
        back(stage: stage)
    }

    func click(_ hit: Hit?, stage: Stage) {
        let before = stage.goes
        defer { flew = stage.goes != before }
        switch hit {
        case .label(let label):
            switch label.goal {
            case .month(let number): stage.fly(to: .month(number))
            case .spread(let id): stage.fly(to: .spread(id))
            case .nothing: break
            }
        case .page(let page): if stage.focused.isClose, page.spread == stage.focused.spread { stage.select(nil, page: page.id) } else { stage.fly(to: .spread(page.spread)) }
        case .photo(let photo):
            switch photo.home {
            case .page(let page):
                if stage.focused.isClose, stage.page(page)?.spread == stage.focused.spread { stage.select(photo.id, page: page) }
                else if let spread = stage.page(page)?.spread { stage.fly(to: .spread(spread)) }
            case .cover: if let cover = stage.scene.pages.first { if stage.focused.isClose, cover.spread == stage.focused.spread { stage.select(photo.id, page: cover.id) } else { stage.fly(to: .spread(cover.spread)) } }
            case .loose(let month): if stage.focused.isClose { stage.select(photo.id, page: nil) } else { stage.fly(to: .month(month)) }
            }
        case nil: stage.select(nil, page: nil)
        }
    }

    func back(stage: Stage) {
        let month = stage.focused.isClose ? stage.page(spread: stage.focused.spread)?.month : nil
        stage.fly(to: month.map { .month($0) } ?? .all)
    }
}

/// Next to the views: the row under the open pages holds only some of the photos, and this shows all of them in the side bar.
struct TrayRest: View {
    let stage: Stage, count: Int

    var body: some View {
        // The words go before the bar gets wider than what the open side bar leaves of the window, and some air stays beside it.
        ViewThatFits(in: .horizontal) { button(isShort: false).padding(.trailing, 24); button(isShort: true).padding(.trailing, 24) }.padding(.trailing, -24)
    }
    private func button(isShort: Bool) -> some View {
        Button { (stage.tools as? Tools)?.showLoose() } label: {
            Group {
                if isShort { HStack(spacing: ui(6)) { Image(systemName: "tray"); Text(verbatim: "\(count)") } } else { Text("\(count) in Tray") }
            }
            .font(.ui(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize()
            .padding(.horizontal, ui(15)).frame(height: ui(46)).contentShape(.capsule)
        }
        .buttonStyle(.plain).pointed(Capsule()).glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityLabel("\(count) in Tray").help("Photos that are on no page. They are not printed.")
    }
}
