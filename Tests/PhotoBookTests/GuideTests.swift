import AppKit
import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

private final class NoPhotos: PhotoLibrary {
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

/// The guide over a July of a few photos, without a window.
@MainActor private final class Tour {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), model: BookModel, stage: Stage, tools: Tools
    var guide: Guide { stage.guide }
    private static func nine(_ month: Int, of year: Int) -> MonthBook {
        var book = MonthBook(year: year, month: month)
        book.pages = (0..<9).map { i in
            var page = Page(photos: [Photo(id: "\(month) \(i)", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_750_000_000 + Double(i)))])
            page.fitAtOnce()
            return page
        }
        return book
    }
    init(photos count: Int = 7, isWholeYear: Bool = false) async {
        model = BookModel(library: NoPhotos(), store: BookStore(folder: folder), layouter: TreeLayouter())
        await model.start()
        let photos = (0..<count).map { Photo(id: "p\($0)", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_750_000_000 + Double($0))) }
        var book = MonthBook(year: model.year.year, month: 7), pages = [Page(photos: Array(photos.prefix(4)))]
        if count > 4 { pages.append(Page(photos: Array(photos[4...]))) }
        for i in pages.indices { pages[i].fitAtOnce() }
        book.pages = pages
        model.edit { new in
            new.put(book)
            // A whole year of nine pages each: the last double page of every month has an empty side.
            if isWholeYear { for month in 1...12 { new.put(Self.nine(month, of: new.year)) } }
            return []
        }
        stage = Stage(model: model)
        stage.view.setFrameSize(CGSize(width: 1440, height: 900))
        tools = Tools(model: model, stage: stage)
        tools.start()
        stage.refresh()
        settle()
    }
    /// What the window does: the stage comes to rest, and the guide has a look.
    func settle() { for _ in 0..<600 { stage.view.step(1 / 60) }; guide.look() }
    func next() { guide.next(); settle() }
    deinit { try? FileManager.default.removeItem(at: folder) }
}

@Suite(.serialized) @MainActor struct TheGuide {
    @Test func nextAlwaysLeadsToTheEnd() async {
        let tour = await Tour()
        tour.guide.start(); tour.settle()
        var seen: [Guide.Step] = []
        while let step = tour.guide.step, seen.count < 20 { seen.append(step); #expect(!tour.guide.isAway); tour.next() }
        #expect(seen == [.canvas, .chapter, .photo, .title, .flow, .live, .book, .print])
        #expect(!tour.guide.isOn)
    }

    @Test(arguments: [1, 2, 5]) func aFewPhotosAreEnough(count: Int) async {
        let tour = await Tour(photos: count)
        tour.guide.start(); tour.settle()
        tour.next(); tour.next()
        #expect(tour.guide.step == .photo && tour.stage.focused.isClose && tour.guide.thing != nil)
    }

    @Test func anotherBookIsNoWellDone() async {
        let tour = await Tour()
        tour.guide.start(); tour.settle()
        while tour.guide.step != .title { tour.next() }
        await tour.model.open(tour.model.year.year - 1)
        tour.guide.look()
        #expect(!tour.guide.isOn && !tour.guide.isDone)
    }

    @Test func whoClicksInsteadOfNextIsFollowed() async {
        let tour = await Tour()
        tour.guide.start(); tour.settle()
        tour.stage.fly(to: .month(7)); tour.settle()
        #expect(tour.guide.step == .chapter)
        tour.stage.fly(to: .spread(tour.model.year.spreads.first { $0.month == 7 }!.id)); tour.settle()
        #expect(tour.guide.step == .photo && !tour.guide.isDone)
        // Straight into the pages, without the month.
        tour.guide.start(); tour.settle()
        tour.stage.fly(to: .spread(tour.model.year.spreads.first { $0.month == 7 }!.id)); tour.settle()
        #expect(tour.guide.step == .photo)
    }

    /// Which double page lies in the middle of the window is chance, and the last one of a month often has an empty side.
    @Test func whoClicksTheMonthIsShownTwoFullPages() async throws {
        let tour = await Tour(isWholeYear: true), july = tour.model.year.spreads.filter { $0.month == 7 }
        func isFull(_ spread: Spread) -> Bool { spread.left?.placed.isEmpty == false && spread.right?.placed.isEmpty == false }
        let last = try #require(july.last)
        #expect(!isFull(last) && july.contains(where: isFull))
        tour.guide.start(); tour.settle()
        tour.stage.fly(to: .around(last.id)); tour.settle()
        #expect(tour.guide.step == .chapter && tour.stage.focused.spread == last.id)
        tour.next()
        let shown = try #require(july.first { $0.id == tour.stage.focused.spread }, "still in July")
        #expect(tour.guide.step == .photo && isFull(shown))
    }

    @Test func theCanvasNamesAMonthThatHasPages() async {
        let tour = await Tour()
        tour.guide.start(); tour.settle()
        #expect(tour.guide.step == .canvas && tour.guide.text.contains("“\(tour.model.year.name(7))”"))
        #expect(tour.guide.text.contains("“\(tour.model.year.title)”"), "and says where another year or a trip begins")
        while tour.guide.step != .print { tour.next() }
        let desk = tour.stage.desk, printer = desk.product.printer
        #expect(desk.lacksPrinter && !tour.guide.text.contains(printer), "nobody has chosen one")
        desk.choose(.saal28)
        #expect(!desk.lacksPrinter && tour.guide.text.contains(printer))
    }

    @Test func itNoticesAPhotoHoweverItIsChanged() async {
        let changes: [(Tour) -> Void] = [
            { $0.model.drop($0.model.year.pages[0].placed[0].photo, on: .swap("p5")) },
            { $0.model.drop($0.model.year.pages[0].placed[0].photo, on: .swap("p1")) },
            { $0.model.drop($0.model.year.pages[0].placed[0].photo, on: .loose(7)) },
        ]
        for change in changes {
            let tour = await Tour()
            tour.guide.start(); tour.settle(); tour.next(); tour.next()
            tour.guide.look()
            #expect(!tour.guide.isDone)
            change(tour); tour.settle()
            #expect(tour.guide.isDone && tour.guide.step == .photo)
            tour.next()
            #expect(tour.guide.step == .title && !tour.guide.isDone)
        }
    }

    @Test func wordsCountWhenTheTypingIsOver() async {
        let tour = await Tour()
        tour.guide.start(); tour.settle(); tour.next(); tour.next(); tour.next()
        let page = tour.model.year.pages[0].id
        tour.tools.type(.title(page)); tour.tools.typed("Our lake"); tour.settle()
        #expect(tour.guide.step == .title && !tour.guide.isDone)
        tour.tools.endTyping(); tour.settle()
        #expect(tour.guide.isDone)
        // An ordinary change, and undone like one.
        tour.model.undo()
        #expect(tour.model.year.page(page)?.title == "")
    }

    @Test func whoGoesAwayCanComeBack() async {
        let tour = await Tour()
        tour.guide.start(); tour.settle(); tour.next(); tour.next()
        tour.stage.show(.canvas); tour.stage.fly(to: .all); tour.settle()
        #expect(tour.guide.step == .photo && tour.guide.isAway && tour.guide.thing == nil)
        tour.guide.goThere(); tour.settle()
        #expect(!tour.guide.isAway && tour.guide.thing != nil)
        tour.next(); tour.next()
        #expect(tour.guide.step == .flow)
        tour.stage.show(.book); tour.settle()
        #expect(tour.guide.step == .book)
        tour.guide.leave()
        #expect(!tour.guide.isOn)
    }

    @Test func aHiddenGuideLeavesEscapeToThePanel() async {
        let tour = await Tour(), stage = tour.stage
        func escape() { stage.view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!) }
        stage.shelf.toggle()
        tour.guide.start(); tour.settle()
        #expect(tour.guide.isInSight && !stage.shelf.isOpen, "what covers it is closed")
        stage.desk.toggle()
        #expect(tour.guide.isOn && !tour.guide.isInSight)
        escape()
        #expect(stage.desk.panel == nil && tour.guide.isInSight)
        escape()
        #expect(!tour.guide.isOn)
    }

    /// The open side bar moves the views to the left, and there is still room for the card beside them.
    @Test func theCardLeavesTheViewsFreeBesideTheOpenSideBar() {
        let window = CGSize(width: 1440, height: 900), inside = Guide.inside(window)
        #expect(Guide.bar(window, inset: 0, width: 344) == PlacedBeside.bottomBar(window))
        let bar = Guide.bar(window, inset: 358, width: 344), size = CGSize(width: 350, height: 130)
        let card = CGRect(origin: corner(of: size, beside: bar, on: [.leading, .above], inside: inside, avoiding: [bar], gap: 9), size: size)
        #expect(!card.intersects(bar) && inside.contains(card) && card.maxY > 800, "\(card)")
        #expect(window.width - inside.maxX == 18, "like the bar at the top")
    }

    /// "Click “July”" stood over July's name.
    @Test func inASmallWindowTheCardLeavesTheMonthFree() {
        let window = CGSize(width: 820, height: 592), bar = PlacedBeside.bottomBar(window), inside = Guide.inside(window), size = CGSize(width: 350, height: 330)
        let name = CGRect(x: 500, y: 194, width: 30, height: 14), pages = CGRect(x: 500, y: 212, width: 280, height: 70)
        let places = Guide.places(for: .canvas, bar: bar, inside: inside, gap: 16, card: size.width)
        let card = CGRect(origin: corner(of: size, beside: bar, on: places, inside: inside, avoiding: [bar, name, pages], gap: 16), size: size)
        #expect(inside.contains(card) && !card.intersects(name) && !card.intersects(pages) && !card.intersects(bar), "\(card)")
        let wide = CGSize(width: 1440, height: 900)
        #expect(Guide.places(for: .canvas, bar: PlacedBeside.bottomBar(wide), inside: Guide.inside(wide), gap: 16, card: 350) == [.leading, .above], "the usual place")
    }

    /// With larger text the card lay over the left end of Flow's bar and hid "Canvas": pushed back into the window, it covered less of the bar than of the pages above it.
    @Test func withoutRoomBesideTheBarTheCardStandsAboveIt() {
        let window = CGSize(width: 1440, height: 900), inside = Guide.inside(window), size = CGSize(width: 438, height: 173)
        let bar = CGRect(x: 380, y: 810, width: 682, height: 90), pages = CGRect(x: 144, y: 118, width: 1152, height: 584)
        for step in [Guide.Step.photo, .title, .flow, .live, .book] {
            let places = Guide.places(for: step, bar: bar, inside: inside, gap: 16, card: size.width)
            let card = CGRect(origin: corner(of: size, beside: bar, on: places, inside: inside, avoiding: [bar, pages], gap: 16), size: size)
            #expect(inside.contains(card) && !card.intersects(bar), "\(step): \(card)")
        }
    }

    /// The words for a moment stood above the finished card, over the bar of the photo that was just changed. Now the card says them.
    @Test func theFinishedCardSaysWhatElseWouldStandAboveIt() async {
        let tour = await Tour(), guide = tour.guide, stage = tour.stage
        guide.start(); tour.settle(); tour.next(); tour.next()
        stage.barWidth = 370
        let above = CGRect(x: 545, y: 690, width: 350, height: 129), beside = CGRect(x: 10, y: 758, width: 350, height: 130)
        guide.card = above
        stage.inform("Something else")
        #expect(guide.notice == nil && guide.overTheBar > 0, "nothing was done yet: it stands above the card")
        tour.model.drop(tour.model.year.pages[0].placed[0].photo, on: .swap("p5")); tour.settle()
        stage.inform("Something else")
        #expect(guide.isDone && guide.notice == "Something else")
        guide.card = beside
        #expect(guide.notice == nil, "it has its place over the bar")
        guide.leave()
        #expect(guide.notice == nil)
    }

    /// Four view names are a short bar, and the words broke into two lines over it.
    @Test func aNoticeMayBeWiderThanTheBar() {
        #expect(Notice.width(bar: 370, room: 1440, isBesideCard: false) == 520)
        #expect(Notice.width(bar: 682, room: 1440, isBesideCard: false) == 682)
        #expect(Notice.width(bar: 300, room: 462, isBesideCard: false) == 300, "beside the open side bar of a small window")
        #expect(Notice.width(bar: 370, room: 1082, isBesideCard: true) == 370, "clear of the card")
    }

    /// "The photo is in the tray, and still on the cover." came up behind the card.
    @Test func aNoticeGoesAboveTheCardOverTheBar() {
        let window = CGSize(width: 1440, height: 900)
        #expect(Guide.reach(of: CGRect(x: 366, y: 690, width: 350, height: 129), over: 344, window: window, inset: 358) == 210)
        #expect(Guide.reach(of: CGRect(x: 14, y: 758, width: 350, height: 130), over: 344, window: window, inset: 0) == 0, "beside the bar")
        #expect(Guide.reach(of: CGRect(x: 700, y: 70, width: 350, height: 200), over: 344, window: window, inset: 0) == 0, "at the top")
        #expect(Guide.reach(of: .zero, over: 344, window: window, inset: 0) == 0)
    }

    @Test func theCardStaysInTheWindowAndOffItsThing() {
        for window in [CGSize(width: 820, height: 560), CGSize(width: 1440, height: 900)] {
            for thing in [CGRect(x: 20, y: 300, width: 200, height: 100), CGRect(x: window.width - 200, y: 12, width: 180, height: 40), CGRect(x: window.width - 64, y: 100, width: 52, height: 200), CGRect(x: 300, y: window.height - 64, width: 90, height: 40)] {
                let size = CGSize(width: 340, height: 170), inside = PlacedBeside.inside(window)
                let frame = CGRect(origin: corner(of: size, beside: thing, on: Guide.sides, inside: inside), size: size)
                #expect(inside.contains(frame) && !frame.intersects(thing))
            }
        }
    }
}
