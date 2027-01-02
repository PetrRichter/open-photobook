import AppKit
import BookCore
import CoreGraphics
import Foundation
import IOSurface
@testable import PhotoBook
import Testing

private final class NoLibrary: PhotoLibrary {
    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [] }
    func photos(in album: String?) async -> [Photo] { [] }
    func photos(from: Date, to: Date) async -> [Photo] { [] }
    func years() async -> [Int] { [] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

/// The print check goes on in the background when its test has ended, and needs its stage until then.
@MainActor private var kept: [Stage] = []

/// The tools over a July of two pages, close to its spread, without a window.
@MainActor private final class Desk {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), model: BookModel, stage: Stage, tools: Tools
    /// `isCalm`: with less motion, whatever this Mac is set to; GitHub's Macs ask for less, most others do not.
    init(isCalm: Bool = false) async {
        model = BookModel(library: NoLibrary(), store: BookStore(folder: folder), layouter: TreeLayouter())
        await model.start()
        let photos: [Photo] = (0..<7).map { i in
            let isTall = i % 3 == 0
            return Photo(id: "p\(i)", width: isTall ? 3000 : 4000, height: isTall ? 4000 : 3000, date: Date(timeIntervalSince1970: 1_750_000_000 + Double(i)))
        }
        var book = MonthBook(year: model.year.year, month: 7), a = Page(photos: Array(photos[..<4])), b = Page(photos: Array(photos[4...]))
        a.title = "Lake"; a.template = LayoutTemplate.all(for: 4)[0].id; b.template = LayoutTemplate.all(for: 3)[0].id
        a.fitAtOnce(); b.fitAtOnce()
        book.pages = [a, b]
        model.edit { $0.put(book); $0.cover.front = Cover.Picture(photos[0]); return [] }
        stage = Stage(model: model)
        stage.isCalm = isCalm
        stage.view.setFrameSize(CGSize(width: 1440, height: 900))
        tools = Tools(model: model, stage: stage)
        tools.start()
        stage.refresh()
        stage.fly(to: .spread(model.year.spreads.first { $0.month == 7 }!.id))
        settle()
        stage.select(nil, page: left)
    }
    var left: UUID { model.year.month(7)!.pages[0].id }
    var right: UUID { model.year.month(7)!.pages[1].id }
    func settle() { for _ in 0..<600 { stage.view.step(1 / 60) } }
    func spot(_ photo: String) -> PhotoSpot { stage.scene.photos.first { $0.photo.id == photo && !{ if case .cover = $0 { true } else { false } }($0.home) }! }
    deinit { try? FileManager.default.removeItem(at: folder) }
}

@Suite struct ClearPictures {
    /// Its left half is red, the right one clear, as around a logo.
    @Test func whatIsClearInAPictureIsWhiteOnTheScreenToo() throws {
        let context = try #require(CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 20, height: 30))
        let logo = try #require(context.makeImage()), surface = try #require(Pictures.Picture(logo, atMost: 40)).surface
        #expect(logo.hasClearParts)
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self)  // blue, green, red
        let left = 5 * 4, right = 35 * 4
        #expect(bytes[left + 2] > 200 && bytes[left] < 100)
        for i in 0..<3 { #expect(bytes[right + i] > 250) }
    }
}

@Suite struct PlacingControls {
    let window = CGRect(x: 10, y: 56, width: 1420, height: 830), size = CGSize(width: 280, height: 42)
    func at(_ thing: CGRect, _ sides: [Beside] = [.below, .above, .trailing, .leading], avoiding: [CGRect] = []) -> CGRect { CGRect(origin: corner(of: size, beside: thing, on: sides, inside: window, avoiding: avoiding), size: size) }

    @Test func aControlStandsUnderItsPhoto() {
        let thing = CGRect(x: 400, y: 200, width: 300, height: 200)
        #expect(at(thing) == CGRect(x: 410, y: 410, width: 280, height: 42))
    }

    @Test func itStaysInsideTheWindowAndNeverCoversThePhoto() {
        for x in stride(from: -100.0, to: 1400, by: 170) {
            for y in stride(from: 0.0, to: 850, by: 90) {
                for (w, h) in [(80.0, 60.0), (500, 300), (200, 700)] {
                    let thing = CGRect(x: x, y: y, width: w, height: h), frame = at(thing), seen = thing.intersection(window)
                    #expect(window.contains(frame))
                    if !seen.isNull, seen.width > 20, seen.height > 20 { #expect(!frame.insetBy(dx: 1, dy: 1).intersects(thing), "\(thing)") }
                }
            }
        }
    }

    @Test func itGoesAboveWhenTheBarIsBelow() {
        let thing = CGRect(x: 600, y: 500, width: 300, height: 300)
        #expect(at(thing, avoiding: [CGRect(x: 390, y: 828, width: 660, height: 72)]).maxY <= 490)
    }

    /// With larger text the bar of a photo across both pages stood over the loose photos under it.
    @Test func itCoversAPhotosEdgeRatherThanTheRowUnderIt() {
        let photo = CGRect(x: 143, y: 96, width: 1154, height: 578), bar = CGSize(width: 467, height: 60), window = CGRect(x: 6, y: 66, width: 1428, height: 822)
        let row = stride(from: 200.0, to: 1200, by: 60).map { CGRect(x: $0, y: 700, width: 120, height: 85) }
        func top(_ weight: Double) -> Double { Double(corner(of: bar, beside: photo, on: Beside.photo(over: row).sides, inside: window, avoiding: row, weight: weight).y) }
        #expect(top(Beside.photo(over: row).weight) == 66 && top(5) == 684)
    }

    /// In the smallest window with larger text it stood at the right, over the middle of the photo and under the side bar. The bars are as wide as in German and in French.
    @Test(arguments: [467.0, 427.0]) func inTheSmallestWindowItStaysClearOfTheSideBar(width: Double) {
        let photo = CGRect(x: 148, y: 80, width: 604, height: 302), window = CGRect(x: 6, y: 66, width: 888, height: 514), sideBar = CGRect(x: 793, y: 132, width: 95, height: 338)
        let row = (0..<30).map { CGRect(x: 230 + Double($0) * 14, y: 402, width: 40, height: 50) }, beside = Beside.photo(over: row), bar = CGSize(width: width, height: 60)
        let frame = CGRect(origin: corner(of: bar, beside: photo, on: beside.sides, inside: window, avoiding: row, weight: beside.weight), size: bar)
        #expect(frame.minY == 66 && !frame.intersects(sideBar), "\(frame)")
    }

    /// In a small window the row of loose photos is nearer to the page than the bar is high: the bar lay over them.
    @Test func inASmallWindowItGoesAboveThePhotoRatherThanOverTheTray() {
        let photo = CGRect(x: 236, y: 160, width: 88, height: 152), window = CGRect(x: 6, y: 56, width: 808, height: 512), bar = CGSize(width: 278, height: 47), beside = Beside.photo(over: [])
        let row = (0..<7).map { CGRect(x: 64 + Double($0) * 50, y: 358, width: 42, height: 30) }
        let free = CGRect(origin: corner(of: bar, beside: photo, on: beside.sides, inside: window, weight: beside.weight), size: bar)
        let frame = CGRect(origin: corner(of: bar, beside: photo, on: beside.sides, inside: window, avoiding: row, weight: beside.weight), size: bar)
        #expect(row.contains { $0.intersects(free) } && !row.contains { $0.intersects(frame) } && !frame.intersects(photo), "\(frame)")
    }

    @Test func aPhotoWithNothingUnderItMayHaveItsBarOnAnySide() {
        #expect(Beside.photo(over: []).sides == [.below, .above, .trailing, .leading] && Beside.photo(over: []).weight == 5)
    }

    @Test func aPhotoThatFillsTheWindowStillHasItsControl() { #expect(window.contains(at(CGRect(x: -50, y: -50, width: 1600, height: 1100)))) }
}

@Suite struct MovingAPhotoInItsFrame {
    let placed: Placed = {
        var placed = Page(photos: [Photo(id: "a", width: 4000, height: 3000, date: .now)]).placed[0]
        placed.slot = Slot(x: 10, y: 10, width: 60, height: 60)
        return placed
    }()

    @Test func zoomStaysBetweenOneAndFour() {
        #expect(placed.zoomed(to: 9, x: 30, y: 30).zoom == 4)
        #expect(placed.zoomed(to: 0.2, x: 30, y: 30).zoom == 1)
    }
    @Test func whatIsUnderThePointerStaysThere() {
        var p = placed
        p.focus = Focus(x: 0.4, y: 0.5, zoom: 1.5)
        func part(_ p: Placed, _ x: Double, _ y: Double) -> (Double, Double) { let w = p.slot.covered(byAspect: p.photo.aspect, focus: p.focus); return ((p.slot.x + x - w.x) / w.width, (p.slot.y + y - w.y) / w.height) }
        let before = part(p, 22, 37)
        p.focus = p.zoomed(to: 2.6, x: 22, y: 37)
        let after = part(p, 22, 37)
        #expect(abs(before.0 - after.0) < 0.0001 && abs(before.1 - after.1) < 0.0001)
    }
    @Test func theFrameIsNeverEmpty() {
        var p = placed
        for (dx, dy) in [(500.0, 500.0), (-900, 3), (2, -900)] {
            p.focus = p.moved(dx, dy)
            let w = p.slot.covered(byAspect: p.photo.aspect, focus: p.focus)
            #expect(w.x <= p.slot.x + 0.001 && w.y <= p.slot.y + 0.001 && w.x + w.width >= p.slot.x + p.slot.width - 0.001 && w.y + w.height >= p.slot.y + p.slot.height - 0.001)
        }
    }
    @Test func thePhotoFollowsTheHand() {
        var p = placed
        p.focus = Focus(x: 0.5, y: 0.5, zoom: 2)
        let a = p.slot.covered(byAspect: p.photo.aspect, focus: p.focus)
        p.focus = p.moved(7, -5)
        let b = p.slot.covered(byAspect: p.photo.aspect, focus: p.focus)
        #expect(abs(b.x - a.x - 7) < 0.001 && abs(b.y - a.y + 5) < 0.001)
    }
}

@MainActor @Suite(.serialized) struct ToolsOnTheStage {
    @Test func aHoverShowsOnThePageAndLeavesTheBookAlone() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year, was = desk.spot("p1").place.rect
        let undone = desk.model.canUndo, other = Choice.layout(LayoutTemplate.all(for: 4)[1])
        tools.hover(other, true); desk.settle()
        #expect(desk.spot("p1").place.rect != was)
        #expect(desk.model.year == before && desk.model.canUndo == undone)
        tools.hover(other, false); desk.settle()
        #expect(desk.spot("p1").place.rect == was)
        tools.scope = .month
        tools.hover(.look(.night), true); desk.settle()
        #expect(desk.stage.page(desk.right)?.paper == Look.night.paper && desk.model.year == before)
        tools.keep(.look(.night))
        #expect(desk.model.year.month(7)!.pages.allSatisfy { $0.look == .night })
        desk.model.undo()
        #expect(desk.model.year == before)
    }

    /// The page as it is tried on looks like the page as it is kept: which photo lies on top, and the paper around it.
    @Test func photosOverEachOtherAreTriedOnWithTheirPaper() async {
        let desk = await Desk(), tools = desk.tools, all = LayoutTemplate.all(for: 4)
        let piled = all.first { $0.id.hasPrefix("p(") }!, plain = all[0]
        func edges() -> [String: PhotoSpot.Edge] {
            let here = desk.stage.scene.photos.filter { $0.home == .page(desk.left) }
            return Dictionary(uniqueKeysWithValues: here.compactMap { spot in spot.edge.map { (spot.photo.id, $0) } })
        }
        #expect(edges().isEmpty)
        tools.hover(.layout(piled), true); desk.settle()
        let tried = edges()
        #expect(!tried.isEmpty)
        tools.hover(.layout(piled), false); tools.keep(.layout(piled)); desk.settle()
        #expect(edges() == tried)
        tools.hover(.layout(plain), true); desk.settle()
        #expect(edges().isEmpty, "and a plain layout has none of it")
    }

    @Test func theSideBarShowsWhichPageItWorksOn() async {
        let desk = await Desk(), tools = desk.tools, line = desk.stage.view.selection
        #expect(tools.markedPage == nil && line.isHidden, "not while the side bar is folded")
        tools.show(.layouts); desk.settle()
        #expect(tools.markedPage == desk.left && !line.isHidden && abs(line.position.x - desk.stage.page(desk.left)!.place.rect.midX) < 0.1)
        desk.stage.select(nil, page: desk.right); desk.settle()
        #expect(tools.markedPage == desk.right && abs(line.position.x - desk.stage.page(desk.right)!.place.rect.midX) < 0.1)
        desk.stage.select(desk.spot("p5").id, page: desk.right); desk.settle()
        #expect(tools.markedPage == nil && abs(line.position.x - desk.spot("p5").place.rect.midX) < 0.1, "a photo has its own frame")
        desk.stage.select(nil, page: desk.right); tools.show(nil); desk.settle()
        #expect(tools.markedPage == nil && line.isHidden)
    }

    @Test func leavingOneChoiceForTheNextKeepsTheNext() async {
        let desk = await Desk(), all = LayoutTemplate.all(for: 4)
        desk.tools.hover(.layout(all[1]), true)
        desk.tools.hover(.layout(all[2]), true)
        desk.tools.hover(.layout(all[1]), false)  // SwiftUI may report the leaving late
        #expect(desk.tools.tried == .layout(all[2]))
    }

    @Test func whatIsTriedOnStaysWhenAPhotosSubjectIsFound() async throws {
        let desk = await Desk(), tools = desk.tools, model = desk.model, all = LayoutTemplate.all(for: 4)
        let subject = try #require(PhotoSubject(faces: [CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)], salient: []))
        tools.hover(.layout(all[2]), true); desk.settle()
        let before = model.year
        model.edit { $0.see([.page(before.pages[0].placed[1].photo): subject]); return [] }
        desk.stage.refresh(); tools.follow()
        #expect(model.year != before && tools.tried == .layout(all[2]) && tools.trial?.of == model.year)
        #expect(tools.trial?.result.pages.first?.placed.contains { $0.subject == subject } == true)
        model.edit { $0.cover.title = "Another"; return [] }
        tools.follow()
        #expect(tools.tried == nil, "a real change ends it")
    }

    @Test func aVeryWideLoosePhotoHasItsControlToo() async {
        let desk = await Desk(), wide = Photo(id: "wide", width: 6000, height: 1500, date: .now)
        desk.model.drop(wide, on: .loose(7)); desk.stage.refresh(); desk.settle()
        desk.stage.select(desk.spot("wide").id, page: nil)
        #expect(desk.tools.onScreen(desk.spot("wide").place.rect).height < 40)
        guard case .photo(let photo) = desk.tools.subject else { Issue.record("no control"); return }
        #expect(photo.photo.id == "wide")
    }

    @Test func aCropIsOneStepAndEscapeLeavesNothing() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year
        desk.stage.select(desk.spot("p2").id, page: desk.left)
        tools.zoomCrop(to: 2); tools.moveCrop(by: CGSize(width: 30, height: 10)); tools.zoomCrop(to: 3); desk.settle()
        #expect(desk.model.year == before && desk.stage.scene.photos.contains { $0.id.copy == -9 })
        tools.endCrop(keep: false); desk.settle()
        #expect(desk.model.year == before && !desk.stage.scene.photos.contains { $0.id.copy == -9 })
        tools.zoomCrop(to: 3); tools.moveCrop(by: CGSize(width: 30, height: 10)); tools.endCrop(keep: true)
        #expect(desk.model.year.page(desk.left)!.placed.first { $0.id == "p2" }!.focus?.zoom == 3)
        desk.model.undo()
        #expect(desk.model.year == before)
        tools.zoomCrop(to: 2); desk.model.undo()
        #expect(tools.cropping == nil && desk.model.year == before, "Command-Z in a crop only ends it")
    }

    @Test func aCropIsHandedBackToTheApp() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year
        desk.stage.select(desk.spot("p2").id, page: desk.left)
        tools.zoomCrop(to: 3); tools.endCrop(keep: true); desk.settle()
        let cropped = desk.model.year
        tools.startCrop(); tools.resetCrop(); desk.settle()
        #expect(tools.cropping != nil && tools.cropping?.placed.focus == nil && desk.model.year == cropped, "the book waits for the end of the crop")
        tools.endCrop(keep: true)
        #expect(desk.model.year == before, "as if it had never been cropped")
        desk.model.undo()
        #expect(desk.model.year == cropped)
        tools.startCrop(); tools.resetCrop(); tools.endCrop(keep: false)
        #expect(desk.model.year == cropped)
    }

    @Test func theBarOfAPhotoStandsBesideItsWordsToo() async {
        let desk = await Desk(), tools = desk.tools, right = desk.right
        desk.model.edit { year in
            guard var page = year.page(right) else { return [] }
            page.placed[0].caption = "At the hut"; page.fitAtOnce(); year.put(page)
            year.cover.back = Cover.Picture(page.placed[0].photo); year.cover.text = "A year outside."
            return []
        }
        desk.stage.refresh(); desk.settle()
        let named = desk.spot("p4"), plain = desk.spot("p5")
        let photo = tools.onScreen(named.place.rect), both = tools.withItsWords(named)
        func isNear(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.01 }
        #expect(both.maxY > photo.maxY + 3 && isNear(both.minY, photo.minY) && both.minX == photo.minX && both.width == photo.width)
        #expect(isNear(tools.withItsWords(plain).maxY, tools.onScreen(plain.place.rect).maxY))
        desk.stage.fly(to: .spread(desk.stage.page(tools.coverID)!.spread)); desk.settle()
        tools.openCover(true); desk.settle()
        let back = desk.stage.scene.photos.first { if case .cover(.back) = $0.home { true } else { false } }!
        #expect(tools.withItsWords(back).maxY > tools.onScreen(back.place.rect).maxY + 3)
    }

    @Test func theWayToTheFontCoversNoOtherWords() async {
        let desk = await Desk(), tools = desk.tools, stage = desk.stage
        stage.show(.flow); desk.settle()
        let page = stage.page(desk.left)!, whole = tools.onScreen(page.place.rect), title = tools.besideWords(.title(desk.left), on: page)
        #expect(title.sides.first == .above && abs(title.thing.maxX - whole.maxX) < 0.01 && title.thing.width < whole.width / 2 && !title.avoiding.isEmpty, "at the right end, clear of the names")
        stage.show(.canvas); desk.settle()
        let cover = stage.page(tools.coverID)!
        #expect(tools.besideWords(.subtitle, on: cover).sides.first == .below, "the title stands above it")
        #expect(tools.besideWords(.coverTitle, on: cover).sides.first == .above)
    }

    @Test func aNoteOnThePageEndsBeforeTheSideBar() async {
        let desk = await Desk(isCalm: true), stage = desk.stage, view = stage.view
        #expect(desk.tools.hasRail && view.freeWidth(stage) == 1440 - Rail.width - Rail.trailing(.canvas) - 8)
        desk.tools.show(.text); desk.settle()
        #expect(stage.inset > 0 && view.freeWidth(stage) == stage.size.width - 12)
    }

    @Test func aPhotoIsLaidAcrossBothPagesTriedAndUndone() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year, left = desk.left, right = desk.right
        #expect(!tools.canLayAcross, "a page of four photos does not say which")
        desk.stage.select(desk.spot("p5").id, page: right)
        #expect(tools.canLayAcross && !tools.isAcross)
        func both() -> CGRect { desk.stage.page(left)!.place.rect.union(desk.stage.page(right)!.place.rect) }
        func lies() -> Bool { let r = desk.spot("p5").place.rect, b = both(); return abs(r.minX - b.minX) < 0.01 && abs(r.width - b.width) < 0.01 && abs(r.height - b.height) < 0.01 }
        tools.hover(.across(true), true); desk.settle()
        #expect(desk.model.year == before && lies() && desk.spot("p1").place.opacity == 0 && desk.spot("p6").place.opacity == 0, "it shows itself, without the others")
        tools.hover(.across(true), false); desk.settle()
        #expect(!lies() && desk.spot("p1").place.opacity == 1)

        tools.keep(.across(true)); desk.settle()
        #expect(tools.isAcross && lies() && desk.model.year.page(left)?.placed.map(\.id) == ["p5"] && desk.model.loose[7]?.count == 6)
        #expect(desk.stage.focused.photo?.photo == "p5" && desk.stage.focused.page == left)
        #expect(desk.stage.page(left)!.words.isEmpty && tools.fields(of: left) == [.caption(left, "p5")] && tools.fields(of: right).isEmpty, "the title waits")
        #expect(tools.isChosen(.across(true)) && !tools.isChosen(.layout(nil)))
        // Words on the photo.
        tools.type(.caption(left, "p5")); tools.typed("The whole lake"); desk.settle()
        #expect(tools.line(.caption(left, "p5"))?.line.string == "The whole lake" && lies())
        tools.typed(""); tools.endTyping()
        // Another layout ends it, as the switch does.
        tools.hover(.layout(LayoutTemplate.all(for: 1)[2]), true); desk.settle()
        #expect(!lies() && desk.stage.page(left)!.words.count == 1)
        tools.hover(.layout(LayoutTemplate.all(for: 1)[2]), false); desk.settle()
        #expect(lies())
        tools.keep(.across(false)); desk.settle()
        #expect(!tools.isAcross && !lies() && desk.model.year.page(left)?.placed.map(\.id) == ["p5"])
        desk.model.undo()
        #expect(tools.isAcross)
        while desk.model.year.isAcross(left), desk.model.canUndo { desk.model.undo() }
        #expect(desk.model.year == before, "one step brought everything back")
    }

    @Test func theVisiblePartIsChosenOverBothPages() async {
        let desk = await Desk(), tools = desk.tools
        desk.stage.select(desk.spot("p2").id, page: desk.left)
        tools.setAcross(true); desk.settle()
        let made = desk.model.year, page = desk.stage.page(desk.left)!.place.rect
        tools.zoomCrop(to: 1.5); tools.moveCrop(by: CGSize(width: 40, height: 0)); desk.settle()
        let frame = tools.frame(of: tools.cropping!)!.rect, seen = tools.visiblePage!, wide = desk.stage.camera.zoom * page.width * 2
        #expect(abs(seen.width - wide) < 0.01 && abs(frame.width / frame.height - 546.0 / 276) < 0.001, "the frame is as wide as both pages")
        tools.endCrop(keep: true); desk.settle()
        #expect(desk.model.year.page(desk.left)?.placed[0].focus?.zoom == 1.5 && tools.isAcross)
        desk.model.undo()
        #expect(desk.model.year == made)
    }

    @Test func aPhotoFromTheSideBarTakesThePlaceOfTheSelectedOne() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year
        func on(_ page: UUID) -> Set<String> { Set(desk.model.year.page(page)!.placed.map(\.id)) }
        func strange(_ id: String) -> Photo { Photo(id: id, width: 4000, height: 3000, date: .now) }
        desk.stage.select(desk.spot("p1").id, page: desk.left)
        tools.use(strange("x"))
        #expect(on(desk.left) == ["p0", "x", "p2", "p3"] && desk.model.loose[7]?.map(\.id) == ["p1"], "the old one is loose")
        #expect(desk.stage.focused.photo?.photo == "x", "the new one is selected, to try the next")
        tools.use(strange("y"))
        #expect(on(desk.left) == ["p0", "y", "p2", "p3"] && desk.model.loose[7]?.map(\.id) == ["p1"], "what was only tried leaves nothing behind")
        tools.use(desk.spot("p5").photo)
        #expect(on(desk.left) == ["p0", "p5", "p2", "p3"] && on(desk.right) == ["p4", "y", "p6"], "a photo of another page changes places")
        for _ in 0..<3 { desk.model.undo() }
        #expect(desk.model.year == before)
    }

    @Test func withOnlyThePageSelectedAPhotoJoinsIt() async {
        let desk = await Desk(), new = Photo(id: "x", width: 4000, height: 3000, date: .now)
        desk.tools.use(new)
        #expect(desk.model.year.page(desk.left)!.placed.count == 5 && desk.stage.focused.photo?.photo == "x")
    }

    @Test func aPhotoIsDraggedFromTheSideBarOntoAPage() async {
        let desk = await Desk(), new = Photo(id: "x", width: 4000, height: 3000, date: .now), at = desk.stage.rect(of: .photo(desk.spot("p5").id))!
        desk.tools.pickUp(new, at: CGPoint(x: 1300, y: 300)); desk.stage.moveDrag(to: at.middle); desk.settle()
        #expect(desk.stage.scene.photos.contains { $0.photo.id == "x" })
        desk.stage.drop(); desk.settle()
        #expect(desk.model.year.page(of: "x")?.id == desk.right && desk.model.year.page(of: "p5") == nil)
        desk.tools.pickUp(Photo(id: "z", width: 4000, height: 3000, date: .now), at: CGPoint(x: 1300, y: 300)); desk.stage.cancelDrag(); desk.settle()
        #expect(!desk.stage.scene.photos.contains { $0.photo.id == "z" })
    }

    /// The glass of the side bar hides the photo on the stage, so the tools show it above, as large as it will be beside the bar.
    @Test func aPhotoInTheHandIsSeenOverTheSideBar() async throws {
        let desk = await Desk(), stage = desk.stage, photo = Photo(id: "x", width: 4000, height: 3000, date: .now)
        desk.tools.show(.photos); desk.settle()
        let over = CGPoint(x: stage.size.width + 40, y: 300), beside = CGPoint(x: stage.size.width - 40, y: 300)
        desk.tools.pickUp(photo, at: over)
        let carried = try #require(stage.carried)
        let diagonal: Double = hypot(Double(carried.size.width), Double(carried.size.height))
        #expect(carried.photo.id == "x" && carried.point == over)
        #expect(abs(diagonal - 120) < 0.01)
        stage.moveDrag(to: beside); #expect(stage.carried == nil, "the stage shows it there")
        stage.moveDrag(to: over); #expect(stage.carried != nil)
        stage.cancelDrag(); #expect(stage.carried == nil)
        desk.tools.pickUp(photo, at: over); stage.drop(); #expect(stage.carried == nil)
    }

    @Test func theBookMakesRoomForTheOpenSideBar() async {
        for kind in ViewKind.allCases {
            let desk = await Desk(), stage = desk.stage
            stage.show(kind); desk.settle(); stage.fly(to: .spread(desk.model.year.spreads.first { $0.month == 7 }!.id)); desk.settle()
            stage.select(nil, page: desk.right); desk.settle()
            let was = stage.rect(of: .page(desk.right))!
            #expect(was.maxX <= stage.window.width - Rail.room, "\(kind): the folded bar stands beside the book")
            desk.tools.show(.photos); desk.settle()
            let open = stage.rect(of: .page(desk.right))!
            #expect(open.maxX <= stage.window.width - stage.inset && stage.inset > 300, "\(kind)")
            #expect(stage.rect(of: .page(desk.left))!.minX >= 0 && stage.focused.page == desk.right, "\(kind)")
            #expect(desk.tools.back() && desk.tools.open == nil && !desk.tools.back()); desk.settle()
            let again = stage.rect(of: .page(desk.right))!
            #expect(abs(again.minX - was.minX) < 1 && abs(again.width - was.width) < 1, "\(kind): and back where it was")
        }
    }

    @Test func aTitleStandsInTheSamePlaceWhileItIsTyped() async {
        let desk = await Desk(), tools = desk.tools, title = Field.title(desk.left), before = desk.model.year, box = tools.box(title)
        tools.type(title); desk.settle()
        #expect(tools.box(title) == box)
        tools.typed("Lak"); tools.typed("Lake "); tools.typed("Lake and hill"); tools.endTyping(); desk.settle()
        #expect(desk.model.year.page(desk.left)?.title == "Lake and hill" && tools.box(title)?.minX == box?.minX && tools.box(title)?.minY == box?.minY)
        desk.model.undo()
        #expect(desk.model.year == before)
    }

    @Test func anEmptyTitleMakesRoomOnlyOnTheScreen() async {
        let desk = await Desk(), before = desk.model.year, was = desk.spot("p5").place.rect
        desk.tools.type(.title(desk.right)); desk.settle()
        #expect(desk.spot("p5").place.rect != was && desk.model.year == before)
        desk.tools.endTyping(); desk.settle()
        #expect(desk.spot("p5").place.rect == was && desk.model.year == before)
    }

    @Test func theOpenedCoverFitsInTheWindow() async {
        let sheet = CoverSheet(pages: 24)
        for (width, height) in [(1440.0, 900.0), (900, 600), (2200, 1200)] {
            let window = CGRect(x: 0, y: 0, width: width, height: height), side = height * 0.64
            let front = Tools.openedFront(CGRect(x: width / 2 - side / 2, y: 90, width: side, height: side), sheet, window, margin: 44)
            let k = front.height / sheet.trimmed.height
            #expect(front.minX - (sheet.trimmedFront.x - sheet.trimmed.x) * k >= 43 && front.maxX <= width - 43)
        }
        let desk = await Desk()
        desk.stage.fly(to: .spread(desk.model.year.spreads[0].id)); desk.settle()
        desk.tools.openCover(true); desk.settle()
        #expect(desk.stage.page(Tools.backID) != nil && desk.stage.page(Tools.spineID) != nil)
        if let back = desk.stage.page(Tools.backID), let spine = desk.stage.page(Tools.spineID) {
            #expect(back.place.rect.maxX > spine.place.rect.minX && back.place.depth < spine.place.depth, "the closed book does not show through between them")
            #expect(abs(back.width / back.place.rect.width - spine.width / spine.place.rect.width) < 1e-9, "what is on them stays as large")
        }
        desk.stage.fly(to: .spread(desk.model.year.spreads.last!.id)); desk.settle(); desk.tools.follow(); desk.settle()
        #expect(!desk.tools.isCoverOpen && desk.stage.page(Tools.backID) == nil)
    }

    @Test func aProblemOnTheBackOrTheSpineOpensTheCover() async throws {
        let desk = await Desk(isCalm: true), print = desk.stage.desk, model = desk.model
        kept.append(desk.stage)
        let long = String(repeating: "Far too much to say. ", count: 200)
        model.edit { $0.cover.text = long; $0.cover.spine = long; return [] }
        for (side, page) in [(Cover.Side.back, Tools.backID), (.spine, Tools.spineID)] {
            for _ in 0..<500 where !print.problems.contains(where: { $0.kind == .coverTextIsCut(side) }) { try await Task.sleep(for: .milliseconds(10)) }
            let problem = try #require(print.problems.first { $0.kind == .coverTextIsCut(side) })
            desk.stage.fly(to: .spread(desk.model.year.spreads.last!.id)); desk.settle(); desk.tools.follow(); desk.settle()
            #expect(!desk.tools.isCoverOpen)
            print.show(problem)
            for _ in 0..<500 where desk.stage.focused.page != page { desk.stage.view.step(1 / 60); try await Task.sleep(for: .milliseconds(10)) }
            #expect(desk.tools.isCoverOpen && desk.stage.focused.page == page, "\(side)")
        }
    }
}

@MainActor @Suite struct FromTheTopAndTheKeyboard {
    @Test(arguments: [false, true]) func looksOpenOnThePageUnderTheEye(isCalm: Bool) async {
        let desk = await Desk(isCalm: isCalm)
        desk.stage.select(nil, page: desk.right)
        desk.tools.showLooks()
        #expect(desk.tools.open == .colours && desk.tools.scope == .page && desk.stage.focused.page == desk.right)
        desk.tools.showLooks()
        #expect(desk.tools.open == nil, "and close again")
        desk.stage.fly(to: .all); desk.settle()
        desk.tools.showLooks(); desk.settle()
        #expect(desk.tools.scope == .book && desk.stage.focused.isClose && desk.tools.page != nil)
    }

    /// Behind the last page the book is closed: what lies under its back must not be changed unseen.
    @Test(arguments: [false, true]) func atTheBackNothingWorksOnTheLastPages(isCalm: Bool) async {
        let desk = await Desk(isCalm: isCalm), stage = desk.stage, tools = desk.tools, before = desk.model.year
        stage.show(.book); desk.settle()
        stage.fly(to: .spread(before.spreads.last!.id)); desk.settle()
        stage.select(nil, page: desk.right); tools.show(.colours); desk.settle()
        let page = stage.rect(of: .page(desk.right))!
        #expect(stage.hit(page.middle) != nil && stage.month == 7 && !stage.focused.isAtBack)
        stage.step(1); desk.settle(); tools.follow(); desk.settle()
        #expect(stage.focused.isAtBack && stage.month == nil && stage.whereabouts.detail.isEmpty)
        #expect(tools.open == nil && !tools.hasRail && stage.inset == 0 && tools.openSpread == nil)
        for x in stride(from: 20.0, to: 1440, by: 60) { for y in stride(from: 70.0, to: 760, by: 60) { #expect(stage.hit(CGPoint(x: x, y: y)) == nil, "\(x) \(y)") } }
        tools.show(.layouts); #expect(tools.open == nil)
        #expect(tools.menu(for: stage.hit(page.middle)) == nil)
        stage.step(-1); desk.settle()
        #expect(!stage.focused.isAtBack && stage.hit(page.middle) != nil && stage.month == 7 && desk.model.year == before)
    }

    @Test func fromTheBackOneGetsToEditIt() async {
        for looks in [false, true] {
            let desk = await Desk(), stage = desk.stage, tools = desk.tools
            stage.show(.book); desk.settle()
            stage.fly(to: .spread(desk.model.year.spreads.last!.id)); desk.settle(); stage.step(1); desk.settle()
            if looks { tools.showLooks() } else { tools.editBack() }
            desk.settle(); tools.follow(); desk.settle()
            #expect(!stage.focused.isAtBack && tools.isCoverOpen && tools.side == .back && stage.page(Tools.backID) != nil)
            #expect(tools.open == (looks ? .colours : nil))
            tools.show(nil); stage.select(nil, page: nil); tools.follow(); desk.settle()
            #expect(!tools.isCoverOpen && stage.page(Tools.backID) == nil, "with nothing selected the closed book stands there again")
        }
    }

    @Test func theWholeBookIsForgottenWhereNobodyChoseIt() async {
        let desk = await Desk(isCalm: true), tools = desk.tools
        func looksFromAfar() { desk.stage.fly(to: .all); desk.settle(); tools.showLooks(); desk.settle() }
        looksFromAfar()
        #expect(tools.scope == .book)
        tools.show(.layouts)
        #expect(tools.open == .layouts && tools.scope == .page, "or the next border would be for all pages")
        tools.show(nil); desk.settle(); looksFromAfar()
        tools.show(nil)
        #expect(tools.scope == .page)
        desk.settle(); looksFromAfar()
        tools.scope = .book  // chosen by hand
        tools.show(.layouts)
        #expect(tools.scope == .book)
    }

    @Test func thePageMenuFindsAPageByItself() async {
        let desk = await Desk(), tools = desk.tools, count = desk.model.year.month(7)!.pages.count
        desk.stage.select(nil, page: desk.right); tools.follow()
        desk.stage.select(nil, page: nil)
        #expect(tools.page == nil && tools.pageAtHand == desk.right && tools.canMovePage(-1) && tools.canRemove(tools.pageAtHand))
        tools.atHand { tools.addPage() }
        #expect(desk.model.year.month(7)!.pages.count == count + 1)
        desk.stage.fly(to: .all); desk.settle()
        #expect(tools.pageAtHand == nil, "far away none is meant")
    }

    /// Flow shows a month without pages: the nearest pages lie outside the window, and nothing may happen to them there.
    @Test func thePageMenuLeavesPagesOutOfSightAlone() async {
        let desk = await Desk(isCalm: true), tools = desk.tools, stage = desk.stage
        let photos: [Photo] = (0..<120).map { Photo(id: "a\($0)", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_754_500_000 + Double($0))) }
        desk.model.edit { year in
            var august = MonthBook(year: year.year, month: 8)
            august.aside = photos
            year.put(august)
            return []
        }
        stage.refresh(); stage.show(.flow); desk.settle()
        stage.fly(to: .month(8)); desk.settle()
        stage.select(nil, page: nil)
        #expect(stage.focused.isClose && tools.pageAtHand == nil && !tools.canMovePage(1) && !tools.canRemove(tools.pageAtHand))
        stage.fly(to: .spread(desk.model.year.spreads.first { $0.month == 7 }!.id)); desk.settle()
        #expect(tools.pageAtHand != nil)
    }

    @Test func theCoverHasItsWordsBeforeItIsSelected() async {
        let desk = await Desk(), tools = desk.tools
        #expect(!tools.isAtCover)
        desk.stage.fly(to: .spread(desk.model.year.spreads[0].id)); desk.settle()
        desk.stage.select(nil, page: nil)
        #expect(tools.side == nil && tools.isAtCover)
        desk.stage.select(nil, page: tools.coverID)
        #expect(tools.side == .front && tools.isAtCover)
    }

    @Test func withLessMotionTheStageKnowsAtOnceWhereItIs() async {
        let desk = await Desk(isCalm: true), stage = desk.stage, july = desk.model.year.spreads.first { $0.month == 7 }!.id
        stage.fly(to: .all)
        #expect(stage.isHome && !stage.focused.isClose && !stage.isFlying)
        stage.fly(to: .spread(july))
        #expect(!stage.isHome && stage.focused.isClose && stage.focused.spread == july)
        stage.refresh(); desk.settle()
        #expect(!stage.isHome && stage.focused.isClose && stage.focused.spread == july, "a change of the book right after it does not lead back")
    }

    @Test func aPageMovesWithinItsMonth() async {
        let desk = await Desk(), left = desk.left, right = desk.right
        desk.stage.select(nil, page: left)
        #expect(!desk.tools.canMovePage(-1) && desk.tools.canMovePage(1))
        desk.tools.movePage(1)
        #expect(desk.left == right && desk.right == left && desk.stage.focused.page == left && !desk.tools.canMovePage(1))
        desk.model.undo()
        #expect(desk.left == left)
    }

    @Test func thePhotoStaysSelectedInAnotherView() async {
        let desk = await Desk(), id = desk.spot("p5").id, page = desk.right
        desk.stage.select(id, page: page)
        for kind in [ViewKind.flow, .live, .book] {
            desk.stage.show(kind); desk.settle()
            #expect(desk.stage.focused.photo == id && desk.stage.focused.page == page, "\(kind)")
        }
    }

    @Test func aFontIsTriedOnAndKeptForTheWholeMonth() async {
        let desk = await Desk(), tools = desk.tools, title = Field.title(desk.left), before = desk.model.year
        tools.hover(.text(title, .face(.didot)), true); desk.settle()
        guard case .text(_, let font, _, _, _) = desk.stage.page(desk.left)!.words[0] else { Issue.record("there is a title"); return }
        #expect(font.font == TextStyle.Face.didot.title && desk.model.year == before)
        tools.hover(.text(title, .face(.didot)), false)
        tools.scope = .month; tools.keep(.text(title, .face(.didot)))
        #expect(desk.model.year.month(7)!.pages.allSatisfy { $0.titleStyle?.face == .didot })
        tools.scope = .page; tools.keep(.text(title, .face(nil)))
        #expect(desk.model.year.page(desk.left)?.titleStyle == nil && desk.model.year.page(desk.right)?.titleStyle != nil)
    }
    @Test func aSizeUnderTheHandIsOneStep() async {
        let desk = await Desk(), before = desk.model.year
        for size in 18...40 { desk.tools.resize(.title(desk.left), to: Double(size)) }
        desk.tools.endResizing()
        #expect(desk.model.year.page(desk.left)?.titlePoints == 40)
        desk.model.undo()
        #expect(desk.model.year == before)
    }
    @Test func wordsAreTypedUnderAPhoto() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year
        desk.stage.select(desk.spot("p5").id, page: desk.right)
        let field = tools.caption!
        let was = desk.spot("p5").place.rect
        tools.type(field); desk.settle()
        #expect(tools.typing == .caption(desk.right, "p5") && desk.model.year == before && tools.line(field)?.line.string == " " && desk.spot("p5").place.rect.height < was.height)
        tools.typed("At the lake"); desk.settle()
        let line = tools.line(field)!.line, slot = desk.model.year.page(desk.right)!.placed.first { $0.id == "p5" }!.slot
        #expect(line.string == "At the lake" && line.slot.y > slot.y + slot.height && tools.box(field) != nil)
        tools.typed(""); tools.endTyping()
        #expect(desk.model.year.page(desk.right) == before.page(desk.right))
    }

    @Test func thePaperAroundAPhotoGrowsWithThePageInEveryView() async {
        let desk = await Desk(), full = LayoutTemplate.all(for: 4).first { $0.id.hasPrefix("full") }!
        desk.tools.keep(.layout(full))
        for kind in ViewKind.allCases {
            desk.stage.show(kind); desk.settle()
            let page = desk.stage.page(desk.left)!.place.rect, edges = desk.stage.scene.photos.filter { $0.home == .page(desk.left) }.compactMap(\.edge?.width)
            #expect(edges.count == 3 && edges.allSatisfy { abs($0 / page.width - 2.5 / PageSize.trim) < 0.0001 }, "\(kind)")
        }
    }
}

@MainActor @Suite struct NotesOnThePage {
    /// A note on the left page, and where a point of it is in the window.
    private func desk(_ note: Note) async -> (Desk, Field) {
        let desk = await Desk(), left = desk.left
        desk.model.edit { year in var page = year.page(left)!; page.put(note); year.put(page); return [] }
        desk.stage.refresh(); desk.settle(); desk.tools.follow()
        return (desk, .note(left, note.id))
    }
    private func screen(_ desk: Desk, _ p: Note.Point) -> CGPoint { desk.tools.onScreen(Slot(x: p.x, y: p.y, width: 0, height: 0), on: desk.stage.page(desk.left)!).origin }

    @Test func aNewNoteIsInTheBookWithItsFirstLetterAndGoneWithoutOne() async {
        let desk = await Desk(), before = desk.model.year, left = desk.left
        desk.tools.addNote(); desk.settle()
        let field = desk.tools.typing!
        #expect(field.part == .notes && desk.model.year == before && desk.stage.page(left)!.notes.count == 1, "its paper lies there already")
        desk.tools.keep(.noteKind(field, .bubble)); desk.tools.keep(.text(field, .size(20))); desk.settle()
        #expect(desk.model.year == before && desk.tools.note(field)?.kind == .bubble && desk.tools.points(of: field) == 20)
        desk.tools.typed("C"); desk.tools.typed("Cheese!"); desk.tools.endTyping(); desk.settle()
        #expect(desk.model.year.page(left)?.notes?.map(\.text) == ["Cheese!"] && desk.tools.note == field && desk.tools.held == nil)
        desk.model.undo()
        #expect(desk.model.year == before, "one step")
        desk.stage.refresh(); desk.tools.follow()
        #expect(desk.tools.note == nil)
        desk.tools.addNote(); desk.tools.endTyping(); desk.settle()
        #expect(desk.model.year == before && desk.tools.note == nil && desk.stage.page(left)!.notes.isEmpty)
        desk.tools.addNote(); #expect(desk.tools.note(desk.tools.typing)?.kind == .bubble, "like the last one"); desk.tools.endTyping()
    }

    @Test func undoTakesAnEmptyNoteAwayAndNothingElse() async {
        let desk = await Desk(), before = desk.model.year
        desk.tools.addNote(); desk.settle()
        desk.model.undo()
        #expect(desk.model.year == before && desk.tools.note == nil && desk.tools.typing == nil && desk.tools.held == nil && desk.model.canUndo)
    }
    @Test func deletedInTheHandItStaysAway() async {
        let (desk, field) = await desk(Note(.paper, "Lunch", x: 60, y: 60)), tools = desk.tools, from = screen(desk, tools.drawn(field)!.note.middle)
        tools.select(note: field); tools.grasp(field, .paper, at: from)
        tools.moveNote(to: CGPoint(x: from.x + 30, y: from.y)); tools.removeNote()
        tools.moveNote(to: CGPoint(x: from.x + 60, y: from.y)); tools.letGo(); desk.settle()
        #expect((desk.model.year.page(desk.left)!.notes ?? []).isEmpty && tools.held == nil)
    }
    @Test func movedTwiceWithTheKeysIsTwoStepsWhenItWasLetGoOf() async {
        let (desk, field) = await desk(Note(.paper, "Lunch", x: 60, y: 60)), tools = desk.tools
        func right() { _ = tools.noteKey(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{F703}", charactersIgnoringModifiers: "\u{F703}", isARepeat: false, keyCode: 124)!) }
        tools.select(note: field); right(); right()
        let once = desk.model.year
        tools.select(note: nil); tools.select(note: field); right()
        #expect(desk.model.year != once)
        desk.model.undo(); #expect(desk.model.year == once)
    }

    @Test func aDragIsOneStepAndTheBookWaitsForItsEnd() async {
        let (desk, field) = await desk(Note(.paper, "Lunch", x: 60, y: 60)), before = desk.model.year, tools = desk.tools
        let start = tools.drawn(field)!.note.middle, from = screen(desk, start), k = tools.onScreen(desk.stage.page(desk.left)!.place.rect).width / 270
        #expect(tools.grip(at: from)?.field == field && tools.grip(at: from)?.grip == .paper)
        tools.select(note: field); tools.grasp(field, .paper, at: from)
        for i in 1...20 { tools.moveNote(to: CGPoint(x: from.x + Double(i) * k, y: from.y + Double(i) * 2 * k)); desk.stage.view.step(1 / 60) }
        #expect(desk.model.year == before)
        let there = tools.drawn(field)!.note.middle
        #expect(abs(there.x - start.x - 20) < 2 && abs(there.y - start.y - 40) < 2, "what is under the hand stays there")
        tools.letGo(); desk.settle()
        #expect(desk.model.year.page(desk.left)!.notes![0].x != 60 && tools.held == nil)
        desk.model.undo(); #expect(desk.model.year == before)
    }
    @Test func itSnapsToTheMiddleAndNeverLeavesThePage() async {
        let (desk, field) = await desk(Note(.paper, "Lunch", x: 60, y: 60)), tools = desk.tools
        let start = tools.drawn(field)!.note.middle
        tools.grasp(field, .paper, at: screen(desk, start))
        tools.moveNote(to: screen(desk, .init(x: 136, y: 90)))
        #expect(abs(tools.drawn(field)!.note.middle.x - 135) < 0.001 && tools.grasp?.across == 135)
        tools.moveNote(to: screen(desk, .init(x: 900, y: 90)))
        let around = tools.drawn(field)!.note.around
        #expect(around.x + around.width <= 265.001)
        tools.letGo()
        #expect(abs(desk.model.year.page(desk.left)!.drawn(desk.model.year.page(desk.left)!.notes![0]).around.x - around.x) < 0.001)
    }
    @Test func theOtherSideStaysWhenItGetsWiderAndTheMiddleWhenItTurns() async {
        let (desk, field) = await desk(Note(.paper, "Lunch with a view over the whole lake", x: 80, y: 80, turn: 0.4)), tools = desk.tools
        func corner() -> Note.Point { let n = tools.drawn(field)!.note; return n.onPage(x: -n.slot.width / 2, y: -n.slot.height / 2) }
        tools.select(note: field)
        let old = tools.drawn(field)!.note, before = corner(), side = old.onPage(x: old.box.width / 2, y: 0)
        #expect(tools.grip(at: screen(desk, side))?.grip == .width)
        tools.grasp(field, .width, at: screen(desk, side)); tools.moveNote(to: screen(desk, old.onPage(x: old.box.width / 2 + 40, y: 3)))
        #expect(abs(tools.drawn(field)!.note.slot.width - old.slot.width - 40) < 0.01 && abs(corner().x - before.x) < 0.01 && abs(corner().y - before.y) < 0.01)
        tools.letGo()
        let wide = tools.drawn(field)!.note
        tools.grasp(field, .turn, at: screen(desk, wide.onPage(x: 0, y: -60))); tools.moveNote(to: screen(desk, .init(x: wide.middle.x + 0.5, y: wide.middle.y - 60)))
        let straight = tools.drawn(field)!.note
        #expect(straight.turn == 0 && abs(straight.middle.x - wide.middle.x) < 0.01 && abs(straight.middle.y - wide.middle.y) < 0.01, "it snaps upright")
        tools.letGo()
    }
    @Test func theTipStaysWithWhoeverIsSpeaking() async {
        let (desk, field) = await desk(Note(.bubble, "Cheese!", x: 100, y: 60)), tools = desk.tools
        tools.select(note: field)
        let tip = tools.drawn(field)!.note.tip!
        #expect(tools.grip(at: screen(desk, tip))?.grip == .tip)
        tools.grasp(field, .tip, at: screen(desk, tip)); tools.moveNote(to: screen(desk, .init(x: 60, y: 160))); tools.letGo()
        let middle = tools.drawn(field)!.note.middle
        tools.grasp(field, .paper, at: screen(desk, middle)); tools.moveNote(to: screen(desk, .init(x: middle.x + 21, y: middle.y))); tools.letGo()
        #expect(tools.drawn(field)!.note.tip.map { abs($0.x - 60) < 0.01 && abs($0.y - 160) < 0.01 } == true && tools.drawn(field)!.note.middle.x > middle.x + 10)
    }

    @Test func itIsCopiedRemovedAndLetGoOf() async {
        let (desk, field) = await desk(Note(.paper, "Lunch", x: 60, y: 60)), tools = desk.tools, left = desk.left
        tools.select(note: field); tools.duplicateNote()
        let two = desk.model.year.page(left)!.notes!
        #expect(two.count == 2 && two[0].id != two[1].id && two[1].text == "Lunch" && two[1].x != two[0].x && tools.note == .note(left, two[1].id))
        tools.removeNote()
        #expect(desk.model.year.page(left)!.notes?.count == 1 && tools.note == nil)
        tools.select(note: field)
        desk.stage.select(nil, page: desk.right); tools.follow()
        #expect(tools.note == nil && desk.model.year.page(left)!.notes?.count == 1)
    }

    @Test func wordsOnAPhotoAreInsideItAndStayWhenItGoes() async {
        let desk = await Desk(), tools = desk.tools, spot = desk.spot("p5"), right = desk.right
        desk.stage.select(spot.id, page: right)
        tools.addWordsOnPhoto(); tools.typed("The lake"); tools.endTyping(); desk.settle()
        let page = desk.model.year.page(right)!, slot = page.placed.first { $0.id == "p5" }!.slot, note = page.drawn(page.notes![0]).box
        #expect(note.x >= slot.x && note.y >= slot.y && note.x + note.width <= slot.x + slot.width + 0.01 && note.y + note.height <= slot.y + slot.height + 0.01)
        #expect(page.notes![0].kind == .plain && page.notes![0].style?.colour == .white)
        desk.model.drop(spot.photo, on: .loose(7))
        #expect(desk.model.year.page(right)!.notes == page.notes)
    }
    @Test func aLongTitleOnAPhotoGrowsUpAndStaysInIt() async {
        let desk = await Desk(), tools = desk.tools, right = desk.right
        desk.stage.select(desk.spot("p5").id, page: right)
        tools.addWordsOnPhoto()
        func box() -> Slot { tools.drawn(tools.note)!.note.box }
        tools.typed("The"); let short = box()
        tools.typed("The lake on the way home from the hut, and all of us in it at last"); let long = box()
        let slot = desk.model.year.page(right)!.placed.first { $0.id == "p5" }!.slot
        #expect(long.height > short.height * 1.5 && abs(long.y + long.height - short.y - short.height) < 0.01, "its last line stays")
        #expect(long.y >= slot.y && long.y + long.height <= slot.y + slot.height + 0.01)
        tools.endTyping()
    }

    @Test func everyViewShowsItAndTheTurnerGetsTheSamePicture() async {
        let (desk, field) = await desk(Note(.paper, "Lunch", x: 60, y: 60, turn: 0.3))
        for kind in ViewKind.allCases {
            desk.stage.show(kind); desk.settle()
            #expect(desk.stage.page(desk.left)!.notes == [desk.tools.drawn(field)!.note], "\(kind)")
        }
        let note = desk.tools.drawn(field)!.note
        #expect(PagePainter.text(of: note).text == PagePainter.text(of: note.moved(x: 31.7, y: -12.3)).text, "moving it draws nothing anew")
    }
}

/// Whoever is typing, cropping or choosing does it to what is in front, and to nothing else.
@Suite(.serialized) @MainActor struct WhoGetsTheCommand {
    private func key(_ desk: Desk, _ text: String, _ code: UInt16) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)
        desk.stage.view.keyDown(with: event!)
    }
    /// More pages after the two of July.
    private func add(_ count: Int, to desk: Desk) {
        desk.model.edit { year in
            year.edit(month: 7) { book in
                for i in 0..<count {
                    var page = Page(photos: [Photo(id: "more\(i)", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_750_100_000 + Double(i)))])
                    page.fitAtOnce()
                    book.pages.append(page)
                }
            }
            return []
        }
        desk.stage.refresh(); desk.settle()
    }
    private func july(_ photo: Photo, of year: Int) -> MonthBook {
        var book = MonthBook(year: year, month: 7), page = Page(photos: [photo])
        page.fitAtOnce()
        book.pages = [page]
        return book
    }
    private func opened(_ number: Int, in desk: Desk) async {
        for _ in 0..<500 where desk.model.year.year != number { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(desk.model.year.year == number)
        desk.stage.refresh(); desk.settle(); desk.tools.follow()
    }

    @Test func aCropOfTheCoverStaysInItsBook() async {
        let desk = await Desk(), model = desk.model, tools = desk.tools, first = model.year.year, other = first - 1
        let photo = Photo(id: "other", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_700_000_000))
        await model.open(other)
        model.edit { $0.put(self.july(photo, of: other)); $0.cover.front = Cover.Picture(photo); return [] }
        await model.open(first)
        desk.stage.refresh(); desk.settle()
        desk.stage.fly(to: .spread(model.year.spreads[0].id)); desk.settle()
        let cover = desk.stage.scene.photos.first { $0.home == .cover(.front) }
        desk.stage.select(cover?.id, page: tools.coverID)
        tools.zoomCrop(to: 2)
        #expect(tools.cropping != nil)
        desk.stage.changeYear(other)
        #expect(tools.cropping == nil && desk.stage.focused.photo == nil)
        await opened(other, in: desk)
        #expect(model.year.cover.front?.focus?.zoom != 2, "the book that opens is as it was")
        await model.open(first)
        #expect(model.year.cover.front?.focus?.zoom == 2, "and the crop is kept where it was made")
    }

    @Test func aTitleBeingTypedDoesNotGoOnInAnotherBook() async {
        let desk = await Desk(), first = desk.model.year.year
        await desk.model.open(first - 1)
        desk.model.edit { $0.put(self.july(Photo(id: "other", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_700_000_000)), of: first - 1)); return [] }
        await desk.model.open(first)
        desk.stage.refresh(); desk.settle()
        desk.stage.show(.book); desk.settle()
        desk.stage.fly(to: .all); desk.settle()
        desk.tools.type(.coverTitle); desk.tools.typed("Mine")
        desk.stage.changeYear(first - 1)
        #expect(desk.tools.typing == nil)
        await opened(first - 1, in: desk)
        desk.tools.typed("Not here")
        #expect(desk.tools.typing == nil && desk.model.year.cover.title != "Mine" && desk.model.year.cover.title != "Not here")
        await desk.model.open(first)
        #expect(desk.model.year.cover.title == "Mine")
    }

    @Test func behindTheShelfThePagesAreSafe() async {
        let desk = await Desk(), stage = desk.stage, before = desk.model.year
        stage.select(desk.spot("p1").id, page: desk.left)
        stage.shelf.toggle()
        #expect(stage.shelf.isOpen && stage.bookWaits)
        key(desk, "\u{7f}", 51); key(desk, "\r", 36); key(desk, String(UnicodeScalar(NSRightArrowFunctionKey)!), 124)
        #expect(desk.model.year == before && desk.tools.cropping == nil && stage.focused.photo == desk.spot("p1").id)
        key(desk, "\u{1b}", 53)
        #expect(!stage.shelf.isOpen && !stage.bookWaits && stage.focused.photo == desk.spot("p1").id, "Escape closes the shelf and nothing else")
        key(desk, "\u{7f}", 51)
        #expect(desk.model.year.page(of: "p1") == nil, "now the key is the book's again")
    }

    @Test(arguments: [ViewKind.book, .live]) func typingEndsWhenItsPageIsTurnedAway(kind: ViewKind) async {
        let desk = await Desk(), tools = desk.tools, title = Field.title(desk.left)
        add(2, to: desk)
        desk.stage.show(kind); desk.settle()
        tools.type(title); desk.settle(); tools.follow()
        #expect(tools.typing == title, "while its page is open it goes on")
        desk.stage.step(1); desk.settle(); tools.follow()
        #expect(tools.typing == nil && desk.model.year.page(desk.left)?.title == "Lake")
    }

    @Test(arguments: [false, true]) func thePageLeftBehindIsNotSelected(isCalm: Bool) async {
        let desk = await Desk(isCalm: isCalm), stage = desk.stage
        add(2, to: desk)
        let july = desk.model.year.spreads.filter { $0.month == 7 }
        #expect(july.count == 2)
        stage.fly(to: .spread(july[0].id)); desk.settle()
        stage.select(nil, page: desk.left)
        stage.step(1)
        #expect(stage.focused.page == nil)
        desk.settle()
        #expect(stage.focused.spread == july[1].id && stage.focused.page == nil)

        // By hand, without letting go.
        stage.fly(to: .spread(july[0].id)); desk.settle()
        stage.select(nil, page: desk.left); desk.settle()
        #expect(stage.focused.page == desk.left)
        let from = stage.page(july[0].left?.id)!.place.rect.middle, to = stage.page(july[1].left?.id)!.place.rect.middle, zoom = stage.camera.zoom
        stage.pan(by: CGSize(width: (from.x - to.x) * zoom, height: (from.y - to.y) * zoom)); desk.settle()
        #expect(stage.focused.spread == july[1].id && stage.focused.page == nil)
    }

    @Test func inFlowThePageScrolledAwayIsNotSelected() async {
        let desk = await Desk(), stage = desk.stage, tools = desk.tools
        add(10, to: desk)
        stage.show(.flow); desk.settle()
        let july = desk.model.year.spreads.filter { $0.month == 7 }
        stage.fly(to: .spread(july[0].id)); desk.settle(); tools.follow()
        stage.select(nil, page: desk.left); desk.settle(); tools.follow()
        #expect(stage.focused.page == desk.left, "it stays while it is in sight")
        stage.fly(to: .spread(july[5].id))
        for _ in 0..<5 { stage.view.step(1 / 60) }
        #expect(stage.isMoving); tools.follow()
        desk.settle(); tools.follow()
        #expect(!stage.isMoving && stage.focused.page == nil)
    }

    /// The check looks through the book in the background.
    private func until(_ isTrue: () -> Bool) async { for _ in 0..<3000 where !isTrue() { try? await Task.sleep(for: .milliseconds(10)) } }
    @Test func aWarningIsShownOnceBeforeSavingAndCanBeAccepted() async throws {
        let desk = await Desk(), list = desk.stage.desk
        func bare() -> PrintProblem? { list.problems.first { $0.kind == .coverWithoutPhoto } }
        await until { !list.problems.isEmpty }
        #expect(!list.hasNews, "too few pages is no warning")
        desk.model.edit { $0.cover.front = nil; return [] }
        await until { bare() != nil }
        #expect(list.hasNews)
        list.toggle(); #expect(list.panel == .problems && !list.hasNews, "it was seen")
        list.close(); #expect(!list.hasNews)
        list.accept(try #require(bare()))
        #expect(bare() == nil && list.accepted == 1 && list.problems.contains { $0.isMustFix })
        list.showAccepted(); await until { bare() != nil }
        #expect(bare() != nil && list.accepted == 0)
    }
    @Test func howToOrderIsThereWithoutFiles() async {
        let desk = await Desk(), list = desk.stage.desk
        list.showOrdering(); #expect(list.panel == nil && !list.canOrder, "nobody has chosen a printer")
        list.choose(.ceweXL); list.showOrdering()
        #expect(list.panel == .ordering && desk.model.saved.isEmpty)
    }
    @Test func aListThatGoesOnEndsInTheMiddleOfARow() {
        let parts: [(height: Double, isRow: Bool)] = [(30, false), (50, true), (50, true), (30, false), (50, true)]
        #expect(PrintPanel.cut(parts, room: 300) == 210, "all of it")
        #expect(PrintPanel.cut(parts, room: 105) == 105, "already in the middle of the second row")
        #expect(PrintPanel.cut(parts, room: 168) == 117.5, "not right after a heading")
        #expect(PrintPanel.cut(parts, room: 82) == 67.5, "nor between two rows")
        #expect(PrintPanel.cut([(400, false)], room: 100) == 100)
        #expect(PrintPanel.cut([(30, false), (66, true)], room: 94) == 96, "a few points more than cutting the only row")
    }
    /// In the smallest window the remarks about the book took the whole list, and no problem was in sight.
    @Test func inALowWindowTheProblemsComeBeforeTheRemarks() {
        let one: [(height: Double, isRow: Bool)] = [(30, false), (66, true)]
        let four: [(height: Double, isRow: Bool)] = [(30, false), (66, true), (50, true), (50, true), (50, true)]
        let remarks: [Double] = [38, 36]
        let short = PrintPanel.list(one, remarks: remarks, order: 0, room: 168)
        #expect(short.isTight && short.height == 170, "all of it")
        let long = PrintPanel.list(four, remarks: remarks, order: 0, room: 168)
        #expect(long.isTight && long.height > 30 + 66 + 50 && long.height < 196, "two problems, and part of the third")
        let least = PrintPanel.list(four, remarks: remarks, order: 0, room: 64)
        #expect(least.isTight && least.height > 30 + 0.3 * 66, "at least the first one")
        let chosen = PrintPanel.list(four, remarks: [38, 0], order: 0, room: 168)
        #expect(chosen.isTight, "also with a printer")
        let high = PrintPanel.list(four, remarks: remarks, order: 30, room: 476)
        #expect(!high.isTight && high.height == 246)
    }
    @Test func theNoteDoesNotHideASmallPhoto() {
        let small = CGRect(x: 120, y: 300, width: 140, height: 100), atTheTop = CGRect(x: 120, y: 90, width: 140, height: 100), large = CGRect(x: 120, y: 100, width: 400, height: 300)
        #expect(StageView.top(inside: small, high: 50, window: 592, isPhoto: true) == 240, "above it")
        #expect(StageView.top(inside: atTheTop, high: 50, window: 592, isPhoto: true) >= 190 + 10 + 48, "under its bar")
        #expect(StageView.top(inside: large, high: 50, window: 592, isPhoto: true) == 340, "on its lower edge")
        #expect(StageView.top(inside: small, high: 50, window: 592, isPhoto: false) == 340)
    }
    @Test func theFoldedSideBarStandsClearOfTheMap() {
        for height in [420.0, 480, 592, 900] {
            let window = CGSize(width: 820, height: height), lift = Rail.lift(in: window)
            let bar: Double = (60 + height - 20 + 270) / 2 - lift, map: Double = height - 20 - CanvasPlacement.mapSize(window).height - 18
            if height > 450 { #expect(bar <= map - 8, "\(height)") }
            if height >= 592 { #expect(lift == 0, "there is room") }
        }
    }
    @Test func aLowListOfLayoutsShowsThatMoreFollow() {
        #expect(LayoutsTab.side(in: 202, tall: 1, usual: 104, line: 14) == 104, "the second row is in sight anyway")
        #expect(LayoutsTab.side(in: 600, tall: 1, usual: 130, line: 17.5) == 130)
        let low = LayoutsTab.side(in: 159, tall: 1, usual: 130, line: 17.5)
        #expect(low >= 88 && 159 - low - 42.5 >= 12, "\(low)")
        #expect(LayoutsTab.side(in: 100, tall: 1, usual: 130, line: 17.5) == 130, "too low for that")
    }
    @Test func undoAndRedoLoseTheirNamesBeforeTheTitleLosesItsPages() {
        #expect(TopBar.hasRoomForNames(820, title: 150, named: 160, rest: 500))
        #expect(!TopBar.hasRoomForNames(820, title: 170, named: 160, rest: 500))
    }

    @Test func thereIsOnePanelAtATime() async {
        let desk = await Desk(), stage = desk.stage, tools = desk.tools
        tools.show(.photos); stage.desk.toggle()
        #expect(tools.open == nil && stage.desk.panel == .problems)
        tools.show(.colours)
        #expect(tools.open == .colours && stage.desk.panel == nil)
        tools.show(nil); stage.desk.toggle(); stage.shelf.toggle()
        #expect(stage.shelf.isOpen && stage.desk.panel == nil)
        stage.desk.toggle()
        #expect(!stage.shelf.isOpen && stage.desk.panel == .problems)
        stage.intro.open()
        #expect(stage.intro.scene == .first && stage.desk.panel == nil)
    }

    /// SwiftUI once left out a panel that came back while it was leaving, and once left one standing that was closed while it was coming.
    @Test func aPanelThatOpensAgainIsANewOne() async {
        let desk = await Desk(), stage = desk.stage, list = stage.desk, shelf = stage.shelf
        list.toggle(); let first = list.door.openings
        list.toggleSizes()
        #expect(list.panel == .sizes && list.door.openings == first, "another part of the same panel")
        list.close(); list.toggle()
        #expect(list.panel == .problems && list.door.openings == first + 1)
        shelf.toggle(); let second = shelf.door.openings
        shelf.close(); shelf.toggle()
        #expect(shelf.isOpen && shelf.door.openings == second + 1)
        // A while after it was closed the window gets a new shelf, and not before.
        shelf.close(); let sweeps = shelf.sweeps
        for _ in 0..<1000 where shelf.sweeps == sweeps { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(!shelf.isOpen && shelf.sweeps == sweeps + 1)
    }

    /// Coming in while the old one was still on its way out, the print panel now and then stayed out of the window.
    @Test(.timeLimit(.minutes(5))) func thePrintPanelComesBackOnceTheOldOneHasLeft() async {
        let desk = await Desk(), list = desk.stage.desk
        list.toggle(); let first = list.door.openings; list.door.came(first)
        list.close(); list.toggle()
        #expect(list.panel == .problems && list.door.shown == nil, "open, and waiting")
        list.close()
        #expect(list.panel == nil && list.door.shown == nil)
        list.toggle(); list.door.left(first)
        for _ in 0..<1000 where list.door.shown == nil { try? await Task.sleep(for: .milliseconds(10)) }
        let second = list.door.openings
        #expect(list.door.shown == .problems && second == first + 1)
        // Word of the old one that comes late is not about the new one.
        list.door.came(second); list.door.left(first)
        list.close(); list.toggle()
        #expect(list.door.shown == nil)
        desk.stage.desk.close()  // the desk has to last until here
    }

    @Test func commandDeleteInAFieldLeavesThePage() async {
        let desk = await Desk(), stage = desk.stage, tools = desk.tools, menu = ToolCommands(model: desk.model, stage: stage)
        #expect(menu.canRemovePage(tools), "the page is selected")
        stage.desk.toggle()
        #expect(!menu.canRemovePage(tools), "it may be typed into the sizes")
        stage.desk.close(); stage.shelf.open()
        #expect(!menu.canRemovePage(tools), "and into the name of a new book")
        stage.shelf.close(); tools.type(.title(desk.left))
        #expect(!menu.canRemovePage(tools))
        tools.endTyping()
        #expect(menu.canRemovePage(tools))
        tools.browser.isTyped = true
        #expect(!menu.canRemovePage(tools), "and into the search over the albums")
        tools.browser.isTyped = false
        #expect(menu.canRemovePage(tools))
    }

    @Test func onlyEscapeThrowsACropAway() async {
        let desk = await Desk(), tools = desk.tools
        func zoom() -> Double? { desk.model.year.page(desk.left)?.placed.first { $0.id == "p2" }?.focus?.zoom }
        tools.show(.layouts); desk.settle()
        desk.stage.select(desk.spot("p2").id, page: desk.left)
        tools.zoomCrop(to: 2); desk.stage.back()
        #expect(tools.open == nil && tools.cropping == nil && zoom() == 2)
        desk.settle()
        tools.zoomCrop(to: 3); key(desk, "\u{1b}", 53)
        #expect(tools.cropping == nil && zoom() == 2)
        tools.zoomCrop(to: 3); tools.keep(.layout(LayoutTemplate.all(for: 4)[2]))
        #expect(tools.cropping == nil && zoom() == 3, "another layout ends the crop before the frame changes")
    }
}

@Suite(.serialized) @MainActor struct FamiliarFromPhotos {
    private func key(_ desk: Desk, _ text: String, _ code: UInt16 = 0, _ flags: NSEvent.ModifierFlags = []) {
        desk.stage.view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
        desk.settle(); desk.tools.follow()
    }
    private let right = String(UnicodeScalar(NSRightArrowFunctionKey)!)

    @Test func spaceShowsThePhotoAsLargeAsTheWindowAndPutsItBack() async {
        let desk = await Desk(), before = desk.model.year, place = desk.spot("p1").place
        desk.stage.select(desk.spot("p1").id, page: desk.left)
        key(desk, " ")
        let large = desk.stage.camera.toScreen(desk.spot("p1").place.rect, desk.stage.size)
        #expect(large.width > 500 && CGRect(origin: .zero, size: desk.stage.size).contains(large) && abs(large.width / large.height - desk.spot("p1").photo.aspect) < 0.01)
        key(desk, right)
        #expect(desk.tools.closer == desk.spot("p2").id && desk.spot("p1").place == place)
        key(desk, "\u{1b}", 53)
        #expect(desk.tools.closer == nil && desk.stage.focused.isClose && desk.model.year == before)
    }
    @Test func arrowsGoFromPhotoToPhotoAcrossBothPages() async {
        let desk = await Desk()
        desk.stage.select(desk.spot("p3").id, page: desk.left)
        key(desk, right)
        #expect(desk.stage.focused.photo == desk.spot("p4").id && desk.stage.focused.page == desk.right)
        key(desk, "c")
        #expect(desk.tools.cropping?.photo == desk.spot("p4").id)
    }
    @Test func theMenuKnowsWhatIsUnderTheHand() async {
        let desk = await Desk()
        let photo = desk.tools.menu(for: .photo(desk.spot("p1")))!
        #expect(photo.items.map(\.title) == ["Replace…", "Choose Visible Part", "Add Caption", "Add Note on Photo", "Lay across Both Pages", "Put Photo on Cover", "Look Closer", "", "Take off the Page"])
        #expect(desk.stage.focused.photo == desk.spot("p1").id)
        photo.performActionForItem(at: photo.items.firstIndex { $0.title == "Take off the Page" }!); desk.settle()
        #expect(desk.model.year.page(of: "p1") == nil && desk.model.canUndo)
        let page = desk.tools.menu(for: .page(desk.stage.page(desk.left)!))!
        #expect(page.items.first?.title == "Edit Title" && page.items.last?.title == "Remove Page")
        desk.stage.fly(to: .all); desk.settle()
        #expect(desk.tools.menu(for: .page(desk.stage.page(desk.left)!))!.items.map(\.title) == ["Open These Pages"])
    }
    @Test func aMonthWithoutPagesTakesAPhotoFromAPage() async {
        let desk = await Desk(), others = (0..<4).map { Photo(id: "m\($0)", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_740_000_000 + Double($0))) }
        desk.model.edit { year in var march = MonthBook(year: year.year, month: 3); march.aside = others; year.put(march); return [] }
        desk.stage.fly(to: .all); desk.stage.refresh(); desk.settle()
        let from = desk.spot("p1"), pile = desk.stage.rect(of: .loose(3))!.middle
        desk.stage.pickUp(from, at: desk.stage.rect(of: .photo(from.id))!.middle)
        desk.stage.moveDrag(to: pile); desk.settle()
        #expect(desk.stage.drag?.goal == .loose(3))
        desk.stage.drop(); desk.settle()
        #expect(desk.model.year.month(3)!.aside.contains { $0.id == "p1" } && desk.model.year.page(of: "p1") == nil && desk.model.year.month(7)!.aside.isEmpty)
        desk.model.undo(); #expect(desk.model.year.page(of: "p1") != nil)
    }
    @Test func theMenuTakesOffThePhotoItWasOpenedOn() async {
        let desk = await Desk(), photo = desk.model.year.page(desk.right)!.placed[0].photo
        desk.model.edit { $0.cover.back = Cover.Picture(photo); return [] }
        desk.stage.refresh(); desk.stage.fly(to: .spread(desk.stage.page(desk.tools.coverID)!.spread)); desk.settle()
        desk.tools.openCover(true); desk.settle()
        let back = desk.stage.scene.photos.first { if case .cover(.back) = $0.home { true } else { false } }!
        let menu = desk.tools.menu(for: .photo(back))!
        menu.performActionForItem(at: menu.items.firstIndex { $0.title == "Take off the Cover" }!)
        #expect(desk.model.year.cover.back == nil && desk.model.year.cover.front != nil)
    }

    @Test func theSideBarStaysWithTheChapterWhileAPhotoIsDraggedOut() async {
        let desk = await Desk()
        desk.stage.select(nil, page: desk.left)
        #expect(desk.tools.browser.place == .chapter(7))
        desk.tools.pickUp(desk.model.year.page(desk.right)!.placed[0].photo, at: CGPoint(x: 1000, y: 300))
        #expect(desk.stage.drag != nil && desk.tools.browser.place == .chapter(7))
    }

    @Test func aPhotoFromTheSideBarDoesNotPushTheCanvas() {
        let size = CGSize(width: 900, height: 700)
        #expect(Drag.push(at: CGPoint(x: 1000, y: 690), size, .canvas) == nil && Drag.push(at: CGPoint(x: 890, y: 350), size, .canvas) != nil)
    }

    @Test func aPhotoHeldStillAtTheEdgeGoesToWhatLiesUnderItWhenItIsLetGo() async {
        let desk = await Desk(), stage = desk.stage
        stage.fly(to: .month(7)); desk.settle()
        func place(_ page: UUID) -> CGRect { stage.camera.toScreen(stage.page(page)!.place.rect, stage.size) }
        desk.tools.pickUp(Photo(id: "x", width: 4000, height: 3000, date: .now), at: CGPoint(x: 700, y: 450))
        // Away from the edges the window stands, however late a frame is.
        let inside = CGPoint(x: place(desk.right).maxX - 3, y: place(desk.right).minY + 3), rested = stage.camera
        stage.moveDrag(to: inside); _ = stage.view.step(0.05)
        #expect(Drag.push(at: inside, stage.size, .canvas) == nil && stage.camera == rested && stage.drag?.goal == .add(desk.right))
        // The right page begins 30 points from the left edge, and the photo is held just inside it: there the window moves along.
        stage.pan(by: CGSize(width: 30 - place(desk.right).minX, height: 0))
        let hand = CGPoint(x: place(desk.right).minX + 3, y: place(desk.right).minY + 3), before = stage.camera
        stage.moveDrag(to: hand)
        #expect(Drag.push(at: hand, stage.size, .canvas) != nil && stage.drag?.goal == .add(desk.right))
        // One late frame, and the photo is let go of in the same: the page went on under the hand, and the left one is there now.
        _ = stage.view.step(0.05)
        #expect(stage.camera.x < before.x && place(desk.right).minX > hand.x && place(desk.left).contains(hand))
        #expect(stage.drag?.goal == .add(desk.left), "the goal is what lies under the hand now, not what did when it stopped")
        stage.drop(); desk.settle()
        #expect(desk.model.year.page(of: "x")?.id == desk.left)
    }
}

@MainActor @Suite struct HowManyOnThePage {
    @Test func aNumberIsTriedOnThenKeptInOneStep() async {
        let desk = await Desk(), before = desk.model.year
        desk.tools.hover(.count(2), true)
        #expect(desk.model.year == before && desk.tools.tried == .count(2))
        desk.tools.keep(.count(2))
        #expect(desk.model.year.page(desk.left)!.placed.count == 2 && desk.model.loose[7]?.count == 2 && desk.tools.isChosen(.count(2)))
        #expect(desk.tools.free.count == 2)
        desk.tools.hover(.count(4), true); desk.tools.hover(.count(4), false)
        desk.tools.keep(.count(4))
        #expect(desk.model.year.page(desk.left)!.placed.count == 4 && desk.model.loose[7] == nil, "they come back from the tray")
        desk.model.undo(); desk.model.undo()
        #expect(desk.model.year == before)
    }

    /// What a number shows is what a click makes of the page: photos that would leave are gone, photos that would join are there.
    @Test(arguments: ViewKind.allCases) func whileANumberIsTriedThePageHasThatMany(kind: ViewKind) async {
        let desk = await Desk(), left = desk.left
        desk.stage.show(kind); desk.settle(); desk.stage.select(nil, page: left)
        func here() -> [PhotoSpot] { desk.stage.scene.photos.filter { $0.home == .page(left) && $0.place.opacity > 0.5 } }
        func areOnThePage() -> Bool { let page = desk.stage.page(left)!.place.rect.insetBy(dx: -1, dy: -1); return here().allSatisfy { page.contains($0.place.rect) } }
        desk.tools.hover(.count(2), true); desk.settle()
        #expect(here().count == 2 && areOnThePage())
        desk.tools.hover(.count(2), false); desk.settle()
        #expect(here().count == 4)

        desk.tools.keep(.count(2)); desk.settle()
        let loose = Set(desk.model.loose[7]!.map(\.id))
        desk.tools.hover(.count(4), true); desk.settle()
        #expect(here().count == 4 && areOnThePage() && loose.isSubset(of: here().map(\.photo.id)))
        #expect(Set(desk.stage.scene.photos.map(\.id)).count == desk.stage.scene.photos.count, "none is there twice")
        desk.tools.hover(.count(4), false); desk.settle()
        #expect(here().count == 2)
    }

    /// Each number is one step of its own, also right after other steps on the same page.
    @Test func everyNumberIsAStep() async {
        let desk = await Desk(), before = desk.model.year
        var states = [before]
        for choice in [Choice.layout(LayoutTemplate.all(for: 4)[3]), .count(2), .count(4)] {
            desk.tools.keep(choice)
            for _ in 0..<200 where desk.model.isArranging { try? await Task.sleep(for: .milliseconds(10)) }
            #expect(!desk.model.isArranging)
            states.append(desk.model.year)
        }
        for state in states.dropLast().reversed() { desk.model.undo(); #expect(desk.model.year.isLike(state)) }
        #expect(desk.model.year == before)
    }
}

@MainActor @Suite struct TheCanvasCamera {
    @Test func zoomingOutWithTheKeysStaysOut() async {
        let desk = await Desk(isCalm: true), before = desk.stage.camera.zoom
        desk.stage.zoomStep(-0.5); desk.settle()
        #expect(desk.stage.camera.zoom < before * 0.8)
    }

    @Test func itLeavesPagesThatAnUndoTookAway() async {
        let desk = await Desk(isCalm: true), before = desk.model.year, open = desk.stage.focused.spread
        desk.stage.select(nil, page: desk.right)
        desk.tools.addPage(); desk.settle()
        #expect(desk.stage.focused.spread != open && desk.stage.focused.isClose)
        desk.model.undo(); desk.stage.refresh(); desk.settle()
        #expect(desk.model.year.months == before.months)
        #expect(desk.stage.focused.spread == open && desk.stage.focused.isClose)
    }

    @Test func anUndoOnTheWayToANewPageTurnsBack() async {
        let desk = await Desk(), open = desk.stage.focused.spread
        desk.stage.select(nil, page: desk.right)
        desk.tools.addPage(); desk.stage.refresh()
        for _ in 0..<5 { desk.stage.view.step(1 / 60) }
        #expect(desk.stage.isFlying)
        desk.model.undo(); desk.stage.refresh(); desk.settle()
        #expect(desk.stage.focused.spread == open && desk.stage.focused.isClose)
    }
}

extension HowManyOnThePage {
    /// The tray gets smaller below the open pages, and everything in the year makes room.
    @Test func theOpenPagesStayWhereTheyAre() async {
        let desk = await Desk()
        for count in [2, 1, 4, 3] {
            desk.tools.keep(.count(count)); desk.settle()
            let page = desk.stage.scene.pages.first { $0.id == desk.left }!, at = desk.stage.camera.toScreen(page.place.rect, desk.stage.size)
            #expect(CGRect(origin: .zero, size: desk.stage.size).contains(at.middle), "\(count): \(at)")
        }
    }
}

@MainActor @Suite struct PageNumbersOnTheStage {
    @Test func oneSwitchShowsThemOnBothPagesAndUndoTakesThemAway() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year
        func words(_ id: UUID) -> [String] { desk.stage.page(id)?.words.compactMap { if case .text(let string, _, _, _, _) = $0 { string } else { nil } } ?? [] }
        #expect(words(desk.left) == ["Lake"] && words(desk.right).isEmpty && tools.canHavePageNumbers && !tools.hasPageNumbers)
        tools.hasPageNumbers = true; desk.settle()
        #expect(words(desk.left) == ["Lake", "1"] && words(desk.right) == ["2"])
        #expect(desk.model.year.months == before.months, "no photo has moved")
        tools.hover(.look(.night), true); desk.settle()
        #expect(words(desk.left) == ["Lake", "1"], "also on a page that is only tried on")
        tools.hover(.look(.night), false)
        desk.model.undo(); desk.stage.refresh(); desk.settle()
        #expect(desk.model.year == before && !tools.hasPageNumbers && words(desk.left) == ["Lake"])
    }
}

/// Counts how many small pictures are asked for at the same time.
private actor Loads {
    private(set) var now = 0, most = 0, asked: [String] = []
    func begin(_ id: String) { now += 1; most = max(most, now); asked.append(id) }
    func end() { now -= 1 }
}
private final class SlowLibrary: PhotoLibrary {
    let loads = Loads()
    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [] }
    func photos(in album: String?) async -> [Photo] { [] }
    func photos(from: Date, to: Date) async -> [Photo] { [] }
    func years() async -> [Int] { [] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? {
        await loads.begin(id)
        try? await Task.sleep(for: .milliseconds(2))
        await loads.end()
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        return context?.makeImage()
    }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

@MainActor @Suite struct PhotosInTheSideBar {
    @Test func aFewAreLoadedAtOnceAndWhatWasScrolledPastIsLeftOut() async throws {
        let library = SlowLibrary(), folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = BookModel(library: library, store: BookStore(folder: folder), layouter: TreeLayouter())
        let stage = Stage(model: model), tools = Tools(model: model, stage: stage)
        let photos = (0..<300).map { Photo(id: "p\($0)", width: 400, height: 300, date: .now) }
        for photo in photos { _ = tools.thumb(photo) }
        for _ in 0..<1000 {
            if tools.thumb(photos[299]) != nil, tools.thumb(photos[250]) != nil { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(tools.thumb(photos[299]) != nil && tools.thumb(photos[250]) != nil, "the last ones are what is in sight")
        let most = await library.loads.most, asked = await library.loads.asked
        #expect(most <= 6 && asked.count < 80 && !asked.contains("p100"))
        #expect(asked.firstIndex(of: "p299")! < asked.firstIndex(of: "p250")!, "the newest first")
    }

    @Test func thePageOnAPhotoIsThePrintedOne() async throws {
        let desk = await Desk()
        #expect(desk.model.year.pageNumbersOfPhotos["p0"] == desk.model.year.spreads.first { $0.month == 7 }!.leftNumber)
        // This printer binds an empty page at the start.
        let product = try #require(PrintProduct.all.first { $0.emptyPages > 0 })
        desk.model.edit { $0.setPageNumbers(true); return $0.choose(product) }
        let year = desk.model.year, spread = year.spreads.first { $0.month == 7 }!
        #expect(year.firstNumber == 2)
        #expect(year.pageNumbersOfPhotos["p0"] == spread.leftNumber && year.pageNumbersOfPhotos["p5"] == spread.rightNumber)
    }

    @Test func aPageWithoutABorderSaysWhyPaperIsLeft() async throws {
        var page = Page(photos: [Photo(id: "a", width: 4000, height: 3000, date: .now)]), square = Page(photos: [Photo(id: "b", width: 3000, height: 3000, date: .now)])
        page.border = .none; square.border = .none
        page = try await page.laidOut(by: TreeLayouter()); square = try await square.laidOut(by: TreeLayouter())
        #expect(page.leavesPaperFree && !square.leavesPaperFree, "a square photo fills a square page")
        page.template = LayoutTemplate.all(for: 1)[0].id; page.fitAtOnce()
        #expect(!page.leavesPaperFree, "a chosen layout is left alone")
    }

    @Test func layoutsAreToldApartByWords() {
        #expect(LayoutTemplate.all(for: 1)[0].words == "Largest photo fills the page")
        #expect(LayoutTemplate.all(for: 1).contains { $0.words == "Largest photo at the left" } && LayoutTemplate.all(for: 1).contains { $0.words == "Largest photo at the right" })
        #expect(LayoutTemplate.all(for: 4).contains { $0.words == "All about the same size" })
    }
}

@MainActor @Suite struct TypingOnThePage {
    /// Before a change of the text, as macOS asks it.
    private func change(_ desk: Desk, _ at: Int, _ length: Int, _ new: String) {
        _ = desk.tools.hands.textView(NSTextView(), shouldChangeTextIn: NSRange(location: at, length: length), replacementString: new)
    }

    @Test func whatWasPastedIsTakenBackAlone() async {
        let desk = await Desk(), tools = desk.tools, title = Field.title(desk.left), before = desk.model.year
        tools.type(title); desk.settle()
        change(desk, 4, 0, "s"); tools.typed("Lakes")
        change(desk, 5, 0, "!"); tools.typed("Lakes!")
        change(desk, 6, 0, " and much more"); tools.typed("Lakes! and much more")
        desk.model.undo()
        #expect(desk.model.year.page(desk.left)?.title == "Lakes!")
        desk.model.undo()
        #expect(desk.model.year == before, "the letters before it were one step")
    }
    @Test func aStepIsWhatWasDoneInOneGo() {
        var strokes = Strokes()
        func at(_ place: Int, _ length: Int, _ new: String, _ time: Double) -> Bool { strokes.isNewStep(NSRange(location: place, length: length), with: new, at: time) }
        #expect(at(0, 12, "L", 0), "all of it was marked")
        #expect(!at(1, 0, "a", 0.2) && !at(2, 0, "k", 0.4))
        #expect(at(2, 1, "", 0.6) && !at(1, 1, "", 0.8), "taking letters away is another step")
        #expect(at(1, 0, "a", 1) && !at(2, 0, "k", 1.2))
        #expect(at(0, 0, "T", 1.4), "somewhere else")
        #expect(!at(1, 0, "o", 1.6) && at(2, 0, "p", 5), "after a pause")
        #expect(at(3, 0, "pasted", 5.1) && at(9, 0, "x", 5.2))
    }

    @Test func theSpineOfAnOwnBookGoesAlongWithItsTitle() async {
        let chapters = (1...12).map { OwnBook.Chapter(name: "Day \($0)", album: nil) }
        let own = OwnBook(number: 20_000, name: "Trip", chapters: chapters)
        var year = YearBook(cover: Cover(year: own.number, name: own.name), own: own)
        #expect(year.spineFollowsTitle)
        let spine = year.cover.spine
        year.setCoverTitle("Our Trip\nto the Alps", spineBefore: spine)
        #expect(year.cover.title == "Our Trip\nto the Alps" && year.cover.spine == "Our Trip to the Alps" && year.spineFollowsTitle)
        year.setCoverTitle("", spineBefore: spine)
        #expect(year.cover.spine == "Trip" && year.spineFollowsTitle, "a front without words leaves the name on the spine")
        year.cover.title = "Alps"
        #expect(!year.spineFollowsTitle, "written by hand it stays")

        let desk = await Desk(), tools = desk.tools
        let calendar = desk.model.year.cover.spine
        desk.stage.fly(to: .spread(desk.model.year.spreads[0].id)); desk.settle()
        tools.type(.coverTitle); tools.typed("Our year"); tools.endTyping()
        #expect(desk.model.year.cover.title == "Our year" && desk.model.year.cover.spine == calendar, "the year is a good spine")
    }

    @Test func theSideBarStaysWithTheCaptionTypedLast() async {
        let desk = await Desk(), tools = desk.tools, third = Field.caption(desk.left, desk.model.year.page(desk.left)!.placed[2].id)
        tools.show(.text); tools.choose(.captions)
        #expect(tools.field == .caption(desk.left, desk.model.year.page(desk.left)!.placed[0].id))
        tools.type(third); tools.typed("Lunch"); tools.endTyping()
        #expect(tools.field == third)
        desk.stage.select(nil, page: desk.right)
        #expect(tools.field == .caption(desk.right, desk.model.year.page(desk.right)!.placed[0].id))
        desk.stage.select(desk.spot("p5").id, page: desk.right)
        #expect(tools.field == .caption(desk.right, "p5"))
    }
    @Test func tabGoesToTheNextTextOfItsKind() async {
        let desk = await Desk(), tools = desk.tools, page = desk.model.year.page(desk.left)!, captions = page.placed.map { Field.caption(page.id, $0.id) }
        #expect(tools.field(beside: captions[0], 1) == captions[1] && tools.field(beside: captions[1], -1) == captions[0])
        #expect(tools.field(beside: captions[3], 1) == nil && tools.field(beside: captions[0], -1) == nil)
        #expect(tools.field(beside: .title(page.id), 1) == .text(page.id) && tools.field(beside: .text(page.id), 1) == nil)
        tools.type(captions[0]); tools.typed("Lunch")
        #expect(tools.hands.textView(NSTextView(), doCommandBy: #selector(NSResponder.insertTab(_:))) && tools.typing == captions[1])
        _ = tools.hands.textView(NSTextView(), doCommandBy: #selector(NSResponder.insertBacktab(_:)))
        #expect(tools.typing == captions[0] && tools.string(captions[0]) == "Lunch")
        _ = tools.hands.textView(NSTextView(), doCommandBy: #selector(NSResponder.insertBacktab(_:)))
        #expect(tools.typing == nil, "before the first one the typing ends")
    }
    @Test func aTitleThatIsTooLongSaysSo() async {
        let desk = await Desk(), tools = desk.tools, title = Field.title(desk.left)
        #expect(!tools.isCut(title))
        tools.type(title); tools.typed(String(repeating: "Mountains and lakes ", count: 120))
        #expect(tools.isCut(title))
    }
    @Test func aShortTextHasOneLine() {
        #expect(" Lake \n\n by\tnight\n".onOneLine == "Lake by night" && "Lake".onOneLine == "Lake" && "\n".onOneLine.isEmpty)
    }
    @Test func theSampleOfAFontHasWholeWords() {
        #expect("Zermatt · 3.–7. Juli".sample == "Zermatt" && "Lake".sample == "Lake" && " \n".sample == nil && "".sample == nil)
        #expect("A long way up, and a longer way down".sample == "A long way" && "Lunch, then home again".sample == "Lunch, then")
    }

    @Test func aSizeIsForTitlesOfTheSameKind() async {
        let desk = await Desk(), tools = desk.tools, left = desk.left, right = desk.right
        desk.model.edit { year in var page = year.page(left)!; page.style = .month; year.put(page); return [] }
        desk.stage.select(nil, page: right)
        tools.scope = .book
        tools.resize(.title(right), to: 20); tools.endResizing()
        #expect(desk.model.year.page(right)?.titlePoints == 20 && desk.model.year.page(left)?.titleStyle == nil)
        tools.keep(.text(.title(right), .colour(.red)))
        #expect(desk.model.year.page(left)?.titleStyle == TextStyle(colour: .red), "a colour is for all of them")
    }
    @Test func theWholeBookChosenByTheLooksIsOnlyForThem() async {
        let desk = await Desk(), tools = desk.tools
        desk.stage.fly(to: .all); desk.settle()
        tools.showLooks(); desk.settle()
        #expect(tools.scope == .book)
        tools.show(.text)
        #expect(tools.scope == .page)
        tools.scope = .book; tools.show(.layouts)
        #expect(tools.scope == .book, "chosen by hand it stays")

        tools.scope = .page; tools.show(nil); desk.stage.fly(to: .all); desk.settle()
        tools.showLooks(); desk.settle()
        #expect(tools.scope == .book)
        tools.type(.title(desk.left))
        #expect(tools.open == .text && tools.scope == .page, "a click on a title leaves the looks as well")
    }
    @Test func theSideBarSaysWhatIsPrinted() async {
        let desk = await Desk(), tools = desk.tools
        #expect(tools.drawnPoints(of: .text(desk.left)) == 11)
        let spine = tools.sizes(of: .spine)
        #expect(spine.contains(tools.drawnPoints(of: .spine)) && spine.upperBound < tools.points(of: .spine), "a thin spine has no room for the size that is wished")
        desk.model.edit { $0.choose(.saal19); return [] }
        let scale = desk.model.year.cover.format.scale
        #expect(tools.printedPoints(of: .text(desk.left)) == (11 * scale).formatted(.number.precision(.fractionLength(0...1))) && scale < 0.8)
        #expect(tools.sizes(of: .text(desk.left)) == 8...30)
    }
}

@MainActor @Suite struct NotesFromPageToPage {
    private func desk(_ note: Note) async -> (Desk, Field) {
        let desk = await Desk(), left = desk.left
        desk.model.edit { year in var page = year.page(left)!; page.put(note); year.put(page); return [] }
        desk.stage.refresh(); desk.settle(); desk.tools.follow()
        return (desk, .note(left, note.id))
    }
    private func screen(_ desk: Desk, _ p: Note.Point, _ page: UUID) -> CGPoint { desk.tools.onScreen(Slot(x: p.x, y: p.y, width: 0, height: 0), on: desk.stage.page(page)!).origin }

    @Test func whiteWordsCanBeReadOnPaper() async {
        let (desk, field) = await desk(Note(.plain, "Lunch", x: 60, y: 60, style: TextStyle(size: 20, colour: .white))), tools = desk.tools
        tools.keep(.noteKind(field, .bubble))
        #expect(tools.note(field)?.kind == .bubble && tools.note(field)?.style == TextStyle(size: 20))
        let (other, red) = await self.desk(Note(.plain, "Lunch", x: 60, y: 60, style: TextStyle(colour: .red)))
        other.tools.keep(.noteKind(red, .paper))
        #expect(other.tools.note(red)?.style?.colour == .red)
    }
    @Test func aNoteIsCarriedOverTheFoldInOneStep() async {
        let (desk, field) = await desk(Note(.bubble, "Lunch", x: 60, y: 60)), tools = desk.tools, left = desk.left, right = desk.right, before = desk.model.year
        let id = before.page(left)!.notes![0].id, from = screen(desk, tools.drawn(field)!.note.middle, left), to = screen(desk, .init(x: 100, y: 80), right)
        tools.select(note: field); tools.grasp(field, .paper, at: from); tools.moveNote(to: to); desk.settle()
        #expect(desk.model.year == before && desk.stage.page(left)!.notes.isEmpty && desk.stage.page(right)!.notes.count == 1, "it lies on one page only")
        let middle = tools.drawn(tools.note)!.note.middle
        #expect(abs(middle.x - 100) < 3 && abs(middle.y - 80) < 3, "and still under the hand")
        tools.letGo(); desk.settle()
        #expect(desk.model.year.page(left)!.notes == nil && desk.model.year.page(right)!.notes?.map(\.id) == [id] && tools.note == .note(right, id))
        desk.model.undo()
        #expect(desk.model.year == before, "one step")
    }
    @Test func escapePutsACarriedNoteBack() async {
        let (desk, field) = await desk(Note(.paper, "Lunch", x: 60, y: 60)), tools = desk.tools, before = desk.model.year
        tools.select(note: field); tools.grasp(field, .paper, at: screen(desk, tools.drawn(field)!.note.middle, desk.left))
        tools.moveNote(to: screen(desk, .init(x: 100, y: 80), desk.right)); tools.letGo(keep: false); desk.settle()
        #expect(desk.model.year == before && tools.note == field && tools.held == nil && desk.stage.page(desk.left)!.notes.count == 1)
    }
    @Test func theMenuMovesANoteToo() async {
        let (desk, field) = await desk(Note(.paper, "Lunch", x: 60, y: 60)), tools = desk.tools, before = desk.model.year
        #expect(!tools.canMoveNote(toPage: 1))
        tools.select(note: field)
        #expect(tools.canMoveNote(toPage: 1))
        tools.moveNote(toPage: 1); desk.settle()
        #expect(desk.model.year.page(desk.left)!.notes == nil && desk.model.year.page(desk.right)!.notes == before.page(desk.left)!.notes)
        desk.model.undo(); #expect(desk.model.year == before)
    }
    @Test func aCopiedNoteIsPastedOnAnotherPage() async {
        let (desk, field) = await desk(Note(.bubble, "Cheese!", x: 60, y: 60)), tools = desk.tools, old = desk.model.year.page(desk.left)!.notes![0]
        #expect(!tools.canCopyNote && !tools.canPasteNote)
        tools.select(note: field); tools.copyNote()
        tools.select(note: nil); desk.stage.select(nil, page: desk.right); tools.pasteNote()
        let new = desk.model.year.page(desk.right)!.notes ?? []
        #expect(new.count == 1 && new[0].id != old.id && new[0].text == "Cheese!" && new[0].kind == .bubble && new[0].x == old.x && tools.note == .note(desk.right, new[0].id))
        tools.pasteNote()
        #expect(desk.model.year.page(desk.right)!.notes?.count == 2 && desk.model.year.page(desk.right)!.notes![1].x != old.x, "beside the first one")
        tools.cutNote()
        #expect(desk.model.year.page(desk.right)!.notes?.count == 1 && tools.canPasteNote)
    }
}
