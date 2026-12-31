import AppKit
import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// 2025 with photos in March, July and August.
private final class YearLibrary: PhotoLibrary {
    static func photos(_ month: Int, _ count: Int) -> [Photo] {
        let first = bookCalendar.date(from: DateComponents(year: 2025, month: month, day: 10))!
        return (0..<count).map { i in
            let isTall = i % 3 == 0
            return Photo(id: "\(month)-\(i)", width: isTall ? 3000 : 4000, height: isTall ? 4000 : 3000, date: first.addingTimeInterval(Double(i) * 3600))
        }
    }
    let all = YearLibrary.photos(3, 6) + YearLibrary.photos(7, 18) + YearLibrary.photos(8, 24)
    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [] }
    func photos(in album: String?) async -> [Photo] { all }
    func photos(from: Date, to: Date) async -> [Photo] { all.filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] { [2025] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

/// Pages only for July: three double pages, and one photo in the tray. Without a window.
@MainActor private final class Desk {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), model: BookModel, stage: Stage, tools: Tools
    var live: LivePlacement { stage.placement(for: .live) as! LivePlacement }

    init(isCalm: Bool = true, hasPages: Bool = true, settings: UserDefaults? = nil) async {
        model = BookModel(library: YearLibrary(), store: BookStore(folder: folder), layouter: TreeLayouter())
        await model.start()
        if hasPages {
            var book = MonthBook(year: 2025, month: 7), rest = YearLibrary.photos(7, 18)[...]
            book.pages = [4, 3, 2, 2, 3, 3].map { (count: Int) -> Page in
                var page = Page(photos: Array(rest.prefix(count)))
                rest = rest.dropFirst(count)
                page.template = LayoutTemplate.all(for: count)[0].id
                page.fitAtOnce()
                return page
            }
            book.aside = Array(rest)
            model.edit { $0.put(book) }
        }
        stage = Stage(model: model, settings: settings)
        stage.isCalm = isCalm
        stage.view.setFrameSize(CGSize(width: 1440, height: 900))
        tools = Tools(model: model, stage: stage)
        tools.start()
        stage.refresh()
        settle()
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    var pages: [Page] { model.year.month(7)?.pages ?? [] }
    var spreads: [Spread] { model.year.spreads.filter { $0.month == 7 } }
    func settle() { for _ in 0..<600 { _ = stage.view.step(1 / 60) } }
    /// Shows a view with this double page open.
    func open(_ spread: UUID, in kind: ViewKind) { stage.show(kind); stage.fly(to: .spread(spread)); settle() }
    func loose(_ id: String) -> PhotoSpot? { stage.scene.photos.first { $0.photo.id == id && $0.home.isLoose } }
    /// A click on a photo that is on no page.
    func click(_ id: String) throws { stage.placement.click(.photo(try #require(loose(id))), stage: stage); settle(); stage.refresh(); settle() }
}

@MainActor @Suite(.serialized) struct TwoFingersOnCanvas {
    /// What a trackpad or a mouse wheel sends, without a window. `rolls`: the fingers are gone (`kCGMomentumScrollPhaseContinue`).
    private func scroll(_ desk: Desk, dx: Int32 = 0, dy: Int32 = 0, isWheel: Bool = false, isCommand: Bool = false, rolls: Bool = false) throws {
        let units: CGScrollEventUnit = isWheel ? .line : .pixel
        let made = try #require(CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0))
        made.flags = isCommand ? .maskCommand : []
        if rolls { made.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2) }
        let event = try #require(NSEvent(cgEvent: made))
        desk.stage.placement.scroll(event, at: CGPoint(x: 720, y: 450), stage: desk.stage)
    }

    @Test func theyMoveTheWallEveryWay() async throws {
        let desk = await Desk(), stage = desk.stage
        desk.open(desk.spreads[1].id, in: .canvas)
        let before = stage.camera
        try scroll(desk, dx: 30, dy: 20)
        #expect(stage.camera.zoom == before.zoom)
        let x: Double = (before.x - stage.camera.x) * before.zoom, y: Double = (before.y - stage.camera.y) * before.zoom
        #expect(abs(x - 30) < 0.01 && abs(y - 20) < 0.01)
    }
    @Test func withCommandTheyZoomAndSoDoesAWheel() async throws {
        let desk = await Desk(), stage = desk.stage
        stage.show(.canvas); desk.settle()
        let far = stage.camera.zoom
        try scroll(desk, dy: 100, isCommand: true)
        try scroll(desk, dy: 100, rolls: true)  // Command is let go while it rolls on
        for _ in 0..<20 { _ = stage.view.step(1 / 60) }
        let near = stage.camera.zoom
        #expect(near > far * 1.5)
        try scroll(desk, dy: 2, isWheel: true)
        for _ in 0..<20 { _ = stage.view.step(1 / 60) }
        #expect(stage.camera.zoom > near)
    }
    @Test func theWallDoesNotRunAway() async throws {
        let desk = await Desk(), stage = desk.stage
        stage.show(.canvas); desk.settle()
        let home = stage.camera
        for _ in 0..<40 { try scroll(desk, dy: -50) }
        let far = (stage.camera.y - home.y) * home.zoom
        #expect(far > 40 && far < 800, "it follows less and less: \(far)")
        let there = stage.camera
        for _ in 0..<40 { try scroll(desk, dy: -50, rolls: true) }
        #expect(stage.camera == there, "what rolls on ends there")
        desk.settle()
        #expect(stage.isHome && abs(stage.camera.y - home.y) * home.zoom < 1)
    }
}

@MainActor @Suite(.serialized) struct TheCameraOfAllViews {
    @Test(arguments: [ViewKind.live, .book], [false, true]) func nothingZoomsWhereTheBookFillsItsRoom(kind: ViewKind, isCalm: Bool) async {
        let desk = await Desk(isCalm: isCalm), stage = desk.stage
        desk.open(desk.spreads[0].id, in: kind)
        let wasMoving = stage.isMoving
        for amount in [0.5, -0.5, 0.35] {
            stage.zoomStep(amount); desk.settle()
            #expect(stage.camera.zoom == 1 && stage.isMoving == wasMoving && stage.kind == kind, "\(amount)")
        }
    }

    @Test(arguments: ViewKind.allCases) func theWholeBookIsAllOfIt(kind: ViewKind) async {
        let desk = await Desk(), stage = desk.stage
        desk.open(desk.spreads[2].id, in: kind)
        #expect(stage.hasBack)
        stage.showWhole(); desk.settle()
        #expect(!stage.hasBack && stage.whereabouts.title == desk.model.year.title)
        #expect(kind == .flow ? stage.kind == .flow : stage.kind == .canvas && stage.isHome)
    }

    @Test func theWayBackIsOfferedWhereverThereIsOne() async {
        let desk = await Desk(), stage = desk.stage, cover = desk.model.year.spreads[0].id
        #expect(!stage.hasBack, "the whole year")
        for kind in [ViewKind.flow, .live, .book] {
            desk.open(cover, in: kind)
            #expect(stage.hasBack, "\(kind), at its top")
        }
        stage.back(); desk.settle()
        #expect(stage.kind == .canvas)
    }

    /// Clicks go by the frames of the buttons, and in a flight only their layers move. How a flight ends depends on how many frames it had, so it is flown with many clocks.
    @Test func theButtonsAreWhereTheyAreSeenAfterEveryFlight() async throws {
        let desk = await Desk(isCalm: false, hasPages: false), stage = desk.stage
        func buttons() -> [String: CGRect] {
            var all: [String: CGRect] = [:]
            for (pin, host, _) in stage.view.pins where pin.id.hasPrefix("make ") && !host.isHidden { all[pin.id] = host.frame }
            return all
        }
        /// As the window does it: when nothing moves any more there is no other frame.
        func rest(_ clock: Double) -> Bool {
            for _ in 0..<2000 where !stage.view.step(1 / clock) { return true }
            return false
        }
        stage.fly(to: .all); desk.settle()
        let home = buttons()
        try #require(home.count == 3)
        for i in 0..<20 {
            let clock = 60 + Double(i)
            stage.fly(to: .month(7))
            try #require(rest(clock))
            stage.fly(to: .all)
            try #require(rest(clock))
            let now = buttons()
            let astray = home.keys.filter { id in
                guard let was = home[id], let there = now[id] else { return true }
                return abs(there.minX - was.minX) > 1 || abs(there.minY - was.minY) > 1
            }
            #expect(astray.isEmpty, "\(clock) frames a second: \(astray.sorted())")
        }
    }

    @Test func anotherSizeOfTheWindowDoesNotEndAFlightHalfway() async {
        let desk = await Desk(isCalm: false), stage = desk.stage, goal = desk.spreads[2].id
        stage.fly(to: .spread(goal))
        for i in 0..<20 {
            _ = stage.view.step(1 / 60)
            if i > 5 { stage.view.setFrameSize(CGSize(width: 1440 + 20 * i, height: 900 + 10 * i)) }
        }
        #expect(!stage.isFlying)
        desk.settle()
        let there = stage.placement.camera(for: .spread(goal), stage.year, loose: stage.loose, size: stage.size, from: stage.camera)
        #expect(stage.focused.isClose && stage.focused.spread == goal && abs(stage.camera.zoom / there.zoom - 1) < 0.01)
    }

    /// SwiftUI does not notice the size of a view, and the views kept the form of an earlier window.
    @Test func theWindowSaysThatItHasAnotherSize() async {
        let desk = await Desk(), stage = desk.stage
        stage.view.setFrameSize(CGSize(width: 900, height: 592))
        #expect(stage.windowSize == CGSize(width: 900, height: 592) && stage.roomWidth == 900 - stage.inset)
    }

    @Test func theTitleNamesTheOpenPages() async {
        let desk = await Desk(), stage = desk.stage
        stage.fly(to: .month(7)); desk.settle()
        for kind in [ViewKind.live, .canvas, .book, .flow] {
            if kind == .canvas { stage.show(kind); stage.fly(to: .month(7)); desk.settle(); continue }
            stage.show(kind)
            let open = desk.model.year.spreads.first { $0.id == stage.focused.spread }!
            #expect(stage.whereabouts.detail == "Pages \(open.leftNumber) and \(open.rightNumber)", "\(kind), at once")
            #expect(stage.whereabouts.short == "Pages \(open.leftNumber) and \(open.rightNumber)", "\(kind), where there is little room")
            desk.settle()
        }
    }

    @Test(arguments: [ViewKind.live, .flow]) func aMonthWithoutPagesStaysInSight(kind: ViewKind) async {
        let desk = await Desk(), stage = desk.stage
        stage.fly(to: .month(8)); desk.settle()
        #expect(stage.emptyMonth == 8)
        stage.show(kind); desk.settle()
        #expect(stage.emptyMonth == 8, "\(kind)")
        stage.show(.canvas); desk.settle()
        #expect(stage.emptyMonth == 8, "and back")
    }

    /// Also a short one, in the middle of a long grid.
    @Test func theEyeRestsOnTheMonthThatIsAskedFor() async throws {
        let (year, loose) = try await demoYear(), view = LivePlacement(), size = CGSize(width: 1440, height: 900)
        var more = loose
        more[4] = Array(loose[5]!.prefix(2)); more[5] = Array(loose[5]!.dropFirst(2)); more[9] = YearLibrary.photos(9, 200)
        for month in [3, 4, 5, 7, 9] {
            let camera = view.camera(for: .month(month), year, loose: more, size: size, from: Camera(x: 720, y: 450, zoom: 1))
            let eye = view.frame(size).eye(camera.y - 450), group = view.listing.group(of: eye)
            #expect(group.flatMap { view.listing.groups[$0].month } == month)
        }
    }
    @Test func theGridCanScrollToEveryPhoto() {
        for count in [40, 61, 200] {
            let frame = LiveFrame(size: CGSize(width: 1440, height: 900), share: LiveFrame.normal, count: count)
            let missed = (0..<count).filter { frame.eye(frame.top(toSee: $0)) != $0 }
            #expect(missed.isEmpty, "\(missed) of \(count)")
        }
    }

    @Test func aBookOpensWhereItWasLeft() async throws {
        let name = UUID().uuidString, settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        let desk = await Desk(settings: settings), last = desk.spreads[2].id
        desk.open(last, in: .canvas)
        // The app is started again.
        let again = Stage(model: desk.model, settings: settings)
        again.isCalm = true
        again.view.setFrameSize(CGSize(width: 1440, height: 900)); again.refresh()
        #expect(again.kind == .canvas && again.isHome)
        again.show(.flow)
        #expect(again.focused.spread == last)
        let unknown = Stage(model: desk.model)
        unknown.isCalm = true
        unknown.view.setFrameSize(CGSize(width: 1440, height: 900)); unknown.refresh()
        unknown.show(.flow)
        #expect(unknown.focused.spread == desk.spreads[0].id)
    }
}

@MainActor @Suite(.serialized) struct UndoShowsWhatItChanged {
    @Test(arguments: ViewKind.allCases, [false, true]) func onPagesThatAreNotInSight(kind: ViewKind, isCalm: Bool) async {
        let desk = await Desk(isCalm: isCalm), stage = desk.stage, here = desk.spreads[0].id, there = desk.spreads[2].id
        desk.open(there, in: kind)
        desk.model.drop(desk.pages[4].placed[0].photo, on: .loose(7)); stage.refresh(); desk.settle()
        for step in [desk.model.undo, desk.model.redo] {
            desk.open(here, in: kind)
            step(); desk.settle()
            #expect(stage.focused.spread == there, "\(kind)")
        }
        let goes = stage.goes  // in sight nothing moves
        desk.model.undo(); desk.settle()
        #expect(stage.goes == goes && stage.focused.spread == there)
    }

    @Test func onTheCover() async {
        let desk = await Desk(), stage = desk.stage
        desk.model.edit { $0.cover.title = "Our Year"; return [] }
        desk.open(desk.spreads[1].id, in: .book)
        desk.model.undo(); desk.settle()
        #expect(stage.focused.spread == desk.model.year.spreads[0].id && !stage.focused.isAtBack)
    }

    /// The open page goes from the right side to the left one and back; the camera may not go along with it and stop on the edge of the pages.
    @Test(arguments: [false, true], [false, true]) func theOpenPagesStayInTheMiddle(isCalm: Bool, isQuick: Bool) async {
        let desk = await Desk(isCalm: isCalm), stage = desk.stage, last = desk.spreads[2].id, before = desk.pages.map(\.id)
        desk.open(last, in: .canvas)
        stage.select(nil, page: desk.pages[4].id)
        desk.tools.addPage(); desk.settle(); desk.tools.addPage(); desk.settle()
        #expect(desk.pages.count == 8 && stage.focused.spread != last)
        for _ in 0..<2 { desk.model.undo(); if !isQuick { desk.settle() } }
        desk.settle()
        #expect(desk.pages.map(\.id) == before && stage.focused.isClose && stage.focused.spread == last)
        let there = stage.placement.camera(for: .spread(last), stage.year, loose: stage.loose, size: stage.size, from: stage.camera)
        #expect(abs(stage.camera.x - there.x) * there.zoom < 2 && abs(stage.camera.y - there.y) * there.zoom < 2)
    }

    /// New pages take the place of the tray, whose photos lie elsewhere then: the camera does not run after one of them.
    @Test func aMonthStaysWhereItIsWhenItsTrayMoves() async throws {
        let desk = await Desk(), stage = desk.stage, last = desk.spreads[2].id
        stage.fly(to: .month(7)); desk.settle()
        // Clear of the whole year, which would stay as it is.
        let whole = stage.placement.camera(for: .all, stage.year, loose: stage.loose, size: stage.size, from: stage.camera)
        stage.camera.zoom = max(stage.camera.zoom, whole.zoom * 1.2)
        let photo = try #require(stage.scene.photos.first { $0.home == .loose(7) }), at = stage.camera.toScreen(photo.place.rect, stage.size).middle
        stage.pan(by: CGSize(width: stage.size.width / 2 - at.x, height: stage.size.height / 2 - at.y))
        _ = stage.view.step(1 / 60)
        #expect(!stage.isHome && !stage.focused.isClose)
        let before = try #require(stage.rect(of: .label("month 7")))
        desk.model.edit { year in _ = year.edit(monthOf: last) { $0.addSpread(after: last) }; return [] }
        stage.refresh()
        let after = try #require(stage.rect(of: .label("month 7")))
        #expect(desk.pages.count == 8 && stage.scene.photos.first { $0.id == photo.id }?.place.rect != photo.place.rect)
        #expect(abs(after.minX - before.minX) < 1 && abs(after.maxY - before.maxY) < 1)
    }

    @Test func overTheWholeYearNothingMoves() async {
        let desk = await Desk(), stage = desk.stage
        desk.model.drop(desk.pages[4].placed[0].photo, on: .loose(7)); stage.refresh()
        stage.fly(to: .all); desk.settle()
        desk.model.undo(); desk.settle()
        #expect(stage.isHome && !stage.focused.isClose)
    }
}

@MainActor @Suite(.serialized) struct ClicksInLive {
    @Test func aPhotoGoesToTheSelectedPage() async throws {
        let desk = await Desk(), stage = desk.stage, left = desk.pages[0].id, right = desk.pages[1].id
        desk.open(desk.spreads[0].id, in: .live)
        stage.select(nil, page: left)
        try desk.click("7-17"); try desk.click("8-0")
        #expect(desk.model.year.page(left)?.placed.count == 6 && desk.model.year.page(right)?.placed.count == 3)
        stage.select(nil, page: nil)
        try desk.click("8-1")
        #expect(desk.model.year.page(of: "8-1")?.id == right, "else to the page with fewer")
    }

    @Test func atTheCoverAPhotoStartsThePagesOfItsMonth() async throws {
        let desk = await Desk(hasPages: false), stage = desk.stage, before = desk.model.year
        stage.show(.live); desk.settle()
        #expect(stage.focused.spread == before.spreads[0].id)
        try desk.click("3-0")
        #expect(desk.model.year.month(3)?.pages.map { $0.placed.map(\.id) } == [["3-0"]])
        #expect(desk.model.year.spreads.first { $0.id == stage.focused.spread }?.month == 3, "and they open")
        #expect(desk.model.late[3] == nil && desk.model.year.month(3)?.aside.count == 5, "the others wait in the tray, and do not count as new")
        try desk.click("3-1"); try desk.click("3-2")
        #expect(desk.model.year.month(3)?.pages.map(\.placed.count) == [2, 1])
        for _ in 0..<3 { #expect(desk.model.canUndo); desk.model.undo() }
        #expect(desk.model.year == before, "every click is one step")
    }

    @Test func theCoverKeepsItsPhoto() async throws {
        let desk = await Desk(), cover = desk.model.year.cover
        desk.open(desk.model.year.spreads[0].id, in: .live)
        try desk.click("7-17")
        // Taken last, like those on the last pages, which are equally full.
        #expect(desk.model.year.cover == cover && desk.model.year.page(of: "7-17")?.id == desk.pages[4].id && desk.stage.focused.spread == desk.spreads[2].id)
    }

    @Test func thePageMenuStartsAMonthToo() async {
        let desk = await Desk(hasPages: false), stage = desk.stage, tools = desk.tools
        #expect(!tools.canStartPages, "over the whole year no month is meant")
        stage.fly(to: .month(8)); desk.settle()
        #expect(tools.canStartPages && stage.emptyMonth == 8, "the month at the edge of the wall, not the one beside it")
        tools.addPage(); desk.settle()
        let page = desk.model.year.month(8)?.pages.first?.id
        #expect(page != nil && desk.model.year.month(8)?.pages.count == 1 && stage.focused.page == page && stage.focused.isClose)
        desk.model.undo()
        #expect(desk.model.year.pages.isEmpty)
    }

    /// The first of the two clicks must not take the selection away.
    @Test func aSelectedPhotoStaysSelected() async {
        let desk = await Desk(), stage = desk.stage, id = desk.pages[0].placed[1].id
        desk.open(desk.spreads[0].id, in: .live)
        let spot = stage.scene.photos.first { $0.photo.id == id && $0.home == .page(desk.pages[0].id) }!
        stage.placement.click(.photo(spot), stage: stage); stage.placement.click(.photo(spot), stage: stage)
        #expect(stage.focused.photo == spot.id)
        #expect(desk.tools.click(.photo(spot), at: .zero, count: 2) && desk.tools.cropping?.photo == spot.id)
    }

    @Test func aDoubleTapOnlyLooks() async throws {
        let desk = await Desk(), stage = desk.stage, before = desk.model.year
        desk.open(desk.spreads[0].id, in: .live)
        let spot = try #require(desk.loose("7-17"))
        stage.view.doubleTap(at: stage.camera.toScreen(spot.place.rect, stage.size).middle); desk.settle()
        #expect(desk.tools.closer == spot.id && desk.model.year == before)
        stage.view.doubleTap(at: CGPoint(x: 700, y: 400)); desk.settle()
        #expect(desk.tools.closer == nil && desk.model.year == before)
    }

    @Test(arguments: [false, true]) func theOpenedCoverLeavesThePhotosAlone(hasBar: Bool) async throws {
        let desk = await Desk(), stage = desk.stage, cover = desk.model.year.spreads[0].id
        desk.open(cover, in: .live)
        stage.select(nil, page: cover)
        if hasBar { desk.tools.show(.text) }
        desk.tools.openCover(true); desk.settle()
        let back = try #require(stage.page(Tools.backID)), front = try #require(stage.page(cover))
        #expect(stage.camera.toScreen(back.place.rect, stage.size).minX > desk.live.frame(stage.size).split)
        let right: Double = stage.camera.toScreen(front.place.rect, stage.size).maxX, left: Double = stage.camera.toScreen(back.place.rect, stage.size).minX
        #expect(right < stage.size.width)
        if !hasBar { #expect(abs((left + right) / 2 - desk.live.frame(stage.size).page.maxX) < 2, "one middle with the switch under it") }
    }

    @Test func theSideBarMakesWayForThePhotos() async {
        let desk = await Desk()
        desk.open(desk.spreads[0].id, in: .live)
        #expect(desk.tools.hasRail)
        desk.live.setShare(1, on: desk.stage); desk.settle()
        #expect(desk.live.shown.isSmall && !desk.tools.hasRail && desk.live.shown.share == 1)
        desk.stage.back(); desk.settle()
        #expect(desk.tools.hasRail)
    }

    @Test func aGridWithoutPhotosSaysWhy() async {
        let desk = await Desk(), live = desk.live
        desk.open(desk.spreads[0].id, in: .live)
        #expect(live.shown.empty == nil && live.rect(of: "empty", size: desk.stage.size) == nil)
        live.show(Listing())
        let place = live.rect(of: "empty", size: desk.stage.size) ?? .zero
        #expect(live.shown.empty == .noPhotos && abs(place.width - live.frame(desk.stage.size).split) < 0.001)
    }
}
