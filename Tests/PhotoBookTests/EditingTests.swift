import AppKit
import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// Photos of this year by their dates, without pictures.
private final class Drawer: PhotoLibrary {
    let all: [Photo], year: Int
    init(_ all: [Photo], _ year: Int) { self.all = all; self.year = year }
    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [] }
    func photos(in album: String?) async -> [Photo] { [] }
    func photos(from: Date, to: Date) async -> [Photo] { all.filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] { [year] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

/// A July of four pages with the photos p0 to p8, close to its first double page, and a March of m0 to m2 without pages.
@MainActor private final class Desk {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), model: BookModel, stage: Stage, tools: Tools
    init(isAway: Bool = false) async {
        let year = bookCalendar.component(.year, from: .now)
        func photo(_ name: String, _ month: Int, _ i: Int) -> Photo {
            let day = bookCalendar.date(from: DateComponents(year: year, month: month, day: 5 + i, hour: 12))!
            return Photo(id: "\(name)\(i)", width: 4000, height: 3000, date: day)
        }
        let july: [Photo] = (0..<9).map { photo("p", 7, $0) }, march: [Photo] = (0..<3).map { photo("m", 3, $0) }
        model = BookModel(library: Drawer(isAway ? [] : july + march, year), store: BookStore(folder: folder), layouter: TreeLayouter())
        await model.start()
        var book = MonthBook(year: year, month: 7), rest = july[...]
        book.pages = [4, 3, 1, 1].map { (count: Int) -> Page in
            var page = Page(photos: Array(rest.prefix(count)))
            rest = rest.dropFirst(count)
            page.template = LayoutTemplate.all(for: count)[0].id
            page.fitAtOnce()
            return page
        }
        model.edit { $0.put(book); $0.cover.front = Cover.Picture(july[0]); return [] }
        stage = Stage(model: model)
        stage.isCalm = true
        stage.view.setFrameSize(CGSize(width: 1440, height: 900))
        tools = Tools(model: model, stage: stage)
        tools.start()
        stage.refresh()
        stage.fly(to: .spread(pages[0].id))
        settle()
        stage.select(nil, page: pages[0].id)
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    var pages: [Page] { model.year.month(7)?.pages ?? [] }
    func on(_ page: Int) -> [String] { pages[page].placed.map(\.id) }
    func settle() { for _ in 0..<300 { _ = stage.view.step(1 / 60) } }
    func spot(_ photo: String) -> PhotoSpot { stage.scene.photos.first { spot in if case .cover = spot.home { false } else { spot.photo.id == photo } }! }
    func select(_ photo: String) { let spot = spot(photo); stage.select(spot.id, page: spot.home.page) }
    func open(_ page: Int) { stage.fly(to: .spread(model.year.spreads.first { $0.left?.id == pages[page].id || $0.right?.id == pages[page].id }!.id)); settle(); stage.select(nil, page: pages[page].id) }
    /// A photo from another album.
    func strange(_ id: String) -> Photo { Photo(id: id, width: 4000, height: 3000, date: .now) }
    var said: String? { stage.view.voice.said }
}

@MainActor @Suite(.serialized) struct WhereAPhotoLands {
    @Test func theBackOfTheCoverTakesItsOwnPhoto() async throws {
        let desk = await Desk(), stage = desk.stage, tools = desk.tools, front = desk.model.year.cover.front
        stage.fly(to: .spread(desk.model.year.spreads[0].id)); desk.settle()
        tools.openCover(true); desk.settle()
        func middle(_ page: UUID?) throws -> CGPoint { try #require(page.flatMap { stage.rect(of: .page($0)) }).middle }
        func shown(_ side: Cover.Side) -> String? { stage.scene.photos.first { $0.home == .cover(side) }?.photo.id }

        tools.pickUp(desk.strange("x"), at: CGPoint(x: 1300, y: 300))
        stage.moveDrag(to: try middle(Tools.spineID)); desk.settle()
        #expect(stage.drag?.goal == nil, "the spine takes no photo")
        stage.moveDrag(to: try middle(Tools.backID)); desk.settle()
        #expect(stage.drag?.goal == .cover(.back) && shown(.back) == "x" && shown(.front) == "p0")
        stage.drop(); desk.settle()
        #expect(desk.model.year.cover.back?.photo.id == "x" && desk.model.year.cover.front == front && tools.side == .back)

        tools.pickUp(desk.strange("y"), at: CGPoint(x: 1300, y: 300))
        stage.moveDrag(to: try middle(tools.coverID)); desk.settle()
        #expect(stage.drag?.goal == .cover(.front) && shown(.front) == "y" && shown(.back) == "x", "the photo on the back stays in sight")
        stage.cancelDrag()
    }

    @Test func overTheSideBarNothingUnderItIsMeant() async throws {
        let desk = await Desk(), stage = desk.stage, tools = desk.tools
        tools.show(.photos); desk.settle()
        let before = desk.model.year, page = try #require(stage.rect(of: .page(desk.pages[1].id)))
        stage.pan(by: CGSize(width: stage.size.width + 60 - page.midX, height: 0))  // a page runs on under the bar
        let hidden = CGPoint(x: stage.size.width + 60, y: page.midY), at = stage.camera.toSpace(hidden, stage.size)
        try #require(stage.scene.pages.contains { $0.id == desk.pages[1].id && $0.place.rect.contains(at) })
        func goal(_ point: CGPoint) -> DropTarget? { stage.moveDrag(to: point); return stage.drag?.goal }

        tools.pickUp(desk.strange("x"), at: hidden)
        #expect(goal(hidden) == nil)
        stage.drop(); #expect(desk.model.year == before)
        // One that is in the book is put back too, and stays on its page.
        tools.pickUp(desk.spot("p1").photo, at: hidden)
        #expect(goal(hidden) == nil)
        let points: [CGPoint] = stride(from: 80.0, to: 800, by: 40).flatMap { y in stride(from: 80.0, to: Double(stage.size.width) - 80, by: 40).map { CGPoint(x: $0, y: y) } }
        let isFree = { (point: CGPoint) -> Bool in
            let p = stage.camera.toSpace(point, stage.size)
            return !stage.scene.pages.contains { $0.place.rect.contains(p) } && stage.placement.target(of: stage.drag!, at: p, stage: stage) == nil
        }
        let free = try #require(points.first(where: isFree))
        #expect(goal(free) == nil, "and beside the pages")
        stage.drop(); #expect(desk.model.year == before)
        // Out of the book into the side bar: that takes it off its page.
        stage.pickUp(desk.spot("p1"), at: CGPoint(x: 300, y: 300))
        #expect(goal(hidden) == .loose(7))
        stage.cancelDrag()
    }

    @Test func aLoosePhotoStaysInItsChapterInFlow() async throws {
        let desk = await Desk(), stage = desk.stage, tools = desk.tools, march = try #require(desk.model.offered[3]?.first)
        #expect(tools.pageToJoin(march) == desk.pages[1].id, "in Canvas the open pages are meant, whatever the chapter")
        stage.show(.flow); desk.settle()
        let before = desk.model.year
        #expect(tools.pageToJoin(march) == nil && tools.chapterToMake(for: march) == 3)
        tools.putOnPage(march); #expect(desk.model.year == before)
        let titles = tools.menu(for: .photo(desk.spot("m0")))?.items.map(\.title) ?? []
        #expect(titles.first == "Make Pages for March" && !titles.contains("Put on Page"))
        desk.model.drop(desk.spot("p8").photo, on: .loose(7)); stage.refresh(); desk.settle()
        let join = tools.pageToJoin(desk.spot("p8").photo)
        #expect(desk.pages.contains { $0.id == join })
        stage.show(.canvas); stage.fly(to: .spread(desk.model.year.spreads[0].id)); desk.settle()
        #expect(tools.pageToJoin(march) == nil, "the cover is no page")
    }

    @Test func aPhotoIsFollowedToItsPageAndToTheCover() async {
        let desk = await Desk(), stage = desk.stage, tools = desk.tools
        desk.select("p1")
        tools.movePhoto(to: desk.pages[3].id); desk.settle()
        #expect(desk.on(3).contains("p1") && stage.focused.spread == desk.pages[2].id && stage.focused.photo?.photo == "p1" && stage.focused.page == desk.pages[3].id)
        tools.putOnCover(); desk.settle()
        #expect(desk.model.year.cover.front?.photo.id == "p1" && stage.focused.spread == desk.model.year.spreads[0].id && tools.side == .front && stage.focused.photo?.photo == "p1")
        tools.showOnItsPage(desk.model.year.cover.front!.photo); desk.settle()
        #expect(stage.focused.page == desk.pages[3].id && stage.focused.photo == desk.spot("p1").id)
        tools.go(toPage: 2); desk.settle()
        #expect(stage.focused.page == desk.pages[1].id && stage.focused.isClose)
        tools.go(toPage: 900); desk.settle()
        #expect(stage.focused.page == desk.pages[3].id, "the last one there is")
    }
}

@MainActor @Suite(.serialized) struct WhatTheTrayHolds {
    @Test func aPhotoFromElsewhereCanLeaveTheBook() async {
        let desk = await Desk(), tools = desk.tools, x = desk.strange("x")
        desk.model.drop(x, on: .add(desk.pages[0].id)); desk.model.drop(x, on: .loose(7)); desk.model.drop(desk.spot("p1").photo, on: .loose(7))
        desk.stage.refresh(); desk.settle()
        let before = desk.model.year
        desk.select("p1"); tools.removePhoto()
        #expect(desk.model.year == before, "one of the month's own stays in the tray")
        desk.select("x")
        #expect(tools.menu(for: .photo(desk.spot("x")))?.items.last?.title == "Remove from Book")
        tools.removePhoto()
        #expect(desk.model.year.month(7)?.aside.map(\.id) == ["p1"] && desk.stage.focused.photo == nil && desk.said == "Removed from the book")
        desk.model.undo(); #expect(desk.model.year == before)
    }
    /// The disk of the folder is away: nothing is offered then, and every photo looks like one from elsewhere.
    @Test func withoutItsPhotosNothingLeavesTheTray() async {
        let desk = await Desk(isAway: true), photo = desk.pages[0].placed[1].photo
        desk.model.drop(photo, on: .loose(7))
        #expect(desk.model.year.month(7)?.aside.map(\.id) == ["p1"] && !desk.tools.canRemoveFromBook(photo))
    }
    @Test func aPhotoOfTheBookIsNeverOnlyTriedOn() async {
        let desk = await Desk(), tools = desk.tools
        tools.use(desk.strange("x"))
        tools.brought.insert("p5")  // as when it was brought into another book before
        desk.stage.refresh(); desk.settle(); desk.select("p5")
        tools.use(desk.strange("y"))
        #expect(desk.model.year.page(of: "p5") == nil && desk.model.year.month(7)?.aside.map(\.id) == ["p5"])
    }
    static let still = "The photo from the cover is in the tray, and still on the cover."
    /// By dragging, with its page, and for a photo that takes its place.
    @Test func itIsSaidHoweverThePhotoLeftItsPage() async throws {
        let desk = await Desk(), stage = desk.stage, tools = desk.tools, model = desk.model, cover = model.year.cover
        stage.pickUp(desk.spot("p0"), at: CGPoint(x: 700, y: 400))
        stage.drag?.goal = .loose(7); stage.drop()
        #expect(model.year.page(of: "p0") == nil && stage.notice == Self.still && model.year.cover == cover)
        model.undo()
        #expect(stage.notice == nil, "it is on its page again")
        stage.refresh(); desk.settle(); stage.select(nil, page: desk.pages[0].id)
        tools.removePage()
        #expect(model.year.page(of: "p0") == nil && desk.said == Self.still && model.year.cover == cover)
        model.undo(); stage.refresh(); desk.settle(); desk.select("p0")
        tools.use(desk.strange("x"))
        #expect(desk.on(0).contains("x") && stage.notice == Self.still && model.year.cover == cover)
        model.undo(); stage.refresh(); desk.settle(); desk.select("p0")
        tools.movePhoto(to: desk.pages[1].id)
        #expect(stage.notice == nil, "moved to another page it is still in the book")
    }
    @Test func itIsSaidWhenAPhotoIsStillOnTheCover() async {
        let desk = await Desk()
        desk.select("p0"); desk.tools.removePhoto()
        #expect(desk.said == Self.still && desk.stage.notice == Self.still && desk.model.year.cover.front?.photo.id == "p0")
        desk.stage.refresh(); desk.settle(); desk.select("p1"); desk.tools.removePhoto()
        #expect(desk.said == "In the tray")
    }
    @Test func inBookItIsLookedAtLarger() async {
        let desk = await Desk(), tools = desk.tools
        desk.model.drop(desk.spot("p1").photo, on: .loose(7)); desk.stage.refresh()
        desk.stage.show(.book); desk.settle(); desk.stage.select(nil, page: nil)
        tools.lookCloser(at: desk.spot("p1").photo); desk.settle()
        #expect(tools.closer == desk.spot("p1").id && desk.spot("p1").place.opacity == 1 && desk.spot("p1").place.rect.width > 500)
        tools.endCloser(); desk.settle()
        #expect(desk.stage.focused.photo == nil && desk.spot("p1").place.opacity == 0, "nothing unseen stays selected")
    }
}

@MainActor @Suite(.serialized) struct PagesMadeByHand {
    @Test func aMonthBeginsWithAnEmptyPage() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year
        #expect(tools.canBegin(3) && !tools.canBegin(7))
        let label = LabelSpot(id: "month 3", text: "March", goal: .month(3), place: Place(rect: .zero))
        #expect(tools.menu(for: .label(label))?.items.map(\.title) == ["Make Pages for March", "How Many Pages…", "Add Empty Page"])
        tools.begin(3); desk.settle()
        let march = desk.model.year.month(3)
        #expect(march?.pages.count == 1 && march?.pages[0].placed.isEmpty == true && desk.model.loose[3]?.map(\.id) == ["m0", "m1", "m2"], "its photos wait in the tray")
        #expect(desk.model.late[3] == nil && desk.stage.focused.page == march?.pages[0].id && desk.stage.focused.isClose)
        desk.model.undo(); #expect(desk.model.year == before && desk.model.loose[3]?.count == 3)
    }
    @Test func pagesAreMadeAgainOnlyAfterAQuestion() async {
        let desk = await Desk(), tools = desk.tools, stage = desk.stage, wish = stage.wish, before = desk.model.year
        tools.makePages(of: 7)
        #expect(wish.target == .month(7) && wish.isAgain && stage.bookWaits && desk.model.fills.isEmpty)
        await wish.count()
        #expect(wish.likely == wish.usual && wish.usual?.pages == 4 && wish.whole == 4)
        wish.length = 10
        await wish.count()
        #expect(wish.likely?.pages == 10 && wish.usual?.pages == 4)
        stage.back()
        #expect(!wish.isOpen && !stage.bookWaits && desk.model.year == before && desk.model.fills.isEmpty, "Escape changes nothing")
        // A month without pages is made at once, unless somebody asks for the number.
        tools.makePages(of: 3)
        #expect(!wish.isOpen && desk.model.isFilling(3)); desk.model.cancelFills()
        wish.ask(.month(3)); wish.length = 4; wish.make()
        #expect(!wish.isOpen && desk.model.isFilling(3)); desk.model.cancelFills()
        // Too few pages for the printer. March has none yet: they are made there, and nothing asks to replace those of July.
        guard let problem = await tooFew(desk) else { Issue.record("nothing says that there are too few pages"); return }
        #expect(desk.model.empty == [3])
        stage.desk.toggle(); stage.desk.show(problem)
        #expect(!wish.isOpen && stage.desk.panel == nil)
        // Once all months have pages, a number that is enough stands there.
        tools.begin(3); desk.settle()
        #expect(desk.model.empty.isEmpty)
        stage.desk.show(problem)
        #expect(wish.target == .book && wish.length == stage.desk.format.ownPages.lowerBound && stage.desk.panel == nil)
        await wish.count()
        #expect((wish.likely?.pages ?? 99) < 26, "twelve photos do not come to it, and it says so")
        wish.close()
        // Asked again while it was still leaving, it waits until it is gone.
        wish.ask(.month(7)); wish.door.came(wish.door.openings); wish.close(); wish.ask(.month(7))
        #expect(wish.isOpen && wish.door.shown == nil)
        wish.close()
    }
    private func tooFew(_ desk: Desk) async -> PrintProblem? {
        for _ in 0..<400 {
            if let found = desk.stage.desk.problems.first(where: { if case .tooFewPages = $0.kind { true } else { false } }) { return found }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }
    @Test func doublePagesComeAndGoAsAWhole() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year, ids = desk.pages.map(\.id)
        tools.addSpread(after: tools.openSpread); desk.settle()
        #expect(desk.pages.count == 6 && [0, 1, 4, 5].map { desk.pages[$0].id } == ids && desk.stage.focused.spread == desk.pages[2].id && tools.page?.id == desk.pages[2].id)
        tools.removeSpread(tools.openSpread); desk.settle()
        #expect(desk.model.year == before && desk.stage.focused.spread == ids[2] && desk.stage.focused.isClose, "the next one is open then")
        tools.removeSpread(tools.openSpread); desk.settle()
        #expect(desk.pages.map(\.id) == [ids[0], ids[1]] && desk.model.loose[7]?.map(\.id) == ["p7", "p8"] && desk.stage.focused.spread == ids[0])
        for _ in 0..<3 { desk.model.undo() }
        #expect(desk.model.year == before, "one step each")
    }
    @Test func aPageAfterTheLastOneIsSeen() async {
        let desk = await Desk(), last = desk.pages[2].id
        desk.model.edit { [id = desk.pages[3].id] in $0.edit(monthOf: id) { $0.deletePage(id) }; return [] }
        desk.stage.refresh(); desk.open(2)
        desk.tools.addPage(); desk.settle()
        #expect(desk.pages.count == 5 && desk.pages[2].id == last && desk.stage.focused.spread == desk.pages[4].id && desk.tools.page?.id == desk.pages[4].id)
    }
    @Test func aChosenLayoutEndsItForGoodAcrossBothPages() async {
        let desk = await Desk(), tools = desk.tools, right = desk.pages[3].id
        desk.open(2); desk.select("p7"); tools.setAcross(true)
        #expect(desk.model.year.isAcross(right))
        desk.model.drop(desk.strange("x"), on: .add(right)); desk.stage.refresh(); desk.settle()
        desk.select("p7"); tools.keep(.layout(LayoutTemplate.all(for: 1)[1]))
        desk.model.drop(desk.strange("x"), on: .loose(7))
        #expect(!desk.model.year.isAcross(right) && desk.on(2) == ["p7"])
    }
    @Test func aCropForBothPagesDoesNotStayOnOne() async {
        let desk = await Desk(), tools = desk.tools
        desk.open(2); desk.select("p7"); tools.setAcross(true); desk.settle()
        tools.zoomCrop(to: 2); tools.endCrop(keep: true); desk.settle()
        #expect(desk.pages[2].placed[0].focus?.zoom == 2)
        desk.stage.select(nil, page: desk.pages[2].id); tools.movePage(1)
        #expect(desk.model.year.page(of: "p7")?.placed[0].focus == nil && !desk.model.year.isAcross(desk.pages[2].id))
        desk.model.undo()
        #expect(desk.pages[2].placed[0].focus?.zoom == 2 && desk.model.year.isAcross(desk.pages[2].id), "in the same step")
    }
}

@MainActor @Suite(.serialized) struct WhatACommandMeans {
    /// July waits to be made again: its pages take nothing, and it is said why.
    @Test func pagesThatAreBeingMadeAgainTakeNothing() async {
        let desk = await Desk(), tools = desk.tools, model = desk.model, stage = desk.stage, title = Field.title(desk.pages[0].id), before = model.year
        tools.type(title)
        model.fill(7); defer { model.cancelFill(7) }
        #expect(model.isFilling(7) && tools.isBeingMade(desk.pages[0].id))
        tools.follow()
        #expect(tools.typing == nil, "what is typed further would be gone")
        tools.type(title)
        #expect(tools.typing == nil && stage.notice != nil && desk.said == stage.notice)
        #expect(!tools.canRemovePage && !tools.canMovePage(1) && !tools.canLayAcross && !tools.canChangeSpread(tools.openSpread))
        desk.select("p1")
        tools.startCrop(); tools.addPage(); tools.nextLayout(1); tools.removePhoto(); tools.putOnPage(desk.strange("x"), desk.pages[1].id); tools.addNote()
        stage.pickUp(desk.spot("p1"), at: CGPoint(x: 300, y: 300))
        #expect(model.year == before && tools.cropping == nil && tools.typing == nil && tools.held == nil && stage.drag == nil)
        #expect(desk.said == stage.notice, "nothing else is claimed")
        model.cancelFill(7)
        tools.type(title)
        #expect(tools.typing == title)
        tools.endTyping()
    }
    @Test func aCommandPutsTheLargePhotoBackFirst() async {
        let desk = await Desk(), tools = desk.tools
        let commands: [(String, () -> Void)] = [("layout", { tools.nextLayout(1) }), ("crop", { tools.startCrop() }), ("move", { tools.movePhoto(1) }), ("swap", { tools.swapPhoto(1) }), ("page", { tools.addPage() }), ("cover", { tools.putOnCover() }), ("title", { tools.type(.title(desk.pages[0].id)) })]
        for (name, act) in commands {
            tools.endCrop(keep: false); desk.stage.refresh(); desk.open(0); desk.select("p1")
            tools.look(at: desk.spot("p1").id); desk.settle()
            #expect(tools.closer != nil, "\(name)")
            act()
            #expect(tools.closer == nil, "\(name)")
            while desk.model.year.page(of: "p1")?.id != desk.pages[0].id || desk.pages.count > 4, desk.model.canUndo { desk.model.undo() }
        }
        #expect(tools.typing == .title(desk.pages[0].id), "the words are typed in sight")
        tools.endTyping()
    }
    @Test func inFlowsRowsAPhotoIsLookedAtAndLeadsToItsPage() async {
        let desk = await Desk(), stage = desk.stage, tools = desk.tools
        stage.show(.flow); desk.settle()
        (stage.placement as? FlowPlacement)?.morph(to: 0, stage: stage); desk.settle()
        #expect(tools.isInRows && tools.openSpread == nil && !tools.canMoveSpread(tools.openSpread, 1), "no double page is shown there")
        desk.select("p7")
        tools.lookCloser(); desk.settle(); tools.follow()
        #expect(tools.closer == desk.spot("p7").id && tools.isInRows && desk.spot("p7").place.rect.width > 500)
        #expect(tools.selectPhoto(1) && stage.focused.photo?.photo == "p8")
        tools.endCloser(); desk.settle()
        let menu = tools.menu(for: .photo(desk.spot("p7")))
        #expect(menu?.items.map(\.title) == ["Show on Its Page", "Look Closer"])
        menu?.performActionForItem(at: 0); desk.settle()
        #expect(stage.camera.morph == 1 && stage.focused.page == desk.pages[2].id && stage.focused.photo == desk.spot("p7").id)
        tools.lookCloser(); #expect(tools.closer == desk.spot("p7").id)
    }
    @Test func theCoverHasItsOwnWords() async {
        let desk = await Desk(), tools = desk.tools
        desk.stage.fly(to: .spread(desk.model.year.spreads[0].id)); desk.settle()
        let titles = desk.stage.page(tools.coverID).flatMap { tools.menu(for: .page($0)) }?.items.map(\.title) ?? []
        #expect(titles.contains("Design") && !titles.contains("Layouts"))
    }
}
