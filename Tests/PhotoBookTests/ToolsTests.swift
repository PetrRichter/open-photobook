import BookCore
import CoreGraphics
import Foundation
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
}

/// The tools over a July of two pages, close to its spread, without a window.
@MainActor private final class Desk {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), model: BookModel, stage: Stage, tools: Tools
    init() async {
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

    @Test func leavingOneChoiceForTheNextKeepsTheNext() async {
        let desk = await Desk(), all = LayoutTemplate.all(for: 4)
        desk.tools.hover(.layout(all[1]), true)
        desk.tools.hover(.layout(all[2]), true)
        desk.tools.hover(.layout(all[1]), false)  // SwiftUI may report the leaving late
        #expect(desk.tools.tried == .layout(all[2]))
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
        desk.stage.fly(to: .spread(desk.model.year.spreads.last!.id)); desk.settle(); desk.tools.follow(); desk.settle()
        #expect(!desk.tools.isCoverOpen && desk.stage.page(Tools.backID) == nil)
    }
}

@MainActor @Suite struct FromTheTopAndTheKeyboard {
    @Test func looksOpenOnThePageUnderTheEye() async {
        let desk = await Desk()
        desk.stage.select(nil, page: desk.right)
        desk.tools.showLooks()
        #expect(desk.tools.tab == .look && desk.tools.scope == .page && desk.stage.focused.page == desk.right)
        desk.tools.showLooks()
        #expect(desk.stage.focused.page == nil, "and close again")
        desk.stage.fly(to: .all); desk.settle()
        desk.tools.showLooks(); desk.settle()
        #expect(desk.tools.scope == .book && desk.stage.focused.isClose && desk.tools.page != nil)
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
}
