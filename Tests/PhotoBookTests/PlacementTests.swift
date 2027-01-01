import AppKit
import BookCore
import Foundation
import Testing
@testable import PhotoBook

struct Grid: PageLayouter {
    func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot] {
        let h = height / Double(aspects.count)
        return aspects.enumerated().map { i, a in let w = min(width, (h - 4) * a); return Slot(x: 0, y: Double(i) * h, width: w, height: w / a) }
    }
}

/// March and July have pages, July also loose photos; May has only photos.
@MainActor func demoYear(_ product: PrintProduct = .saal28) async throws -> (YearBook, [Int: [Photo]]) {
    var year = YearBook(cover: Cover(year: 2025, months: [])), loose: [Int: [Photo]] = [:]
    func photos(_ month: Int, _ count: Int) -> [Photo] {
        (0..<count).map { i in
            let isTall = i % 3 == 0, seconds = 1_735_689_600.0 + Double(month - 1) * 2_630_000 + Double(i) * 7200
            return Photo(id: "\(month)-\(i)", width: isTall ? 3000 : 4000, height: isTall ? 4000 : 3000, date: Date(timeIntervalSince1970: seconds))
        }
    }
    for (month, count) in [(3, 24), (7, 60)] {
        let all = photos(month, count), half = count / 2
        var book = year.fill(month: month, from: [Source(name: "Alps", photos: Array(all[..<half])), Source(name: "Sea", photos: Array(all[half...]))], quality: [:]) { _, _ in nil }.book
        for i in book.pages.indices { book.pages[i] = try await book.pages[i].laidOut(by: Grid()) }
        year.put(book)
    }
    for i in [5, 20, 41] { year.drop(photos(7, 60)[i], on: .loose(7)) }
    year.choose(product)
    for book in year.months { for page in book.pages where page.needsLayout { _ = year.take(try await page.laidOut(by: Grid()), for: page) } }
    loose[7] = year.month(7)!.aside
    loose[5] = photos(5, 30)
    return (year, loose)
}

/// One of each shape.
nonisolated let shapes: [PrintProduct] = [.saal28, .saal28x19, .saal21x28]
private let size = CGSize(width: 1440, height: 900)
private func isNear(_ a: CGRect, _ b: CGRect, _ by: Double = 0.001) -> Bool { abs(a.minX - b.minX) < by && abs(a.minY - b.minY) < by && abs(a.width - b.width) < by && abs(a.height - b.height) < by }

@MainActor private func onItsPage(_ scene: StageScene, _ year: YearBook) -> Bool {
    let pages = Dictionary(uniqueKeysWithValues: scene.pages.map { ($0.id, $0) })
    return scene.photos.allSatisfy { spot in
        if spot.place.opacity == 0 { return true }  // waits, unseen, where it will be needed
        guard case .page(let id) = spot.home, let page = pages[id], let placed = year.page(id)?.placed.first(where: { $0.id == spot.photo.id }) else { return true }
        return isNear(spot.place.rect, placedPhoto(placed, inside: year.page(id)!.trimmed, rect: page.place.rect).rect)
    }
}

@MainActor struct PlacementTests {
    @Test(arguments: shapes) func everyViewShowsEveryPhotoAndPageOnce(product: PrintProduct) async throws {
        let (year, loose) = try await demoYear(product)
        let spreads = year.spreads, wanted = Set(year.pages.flatMap(\.placed).map(\.id) + loose.values.flatMap { $0 }.map(\.id))
        for kind in ViewKind.allCases {
            let view = kind.makePlacement(), focus = Focused(spread: spreads[2].id, isClose: true)
            let scene = view.scene(year, loose: loose, camera: view.camera(for: .all, year, loose: loose, size: size, from: Camera(morph: 1)), size: size, focus: focus)
            let inside = scene.photos.filter { if case .cover = $0.home { false } else { !$0.id.isInGrid } }
            #expect(Set(scene.photos.map(\.id)).count == scene.photos.count, "\(kind)")
            #expect(Set(inside.map(\.photo.id)) == wanted && inside.count == wanted.count, "\(kind)")
            #expect(scene.pages.count == year.pages.count + 1, "\(kind)")
            #expect(onItsPage(scene, year), "\(kind)")
        }
    }

    @Test func namesOfPhotosAreTheSameInAllViews() async throws {
        let (year, loose) = try await demoYear()
        let names = ViewKind.allCases.map { kind in
            let view = kind.makePlacement()
            return Set(view.scene(year, loose: loose, camera: Camera(morph: 1), size: size, focus: Focused(spread: year.spreads[1].id)).photos.map(\.id).filter { !$0.isInGrid })
        }
        #expect(names.allSatisfy { $0 == names[0] })
    }

    // MARK: A photo across both pages

    /// July's second double page with one of its photos across, and that photo.
    private func across(_ year: YearBook) -> (year: YearBook, spread: Spread, photo: String) {
        var new = year
        let spread = year.spreads.filter { $0.month == 7 }[1], photo = spread.right!.placed[0].id
        new.layAcross(photo, of: spread.right!.id)
        return (new, new.spreads.first { $0.id == spread.id }!, photo)
    }

    @Test(arguments: shapes) func aPhotoAcrossBothPagesIsOnePhotoInEveryView(product: PrintProduct) async throws {
        let (plain, _) = try await demoYear(product), (year, spread, photo) = across(plain), loose = Dictionary(uniqueKeysWithValues: year.months.map { ($0.month, $0.aside) })
        #expect(spread.isAcross && spread.right!.placed.isEmpty)
        let wanted = Set(year.pages.flatMap(\.placed).map(\.id) + loose.values.flatMap { $0 }.map(\.id))
        for kind in ViewKind.allCases {
            let view = kind.makePlacement(), focus = Focused(spread: spread.id, isClose: true)
            let scene = view.scene(year, loose: loose, camera: view.camera(for: .spread(spread.id), year, loose: loose, size: size, from: Camera(morph: 1)), size: size, focus: focus)
            let inside = scene.photos.filter { if case .cover = $0.home { false } else { !$0.id.isInGrid } }
            #expect(Set(inside.map(\.photo.id)) == wanted && inside.count == wanted.count, "\(kind)")
            let spots = inside.filter { $0.photo.id == photo }, left = scene.pages.first { $0.id == spread.left!.id }!, right = scene.pages.first { $0.id == spread.right!.id }!
            #expect(spots.map(\.id) == [PhotoID(photo: photo)] && spots[0].home == .page(left.id), "\(kind)")
            #expect(isNear(spots[0].place.rect, left.place.rect.union(right.place.rect)), "\(kind): \(spots[0].place.rect)")
            #expect(left.words.isEmpty && right.words.isEmpty, "\(kind): titles wait")
        }
    }

    /// Book rounds the height of its pages up or down; photos to the edge go along, the others stay as they are.
    @Test func noPaperShowsUnderAPhotoThatGoesToTheEdge() {
        var page = Page(photos: [Photo(id: "a", width: 4000, height: 3000, date: .now), Photo(id: "b", width: 4000, height: 3000, date: .now)])
        page.placed[0].slot = Slot(x: -3, y: 100, width: 276, height: 173); page.placed[1].slot = Slot(x: 10, y: 10, width: 80, height: 60)
        for high in [299.6, 300, 300.4] {
            let rect = CGRect(x: 40, y: 20, width: 300, height: high), spots = page.placed.map { placedPhoto($0, inside: page.trimmed, rect: rect).rect }
            #expect(spots[0].maxY == rect.maxY && abs(spots[1].height - 60 * 300 / 270) < 1e-9, "\(high)")
        }
    }

    /// What a turning leaf carries on each side, and what the strip shows.
    @Test(arguments: shapes) func eachPageAloneShowsItsHalf(product: PrintProduct) async throws {
        let (plain, _) = try await demoYear(product), (year, spread, _) = across(plain), rect = CGRect(x: 0, y: 0, width: 300, height: 300 * year.tall)
        let halves = [spread.left!, spread.right!].map { page -> PhotoSpot in
            var names = PhotoNames()
            return spread.shown(page).spots(at: rect, side: .left, month: 7, spread: spread.id, number: nil, isHalf: true, names: &names).photos[0]
        }
        #expect(halves.allSatisfy { isNear($0.place.rect, rect) }, "each fills its page")
        let parts = halves.map { $0.crop.part(of: $0.photo.aspect, in: rect.size) }
        #expect(abs(parts[0].maxX - parts[1].minX) < 1e-9 && abs(parts[0].width - parts[1].width) < 1e-9 && abs(parts[0].minY - parts[1].minY) < 1e-9 && abs(parts[0].height - parts[1].height) < 1e-9, "one goes on where the other ends")
        var names = PhotoNames()
        let whole = spread.shown(spread.left!).spots(at: rect, side: .left, month: 7, spread: spread.id, number: nil, names: &names).photos[0]
        let all = whole.crop.part(of: whole.photo.aspect, in: whole.place.rect.size)
        #expect(isNear(all, parts[0].union(parts[1]), 1e-9), "together they are what the flat views show")
    }

    @Test func aPhotoDraggedOverEitherPageTakesItsPlace() async throws {
        let (plain, _) = try await demoYear(), (year, spread, photo) = across(plain), other = year.spreads.last!.left!.placed[0].photo
        let view = CanvasPlacement(), loose = [7: year.month(7)!.aside], camera = view.camera(for: .spread(spread.id), year, loose: loose, size: size, from: Camera())
        let scene = view.scene(year, loose: loose, camera: camera, size: size, focus: Focused()), from = scene.photos.first { $0.photo.id == other.id }!
        var drag = Drag(photo: other, id: from.id, from: from.home, base: year, point: .zero, start: scene, new: from)
        drag.preview = drag.previewed(dropping: .swap(photo))
        let new = drag.laid(over: scene).photos.first { $0.photo.id == other.id }!, pages = scene.pages.filter { $0.spread == spread.id }
        #expect(isNear(new.place.rect, pages[0].place.rect.union(pages[1].place.rect)))
    }

    // MARK: Canvas

    @Test(arguments: shapes) func canvasCoversNothingAndFitsTheWindow(product: PrintProduct) async throws {
        let (year, loose) = try await demoYear(product)
        let view = CanvasPlacement(), camera = view.camera(for: .all, year, loose: loose, size: size, from: Camera())
        let scene = view.scene(year, loose: loose, camera: camera, size: size, focus: Focused())
        for (i, a) in scene.pages.enumerated() { for b in scene.pages[(i + 1)...] { #expect(!a.place.rect.insetBy(dx: 0.01, dy: 0.01).intersects(b.place.rect)) } }
        let window = CGRect(origin: .zero, size: size)
        #expect(scene.pages.allSatisfy { window.contains(camera.toScreen($0.place.rect, size)) })
    }

    @Test(arguments: shapes) func flyingToASpreadBringsItUnderTheEye(product: PrintProduct) async throws {
        let (year, loose) = try await demoYear(product)
        let view = CanvasPlacement()
        for spread in year.spreads {
            let camera = view.camera(for: .spread(spread.id), year, loose: loose, size: size, from: Camera())
            let eye = view.underTheEye(year, loose: loose, camera: camera, size: size)
            #expect(eye?.spread == spread.id && eye?.isClose == true)
        }
        let far = view.camera(for: .all, year, loose: loose, size: size, from: Camera())
        #expect(view.underTheEye(year, loose: loose, camera: far, size: size)?.isClose == false)
    }

    /// Also at a month at the edge of a wall that is hardly larger than it: pulled back, the camera would be over another month, and the title and the menus with it.
    @Test(arguments: shapes) func canvasRestsWhereFlyingEnds(product: PrintProduct) async throws {
        let (year, loose) = try await demoYear(product)
        let view = CanvasPlacement(), content = view.scene(year, loose: loose, camera: Camera(), size: size, focus: Focused()).content
        for goal in [Goal.all, .month(3), .month(5), .month(7), .spread(year.spreads[0].id), .spread(year.spreads.last!.id)] {
            let camera = view.camera(for: goal, year, loose: loose, size: size, from: Camera())
            let later = view.settle(camera, content: content, size: size, isFree: true, dt: 0.5)
            #expect(hypot(later.x - camera.x, later.y - camera.y) * camera.zoom < 0.5 && abs(later.zoom / camera.zoom - 1) < 0.001, "\(goal) \(camera) \(later)")
        }
    }

    /// The books of the brief: nothing filled, one month, seven of twelve, all twelve, and months of very different sizes.
    nonisolated static let books: [[Int]] = [Array(repeating: 9, count: 12), [9], [9, 9, 9, 9, 9, 9, 9], [3, 2, 12, 5, 17, 9, 26, 6, 4, 8], Array(repeating: 2, count: 12), [2, 40], [9, 2]]

    @Test(arguments: books, [CGSize(width: 1440, height: 900), CGSize(width: 2200, height: 900), CGSize(width: 900, height: 900), CGSize(width: 820, height: 560)])
    func theWallFillsTheWindow(places: [Int], window: CGSize) {
        for high in [100.0, 67, 129] { fillsTheWindow(places, window, high) }
    }
    private func fillsTheWindow(_ places: [Int], _ window: CGSize, _ high: Double) {
        let shape = (window.width - 88) / (window.height - 176), wall = WallShape(places: places, shape: shape, high: high)
        #expect(wall.lines.flatMap { Array($0.items) } == Array(0...places.count))  // everything once, in reading order
        var height = -wall.between
        for line in wall.lines {
            var x = 0.0
            for item in line.items {
                let gap = WallShape.gapX + line.stretch
                x += item == 0 ? WallShape.cover(line.rows, high) * 100 / high : Double(WallShape.columns(places[item - 1], line.rows)) * (WallShape.wide + gap) - gap
                if item + 1 < line.items.upperBound { x += WallShape.betweenX + line.stretch * WallShape.monthStretch }
            }
            #expect(line.stretch >= 0 && line.stretch < (high == 100 ? 50 : 150), "\(line)")
            #expect(abs(x - wall.width) < 0.01, "a line ends before the right edge: \(line)")
            height += WallShape.title + WallShape.height(line.rows, high) + wall.between
        }
        // The window is used: one direction is filled, the other nearly.
        #expect(min(wall.width / height, shape) / max(wall.width / height, shape) > (high == 100 ? 0.55 : 0.45), "\(wall)")
    }

    @Test func aMonthWithMorePagesThanExpectedKeepsTheLines() {
        let shape = 1.85
        for books in Self.books { for i in books.indices {
            var more = books; more[i] += 1
            let old = WallShape(places: books, shape: shape), new = WallShape(places: more, shape: shape, keeping: old)
            #expect(new.lines.map(\.items) == old.lines.map(\.items) && new.lines.map(\.rows) == old.lines.map(\.rows), "\(books) \(i)")
        } }
    }

    @Test(arguments: shapes) func fillingAMonthMovesNoOther(product: PrintProduct) async throws {
        let (before, loose) = try await demoYear(product)
        let view = CanvasPlacement()
        _ = view.scene(before, loose: loose, camera: Camera(), size: size, focus: Focused())
        let old = view.wall!
        var after = before
        after.put(before.fill(month: 5, from: [Source(name: "Lake", photos: loose[5]!)], quality: [:]) { _, _ in nil }.book)
        _ = view.scene(after, loose: loose.filter { $0.key != 5 }, camera: Camera(), size: size, focus: Focused())
        #expect(old.block(5)!.isEmpty && !view.wall!.block(5)!.isEmpty)
        #expect(old.blocks.map(\.rect) == view.wall!.blocks.map(\.rect) && old.cover == view.wall!.cover)
    }

    @Test(arguments: shapes) func theFillShowBeginsWithThePileAndEndsWithThePages(product: PrintProduct) async throws {
        let (before, loose) = try await demoYear(product)
        let photos = loose[5]!, twin = photos[4], best = photos[3]  // hours apart, so the first one stays
        let (book, events) = before.fill(month: 5, from: [Source(name: "Lake", photos: photos)], quality: [:]) { a, b in Set([a.id, b.id]) == [twin.id, best.id] ? 0 : 1 }
        #expect(events.contains(.leftOut(twin, twinOf: best)))
        var after = before
        after.put(book)
        for page in after.month(5)!.pages where page.needsLayout { _ = after.take(try await page.laidOut(by: Grid()), for: page) }
        var left = loose; left[5] = after.month(5)!.aside
        let view = CanvasPlacement()
        let pile = view.scene(before, loose: loose, camera: Camera(), size: size, focus: Focused())
        let full = view.scene(after, loose: left, camera: Camera(), size: size, focus: Focused())
        var show = try #require(FillShow(5, events, isAgain: false))
        func now() -> StageScene { var scene = full; show.lay(over: &scene, view.flat!, view.wall!.block(5)!); return scene }
        let old = Dictionary(uniqueKeysWithValues: pile.photos.map { ($0.id, $0.place) }), first = now()
        #expect(first.photos.allSatisfy { spot in guard let was = old[spot.id] else { return false }; return isNear(was.rect, spot.place.rect) })
        #expect(first.pages.allSatisfy { ($0.month == 5) == ($0.place.opacity == 0) })
        // Pages only ever appear, one after the other; the twin hides behind the photo that stays.
        var seen = 0, hid = false
        while show.time < show.end {
            _ = show.move(0.05)
            let scene = now(), open = scene.pages.count { $0.month == 5 && $0.place.opacity == 1 }
            #expect(open >= seen && open <= seen + 2)
            seen = open
            let a = scene.photos.first { $0.photo.id == twin.id }!.place, b = scene.photos.first { $0.photo.id == best.id }!.place
            if a.depth < b.depth, hypot(a.rect.midX - b.rect.midX, a.rect.midY - b.rect.midY) < 8 { hid = true }
        }
        #expect(hid && now() == full)
        #expect((1.5...3).contains(show.end))
    }

    @Test func manyMonthsFillLikeAWave() throws {
        let one = try #require(FillShow(1, [.placed(Photo(id: "a", width: 4000, height: 3000, date: .now), page: UUID())], isAgain: false))
        var shows = Array(repeating: one, count: 14), seconds = 0.0, most = 0
        while !shows.isEmpty, seconds < 60 { _ = FillShow.move(&shows, 1 / 60); seconds += 1 / 60; most = max(most, shows.filter { $0.time > 0 }.count) }
        #expect(seconds < 14 * 0.45 + one.end && most > 1)
    }

    // MARK: Make pages

    /// Beside the month's name, never on its photos.
    @Test(arguments: shapes) func makePagesLiesBesideTheName(product: PrintProduct) async throws {
        let (year, loose) = try await demoYear(product)
        let canvas = CanvasPlacement(), camera = canvas.camera(for: .all, year, loose: loose, size: size, from: Camera())
        let scene = canvas.scene(year, loose: loose, camera: camera, size: size, focus: Focused())
        let strip = try #require(canvas.rect(of: "month 5", size: size))
        let photos = scene.photos.filter { $0.home == .loose(5) }.map { camera.toScreen($0.place.rect, size) }
        #expect(strip.width > 30 && !photos.isEmpty && photos.allSatisfy { $0.minY > strip.midY })
        for cell in FlowWall.cells(12, size) {
            let strip = FlowWall.button(cell, after: "September")
            #expect(strip.maxY <= FlowWall.photos(cell).minY && strip.width > 24 && strip.maxX <= cell.maxX)
        }
    }

    /// In Flow the name of a month's first trip stands beside the month's own: a button there comes after both.
    @Test(arguments: [0.0, 1]) func inFlowTheButtonComesAfterTheTrip(morph: Double) async throws {
        let (year, loose) = try await demoYear(), flow = FlowPlacement()
        let camera = flow.camera(for: .month(7), year, loose: loose, size: size, from: Camera(morph: morph))
        let labels = flow.scene(year, loose: loose, camera: camera, size: size, focus: Focused()).labels
        #expect(flow.makePages(7).at == .own("beside 7") && flow.makePages(5).at == .label("month 5"))
        let place = try #require(flow.rect(of: "beside 7", size: size)), room = try #require(flow.rect(of: "room 7", size: size))
        let at = try #require(labels.firstIndex { $0.id == "month 7" })
        for name in [labels[at], labels[at + 1]] {
            let wide: Double = PagePainter.width(of: .label(name.text, detail: name.detail, weight: name.weight.rawValue, dark: false)) * name.place.rect.height
            #expect(camera.toScreen(name.place.rect, size).minX + wide < place.minX - 8, "\(name.text)")
        }
        #expect(room.minX == place.minX && room.width > 100 && room.maxX < size.width)
    }

    /// A book with one short chapter: the count of its photos goes before the words of the button do.
    @Test(arguments: ["18 July", "Zermatt", "Dubrovnik by the Sea"]) func makePagesHasRoomForItsWordsInASmallBook(name: String) {
        let own = OwnBook(number: 12_345, name: name, chapters: [OwnBook.Chapter(name: name, album: nil, from: .now, to: .now)])
        let year = YearBook(cover: Cover(year: 12_345, months: []), own: own)
        let loose = [1: Self.photos(6)], canvas = CanvasPlacement(), camera = canvas.camera(for: .all, year, loose: loose, size: size, from: Camera())
        _ = canvas.scene(year, loose: loose, camera: camera, size: size, focus: Focused())
        let room = canvas.rect(of: "room 1", size: size)
        #expect(room?.width ?? 0 > PagePainter.nameWidth("Make Pages", height: 12) + 35 && room?.maxX ?? .infinity <= size.width, "\(String(describing: room))")
    }
    private static func photos(_ count: Int, _ month: Int = 7) -> [Photo] {
        (0..<count).map { i -> Photo in
            let isTall = i % 3 == 0, seconds: Double = 1_735_689_600 + Double(i) * 7200
            return Photo(id: "\(month) \(i)", width: isTall ? 3000 : 4000, height: isTall ? 4000 : 3000, date: Date(timeIntervalSince1970: seconds))
        }
    }

    @Test(arguments: shapes) func loosePhotosLeaveTheNamesAlone(product: PrintProduct) async throws {
        var (year, _) = try await demoYear(product)
        year.months = []
        for count in [1, 2, 3, 6, 20, 90] {
            let loose = Dictionary(uniqueKeysWithValues: (1...12).map { ($0, Self.photos(count, $0)) }), canvas = CanvasPlacement()
            _ = canvas.scene(year, loose: loose, camera: Camera(), size: size, focus: Focused())
            for block in canvas.wall!.blocks {
                for place in CanvasPlacement.pile(block.loose, in: block) {
                    let high: Double = place.rect.width * abs(sin(place.turn)) + place.rect.height * cos(place.turn), top: Double = place.rect.midY - high / 2
                    #expect(top > block.rect.minY + WallShape.title - 0.01, "\(count) photos")
                    #expect(top + high < block.rect.maxY + 40, "\(count) photos: the next name begins there")
                }
            }
        }
    }

    @Test(arguments: shapes) func noNameRunsIntoTheNext(product: PrintProduct) async throws {
        let (filled, some) = try await demoYear(product)
        var loose = some
        for month in [1, 2, 4, 6, 8, 9, 10, 11, 12] { loose[month] = Self.photos(35, month) }
        let canvas = CanvasPlacement()
        for goal in [Goal.all, .month(7), .month(9)] {
            let camera = canvas.camera(for: goal, filled, loose: loose, size: size, from: Camera())
            let labels = canvas.scene(filled, loose: loose, camera: camera, size: size, focus: Focused()).labels.filter { $0.weight == .bold }
            for (a, b) in zip(labels, labels.dropFirst()) where a.place.rect.minX < b.place.rect.minX {
                let wide = PagePainter.width(of: .label(a.text, detail: a.detail, weight: NSFont.Weight.bold.rawValue, dark: false)) * a.place.rect.height
                #expect(a.place.rect.minX + wide < b.place.rect.minX, "\(goal): \(a.text) \(a.detail), \(b.text)")
            }
        }
    }

    /// The row under the open pages ends above the next ones, also with the side bar open, and never holds more than can be picked.
    @Test(arguments: [CGSize(width: 1440, height: 900), CGSize(width: 1090, height: 900), CGSize(width: 820, height: 560)])
    func theOpenTrayLiesBetweenThePages(window: CGSize) async throws {
        var (year, _) = try await demoYear()
        year.edit(month: 7) { $0.aside += Self.photos(300) }
        let loose = [7: year.month(7)!.aside], canvas = CanvasPlacement(), spread = year.spreads.first { $0.month == 7 }!
        let camera = canvas.camera(for: .spread(spread.id), year, loose: loose, size: window, from: Camera())
        let scene = canvas.scene(year, loose: loose, camera: camera, size: window, focus: Focused(spread: spread.id, isClose: true))
        let tray = scene.photos.filter { $0.home.isLoose && $0.place.depth >= 4 }, others = scene.pages.filter { $0.spread != spread.id }.map(\.place.rect)
        #expect(tray.count == CanvasPlacement.mostInTray)
        // The row is at least 48 points high; where the gap is lower than that, in the smallest window, it may reach over a little.
        if window.height > 800 { #expect(tray.allSatisfy { photo in !others.contains { $0.intersects(photo.place.rect) } }) }
        #expect(tray.allSatisfy { $0.place.rect.minY * camera.zoom > (canvas.wall!.spreads.first { $0.spread.id == spread.id }!.rect.maxY) * camera.zoom + 10 })
    }

    /// With the side bar open in the smallest window the row is still a row, in the order the photos were taken, and not a pile.
    @Test func theOpenTrayIsARowBesideTheSideBar() async throws {
        var (year, _) = try await demoYear()
        year.edit(month: 7) { $0.aside = Self.photos(20) }
        let loose = [7: year.month(7)!.aside], canvas = CanvasPlacement(), spread = year.spreads.first { $0.month == 7 }!, window = CGSize(width: 462, height: 560)
        canvas.inset = 358
        let camera = canvas.camera(for: .spread(spread.id), year, loose: loose, size: window, from: Camera())
        let scene = canvas.scene(year, loose: loose, camera: camera, size: window, focus: Focused(spread: spread.id, isClose: true))
        let tray = scene.photos.filter { $0.home.isLoose && $0.place.depth >= 4 }.sorted { ($0.photo.date, $0.photo.id) < ($1.photo.date, $1.photo.id) }.map { camera.toScreen($0.place.rect, window) }
        #expect(tray.count == 20)
        for (a, b) in zip(tray, tray.dropFirst()) { #expect(b.midX - a.midX > 10) }
        #expect(tray.allSatisfy { $0.minX > 0 && $0.maxX < window.width })
    }

    @Test func aFullTrayDoesNotMakeTheWallSmall() {
        #expect(WallShape.places(spreads: 0, placed: 0, loose: 100) == WallShape.places(spreads: 7, placed: 80, loose: 20), "a usual fill")
        #expect(WallShape.places(spreads: 5, placed: 60, loose: 330) <= 12)
    }

    // MARK: Flow

    @Test func whatIsTakenOffAPageStaysUnderItWhileItIsInSight() async throws {
        let (year, loose) = try await demoYear(), spreads = year.spreads.filter { $0.month == 7 }
        let photo = spreads[2].left!.placed[0].photo
        // Taken as if at the time of the double page before, where it would go otherwise.
        let view = FlowPlacement(), camera = view.camera(for: .spread(spreads[2].id), year, loose: loose, size: size, from: Camera(morph: 1))
        _ = view.scene(year, loose: loose, camera: camera, size: size, focus: Focused())
        var after = year
        after.drop(Photo(id: "x", width: 4000, height: 3000, date: spreads[0].left!.placed[0].photo.date), on: .replace(photo.id))
        let old = Photo(id: photo.id, width: photo.width, height: photo.height, date: spreads[0].left!.placed[0].photo.date), left = [7: after.month(7)!.aside.map { $0.id == photo.id ? old : $0 }]
        func spread(_ scene: StageScene) -> UUID? {
            let at = scene.photos.first { $0.photo.id == photo.id }!.place.rect
            return scene.pages.filter { $0.month == 7 && $0.place.rect.maxY < at.minY }.max { $0.place.rect.maxY < $1.place.rect.maxY }?.spread
        }
        view.noteTakenOff(after, left, camera, size)
        #expect(spread(view.scene(after, loose: left, camera: camera, size: size, focus: Focused())) == spreads[2].id)
        // Once those pages are out of sight, the next change sorts it by its time.
        var later = left
        later[5] = Array(loose[5]!.dropLast())
        let top = view.camera(for: .all, after, loose: left, size: size, from: Camera(morph: 1))
        view.noteTakenOff(after, later, top, size)
        #expect(spread(view.scene(after, loose: later, camera: camera, size: size, focus: Focused())) == spreads[0].id)
    }

    @Test func aJumpToAMonthLeavesNoOtherName() async throws {
        let (year, loose) = try await demoYear()
        for morph in [0.0, 1] {
            let view = FlowPlacement(), camera = view.camera(for: .month(7), year, loose: loose, size: size, from: Camera(morph: morph))
            let labels = view.scene(year, loose: loose, camera: camera, size: size, focus: Focused()).labels.filter { $0.place.opacity > 0 && camera.toScreen($0.place.rect, size).minY < 76 - 0.01 }
            #expect(labels.isEmpty, "\(morph): \(labels.map(\.text))")
        }
    }

    /// Wherever a flight to a double page ends, the names at the top stand beside or below each other, and the month before is gone.
    @Test(arguments: [CGSize(width: 1440, height: 900), CGSize(width: 820, height: 560), CGSize(width: 1700, height: 860), CGSize(width: 1440, height: 700)], shapes)
    func aDoublePageComesToRestBelowWholeNames(window: CGSize, product: PrintProduct) async throws {
        var (year, loose) = try await demoYear(product)
        let july = year.spreads.filter { $0.month == 7 }, later = try #require(july.first { $0.trip != july[0].trip })
        // So that photos lie under it: they were why it came to rest higher.
        let photo = try #require([later.left, later.right].compactMap { $0 }.flatMap(\.placed).first?.photo)
        year.drop(photo, on: .loose(7)); loose[7] = year.month(7)!.aside
        for spread in [july[0], later, july[1]] {
            let view = FlowPlacement(), camera = view.camera(for: .spread(spread.id), year, loose: loose, size: window, from: Camera(morph: 1))
            let labels = view.scene(year, loose: loose, camera: camera, size: window, focus: Focused()).labels.filter { $0.place.opacity > 0.01 }
            let places: [CGRect] = labels.map { camera.toScreen($0.place.rect, window) }
            let inSight: [CGRect] = places.filter { $0.minY < window.height }.sorted { $0.minY < $1.minY }
            for (a, b) in zip(inSight, inSight.dropFirst()) {
                let isBeside: Bool = b.minY - a.minY < 8, isBelow: Bool = b.minY >= a.maxY
                #expect(isBeside || isBelow, "\(a) \(b)")
            }
            #expect(!labels.contains { $0.goal == .month(5) }, "\(spread.number)")
        }
    }

    /// A small book with one chapter: two rows show nearly the whole photos, one would be tall strips of them.
    @Test func aFewPhotosInALargeCellAreNoStrips() {
        let cell = CGRect(x: 0, y: 400, width: 1440, height: 511)
        func rows(_ aspects: [Double], _ cell: CGRect) -> Int { Set(FlowWall.mosaic(aspects, in: cell).map(\.minY)).count }
        #expect(rows([1.33, 1.33, 0.75, 1.5, 1.33, 1.33], cell) == 2)
        #expect(rows(Array(repeating: 0.56, count: 6), cell) == 1, "upright ones are cut less in one row")
        #expect(rows([1.33, 1.33, 0.75], cell) == 1)
    }

    /// Its name stands over the page and not half way to the place beside the month's name, also where loose photos below want the pages higher.
    @Test func theNameOfALaterTripStandsOverItsPages() async throws {
        let (year, before) = try await demoYear(), view = FlowPlacement()
        let july = year.spreads.filter { $0.month == 7 }, names = view.scene(year, loose: before, camera: Camera(morph: 1), size: size, focus: Focused()).labels.filter { $0.id.hasPrefix("trip ") }
        let later = try #require(july.filter { spread in names.contains { $0.goal == .spread(spread.id) } }.dropFirst().first, "July has a second trip")
        let placed: [Placed] = (later.left?.placed ?? []) + (later.right?.placed ?? [])
        let first = try #require(placed.first).photo
        var loose = before
        loose[7, default: []].append(Photo(id: "x", width: 4000, height: 3000, date: first.date))
        let camera = view.camera(for: .spread(later.id), year, loose: loose, size: size, from: Camera(morph: 1))
        let scene = view.scene(year, loose: loose, camera: camera, size: size, focus: Focused())
        let name = try #require(scene.labels.first { $0.goal == .spread(later.id) }), page = try #require(scene.pages.first { $0.id == later.left?.id }).place.rect
        #expect(abs(name.place.rect.minX - page.minX) < 0.01 && name.place.rect.maxY < page.minY)
        #expect(camera.y > page.midY + 14.01, "and the pages still make room for the photos below")
        let below: [CGRect] = scene.photos.filter { $0.home.isLoose && $0.place.rect.minY > page.maxY }.map { camera.toScreen($0.place.rect, size) }
        let row = try #require(below.min { $0.minY < $1.minY })
        #expect(row.maxY < size.height - 66, "whose first row ends above the bar")
    }

    /// In the smallest window: the book below the buttons, the months above the bar.
    @Test func theWallLeavesTheBarsAlone() {
        let window = CGSize(width: 820, height: 560)
        for tall in [0.67, 1, 1.29] {
            #expect(FlowWall.cover(window, tall).minY >= 60 && FlowWall.cover(window, tall).maxY < FlowWall.hero(window).maxY)
        }
        for count in 1...14 { #expect(FlowWall.cells(count, window).allSatisfy { $0.maxY <= window.height - 66 && FlowWall.photos($0).height > 30 }) }
        #expect(abs(FlowWall.cells(12, size).last!.maxY - size.height) < 0.001)
    }

    @Test func aShortMonthIsTheMonthInTheMiddle() async throws {
        let (year, before) = try await demoYear()
        var loose = before
        loose[4] = (0..<4).map { Photo(id: "4-\($0)", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_743_500_000 + Double($0))) }
        for morph in [0.0, 1] {
            let view = FlowPlacement(), camera = view.camera(for: .month(4), year, loose: loose, size: size, from: Camera(morph: morph))
            let above = view.scene(year, loose: loose, camera: camera, size: size, focus: Focused()).labels.filter { if case .month = $0.goal { $0.place.rect.minY < camera.y } else { false } }
            #expect(above.last?.goal == .month(4))
        }
    }

    @Test(arguments: shapes) func flowIsExactAtBothEnds(product: PrintProduct) async throws {
        let (year, loose) = try await demoYear(product)
        let view = FlowPlacement()
        let rows = view.scene(year, loose: loose, camera: Camera(x: 720, y: 450, morph: 0), size: size, focus: Focused())
        let pages = view.scene(year, loose: loose, camera: Camera(x: 720, y: 450, morph: 1), size: size, focus: Focused())
        #expect(onItsPage(pages, year))
        #expect(pages.pages.allSatisfy { $0.place.opacity == 1 })
        // In rows every photo is whole, fills its row to the edge and covers no other one.
        let photos = rows.photos.filter { if case .cover = $0.home { false } else { true } }
        #expect(rows.pages.allSatisfy { $0.side == .front || $0.place.opacity == 0 })
        for photo in photos {
            #expect(abs(photo.place.rect.width / photo.place.rect.height - photo.photo.aspect) < 0.001)
            #expect(photo.crop == Crop() && photo.place.turn == 0 && photo.place.lift == 0)
        }
        for (_, row) in Dictionary(grouping: photos, by: { $0.place.rect.minY }) {
            let line = row.sorted { $0.place.rect.minX < $1.place.rect.minX }
            #expect(abs(line[0].place.rect.minX) < 0.001)
            for (a, b) in zip(line, line.dropFirst()) { #expect(abs(b.place.rect.minX - a.place.rect.maxX - 3) < 0.001) }
        }
        // Loose photos stand under their pages, dimmed.
        for photo in pages.photos where photo.home == .loose(7) {
            #expect(photo.place.opacity == FlowPlacement.dimmed)
            #expect(!pages.pages.contains { $0.place.rect.intersects(photo.place.rect) })
        }
    }

    @Test func flowIsContinuousInBetween() async throws {
        let (year, loose) = try await demoYear()
        let view = FlowPlacement()
        func scene(_ m: Double) -> StageScene { view.scene(year, loose: loose, camera: Camera(x: 720, y: 450, morph: m, rows: 340, anchorX: 700, anchorY: 900), size: size, focus: Focused()) }
        var before = scene(0)
        for step in 1...200 {
            let now = scene(Double(step) / 200)
            #expect(zip(before.photos, now.photos).allSatisfy { $0.id == $1.id && hypot($0.place.rect.midX - $1.place.rect.midX, $0.place.rect.midY - $1.place.rect.midY) < 260 && abs($0.place.rect.width - $1.place.rect.width) < 30 })
            before = now
        }
    }

    @Test(arguments: [CGSize(width: 1440, height: 900), CGSize(width: 820, height: 560), CGSize(width: 2300, height: 900)], shapes)
    func flowsWallShowsTheWholeYearInTheWindow(window: CGSize, product: PrintProduct) async throws {
        let (year, loose) = try await demoYear(product)
        let view = FlowPlacement(), camera = Camera(x: window.width / 2, y: window.height / 2, morph: -1)
        let scene = view.scene(year, loose: loose, camera: camera, size: window, focus: Focused())
        let photos = scene.photos.filter { if case .cover = $0.home { false } else { true } }, wanted = year.pages.flatMap(\.placed).count + loose.values.flatMap { $0 }.count
        #expect(photos.count == wanted && Set(photos.map(\.photo.id)).count == wanted)
        #expect(photos.allSatisfy { CGRect(origin: .zero, size: window).insetBy(dx: -0.01, dy: -0.01).contains($0.place.rect) && $0.place.rect.width > 2 && $0.place.opacity > 0 && $0.place.turn == 0 })
        for (i, a) in photos.enumerated() { for b in photos[(i + 1)...] { #expect(!a.place.rect.insetBy(dx: 0.01, dy: 0.01).intersects(b.place.rect)) } }
        #expect(photos.allSatisfy { !$0.place.rect.intersects(FlowWall.cover(window, year.tall)) })
        #expect(scene.pages.allSatisfy { ($0.side == .front) == ($0.place.opacity > 0) })
        // Both ways into the wall end at the same picture.
        let other = view.scene(year, loose: loose, camera: Camera(x: camera.x, y: camera.y, morph: 2), size: window, focus: Focused())
        #expect(zip(scene.photos, other.photos).allSatisfy { $0.id == $1.id && isNear($0.place.rect, $1.place.rect) && $0.place.opacity == $1.place.opacity })
    }

    @Test(arguments: shapes) func flowNeverJumps(product: PrintProduct) async throws {
        let (year, loose) = try await demoYear(product)
        let view = FlowPlacement()
        var camera = view.camera(for: .month(7), year, loose: loose, size: size, from: Camera(morph: 1))
        func onScreen(_ camera: Camera) -> [PhotoID: CGRect] {
            Dictionary(uniqueKeysWithValues: view.scene(year, loose: loose, camera: camera, size: size, focus: Focused()).photos.map { ($0.id, camera.toScreen($0.place.rect, size)) })
        }
        // From the pages to the rows, on to the wall, back, and around the other way.
        var before = onScreen(camera), farthest = 0.0, step = 0.0
        let first = Array(stride(from: 1.0, to: -1, by: -0.005)), back = Array(stride(from: -1.0, to: 1, by: 0.005)), short = Array(stride(from: 1.0, to: 2, by: 0.005))
        for (i, goal) in (first + [-1] + back + short).enumerated() {
            camera = view.moved(camera, to: goal, at: CGPoint(x: 700, y: 450), stays: true, size)
            let now = onScreen(camera), move = now.map { id, r in hypot(r.midX - before[id]!.midX, r.midY - before[id]!.midY) }.max()!
            if move > farthest { farthest = move; step = Double(i) }
            before = now
        }
        #expect(farthest < 260, "at step \(step)")
        #expect(camera.morph > 1.9 && camera.zoom == 1)
    }

    @Test(arguments: shapes) func thePhotoUnderThePointerStays(product: PrintProduct) async throws {
        let (year, loose) = try await demoYear(product)
        let view = FlowPlacement(), start = view.camera(for: .spread(year.spreads.filter { $0.month == 7 }[3].id), year, loose: loose, size: size, from: Camera(morph: 1))
        let scene = view.scene(year, loose: loose, camera: start, size: size, focus: Focused())
        let photo = scene.photos.filter { $0.home.page != nil }.min { abs(start.toScreen($0.place.rect, size).midY - 400) < abs(start.toScreen($1.place.rect, size).midY - 400) }!
        let at = start.toScreen(photo.place.rect.middle, size)
        for end in [0.0, 2] {
            var camera = start
            for part in stride(from: 0.0, through: 1, by: 0.05) {
                camera = view.moved(camera, to: mix(1, end, part), at: at, stays: true, size)
                let now = view.scene(year, loose: loose, camera: camera, size: size, focus: Focused()).photos.first { $0.id == photo.id }!
                // It flies in a slight arc, so a little is allowed. On the way to the wall, all of which fits the window, only the start can keep it.
                if end == 0 || part < 0.1 { #expect(abs(camera.toScreen(now.place.rect, size).midY - at.y) < 50, "\(end) \(part)") }
            }
        }
    }

    @Test func namesStayAtTheTopAndPushEachOther() async throws {
        let (year, loose) = try await demoYear()
        let view = FlowPlacement()
        for morph in [0.0, 1] {
            var seen: Set<String> = []
            let height = view.scene(year, loose: loose, camera: Camera(morph: morph), size: size, focus: Focused()).content.height
            for y in stride(from: 450.0, to: height - 450, by: 7) {
                let camera = Camera(x: 720, y: y, morph: morph)
                let labels = view.scene(year, loose: loose, camera: camera, size: size, focus: Focused()).labels.filter { $0.place.opacity > 0.3 }
                let months = labels.filter { $0.weight == .bold }.map { (name: $0.text, rect: camera.toScreen($0.place.rect, size)) }.sorted { $0.rect.minY < $1.rect.minY }
                for (a, b) in zip(months, months.dropFirst()) { #expect(b.rect.minY - a.rect.minY > 24, "\(a) \(b)") }
                // Below the window's own title and buttons, except while it is being pushed out.
                #expect(months.allSatisfy { $0.rect.minY > 36 })
                for label in labels where label.place.isInWindow { seen.insert(label.text) }
            }
            #expect(["March", "May", "July", "Alps", "Sea"].allSatisfy { name in seen.contains { $0.hasPrefix(name) } }, "\(seen)")
        }
    }

    // MARK: Camera and springs

    @Test func zoomingKeepsThePointUnderThePointer() {
        let camera = Camera(x: 310, y: -40, zoom: 0.8), p = CGPoint(x: 200, y: 700)
        let a = camera.toSpace(p, size), b = camera.zoomed(to: 3.1, at: p, size).toSpace(p, size)
        #expect(hypot(a.x - b.x, a.y - b.y) < 1e-9)
    }

    @Test func aFlightStartsAndEndsExactly() {
        let a = Camera(x: 0, y: 0, zoom: 0.4), b = Camera(x: 900, y: 300, zoom: 4)
        let flight = Flight(from: a, to: b, size: size)
        #expect(flight.camera(at: flight.duration) == b)
        for (t, c) in [(0, a), (flight.duration - 1e-6, b)] {
            let now = flight.camera(at: t)
            #expect(abs(now.x - c.x) < 0.01 && abs(now.y - c.y) < 0.01 && abs(now.zoom / c.zoom - 1) < 0.001)
        }
    }

    @Test func springsDoNotDependOnTheFrameRate() {
        func after(_ frames: Int) -> Double {
            let s = SpringStep(stiffness: 13, damping: 0.86, dt: 0.3 / Double(frames))
            var x = 100.0, v = 0.0
            for _ in 0..<frames { (x, v) = (s.xx * x + s.xv * v, s.vx * x + s.vv * v) }
            return x
        }
        #expect(abs(after(3) - after(36)) < 1e-6)
        #expect(abs(after(36)) < 20)
    }

    // MARK: Dragging

    @Test func theDragPreviewIsWhatTheDropMakes() async throws {
        let (year, loose) = try await demoYear()
        let view = CanvasPlacement(), camera = view.camera(for: .month(7), year, loose: loose, size: size, from: Camera())
        let scene = view.scene(year, loose: loose, camera: camera, size: size, focus: Focused())
        let filled = year.month(7)!.pages.filter { $0.placed.count > 1 }, a = filled[0].placed[0], b = filled[1].placed[0]
        let from = scene.photos.first { $0.photo.id == a.id }!
        var drag = Drag(photo: a.photo, id: from.id, from: from.home, base: year, point: .zero, start: scene, new: from)
        drag.goal = .swap(b.id)
        drag.preview = drag.previewed(dropping: .swap(b.id))
        let shown = drag.laid(over: scene)
        var after = year
        after.drop(a.photo, on: .swap(b.id))
        let real = view.scene(after, loose: loose, camera: camera, size: size, focus: Focused())
        #expect(shown.photos.count == scene.photos.count)
        for id in [a.id, b.id] { #expect(isNear(shown.photos.first { $0.photo.id == id }!.place.rect, real.photos.first { $0.photo.id == id }!.place.rect)) }
    }
}
