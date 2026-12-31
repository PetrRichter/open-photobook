import AppKit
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
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

/// A July of three double pages and a photo in the tray, without a window. The photos' ids would be heard if they got into a name.
@MainActor private final class Desk {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), model: BookModel, stage: Stage, tools: Tools
    init(isCalm: Bool = true) async {
        model = BookModel(library: NoLibrary(), store: BookStore(folder: folder), layouter: TreeLayouter())
        await model.start()
        let photos: [Photo] = (0..<18).map { i in
            let isTall = i % 3 == 0
            return Photo(id: "secret\(i)", width: isTall ? 3000 : 4000, height: isTall ? 4000 : 3000, date: Date(timeIntervalSince1970: 1_750_000_000 + Double(i) * 3600))
        }
        var book = MonthBook(year: model.year.year, month: 7), rest = photos[...]
        book.pages = [4, 3, 2, 2, 3, 3].map { (count: Int) -> Page in
            var page = Page(photos: Array(rest.prefix(count)))
            rest = rest.dropFirst(count)
            page.template = LayoutTemplate.all(for: count)[0].id
            page.fitAtOnce()
            return page
        }
        book.pages[0].title = "Lake"; book.pages[0].fitAtOnce()
        book.pages[1].placed[0].caption = "At the hut"; book.pages[1].fitAtOnce()
        book.pages[1].put(Note(.paper, "Lunch", x: 60, y: 60))
        book.aside = Array(rest)
        model.edit { $0.put(book); $0.cover.front = Cover.Picture(photos[0]); return [] }
        stage = Stage(model: model)
        stage.isCalm = isCalm
        stage.view.setFrameSize(CGSize(width: 1440, height: 900))
        tools = Tools(model: model, stage: stage)
        tools.start()
        stage.refresh()
        stage.fly(to: .spread(spreads[0].id))
        settle()
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    var pages: [Page] { model.year.month(7)!.pages }
    var spreads: [Spread] { model.year.spreads.filter { $0.month == 7 } }
    func settle() { for _ in 0..<600 { _ = stage.view.step(1 / 60) } }
    func elements(_ parent: Any? = nil) -> [Spoken] {
        let children = parent.map { ($0 as? Spoken)?.accessibilityChildren() ?? [] } ?? stage.view.accessibilityChildren() ?? []
        return children.compactMap { $0 as? Spoken }.flatMap { [$0] + elements($0) }
    }
    func element(_ photo: String) -> Spoken { elements().first { if case .photo(let id) = $0.key { id.photo == photo && id.copy == 0 } else { false } }! }
    func act(_ name: String, on element: Spoken) { _ = element.accessibilityCustomActions()?.first { $0.name == name }?.handler?(); settle(); stage.refresh(); settle() }
    func names(_ element: Spoken) -> [String] { element.accessibilityCustomActions()?.map(\.name) ?? [] }
}

@MainActor @Suite(.serialized) struct WhatVoiceOverReads {
    @Test(arguments: ViewKind.allCases) func theWholeBookInOrderInEveryView(kind: ViewKind) async {
        let desk = await Desk()
        desk.stage.show(kind); desk.settle()
        let all = desk.elements(), chapter = all.first { $0.key == .chapter(7) }!
        #expect(all.first?.key == .cover)
        #expect(desk.elements(all[0]).map(\.key).prefix(2) == [.side(.front), .words(.coverTitle)])
        #expect(desk.elements(all[0]).contains { $0.key == .photo(PhotoNames.cover(.front, "secret0")) })

        var wanted: [VoiceOver.Key] = []
        for spread in desk.spreads {
            wanted.append(.spread(spread.id))
            for page in [spread.left!, spread.right!] {
                wanted.append(.page(page.id))
                if !page.title.isEmpty { wanted.append(.words(.title(page.id))) }
                for placed in page.inOrder {
                    wanted.append(.photo(PhotoID(photo: placed.id)))
                    if placed.caption != nil { wanted.append(.words(.caption(page.id, placed.id))) }
                }
                wanted += (page.notes ?? []).map { .words(.note(page.id, $0.id)) }
            }
        }
        wanted += [.tray(7), .photo(PhotoID(photo: "secret17"))]
        #expect(desk.elements(chapter).map(\.key) == wanted)

        let window = CGRect(origin: .zero, size: desk.stage.size)
        for element in all {
            let name = element.accessibilityLabel() ?? ""
            #expect(!name.isEmpty && !name.contains("secret"), "\(element.key): \(name)")
            #expect(window.contains(element.accessibilityFrame()) && (element.accessibilityHelp() == nil) == element.isInSight, "\(name)")
        }
        #expect(desk.element(desk.pages[0].placed[0].id).isInSight, "the open pages are in sight")
    }

    @Test func aNameTellsWhatTheBookKnows() async {
        let desk = await Desk(), all = desk.elements()
        func name(_ key: VoiceOver.Key) -> String { all.first { $0.key == key }?.accessibilityLabel() ?? "" }
        #expect(name(.page(desk.pages[0].id)) == "Page 1, left, 4 photos, Title: Lake")
        #expect(name(.page(desk.pages[1].id)) == "Page 2, right, 3 photos")
        #expect(name(.spread(desk.pages[2].id)).hasPrefix("Pages 3 and 4"))
        #expect(name(.words(.note(desk.pages[1].id, desk.pages[1].notes![0].id))) == "Note: Lunch")
        let photo = desk.pages[1].placed[0], date = photo.photo.date.formatted(date: .long, time: .shortened)
        #expect(name(.photo(PhotoID(photo: photo.id))) == "Photo, \(date), Landscape, Caption: At the hut")
        #expect(name(.photo(PhotoID(photo: "secret17"))).hasSuffix("In the tray"))
    }

    @Test func aPageIsReadRowByRow() {
        func placed(_ id: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Placed { var new = Page(photos: [Photo(id: id, width: 4, height: 3, date: .now)]).placed[0]; new.slot = Slot(x: x, y: y, width: w, height: h); return new }
        var page = Page()
        page.placed = [placed("d", 10, 120, 200, 80), placed("c", 110, 60, 90, 40), placed("b", 110, 12, 90, 40), placed("a", 10, 10, 90, 95)]
        #expect(page.inOrder.map(\.id) == ["a", "b", "c", "d"])
    }

    @Test func theTreeIsKeptUntilTheBookChanges() async {
        let desk = await Desk(), first = desk.elements(), made = desk.stage.view.voice.made
        desk.stage.pan(by: CGSize(width: 3, height: 3)); _ = desk.stage.view.step(1 / 60)
        let again = desk.elements()
        #expect(desk.stage.view.voice.made == made && again.count == first.count && zip(first, again).allSatisfy { $0 === $1 })
        let photo = desk.pages[0].placed[0].photo, element = desk.element(photo.id)
        desk.model.drop(photo, on: .add(desk.pages[1].id)); desk.stage.refresh(); desk.settle()
        let page = desk.elements().first { $0.key == .page(desk.pages[1].id) }!
        #expect(desk.stage.view.voice.made > made && desk.elements(page).contains { $0 === element }, "the photo is the same element in its new place")
        #expect(page.accessibilityLabel()?.contains("4 photos") == true)
    }
}

@MainActor @Suite(.serialized) struct WhatVoiceOverDoes {
    @Test(arguments: [false, true]) func pressingAPhotoSelectsItAlsoFromFarAway(isCalm: Bool) async {
        let desk = await Desk(isCalm: isCalm), far = desk.pages[4]
        for kind in ViewKind.allCases {
            desk.stage.show(kind); desk.settle()
            for page in [desk.pages[0], far] {
                let id = page.placed[1].id
                #expect(desk.element(id).accessibilityPerformPress()); desk.settle()
                #expect(desk.stage.focused.photo == PhotoID(photo: id), "\(kind)")
                #expect(desk.element(id).isAccessibilitySelected() && desk.element(id).isInSight, "\(kind)")
            }
        }
        #expect(desk.stage.arrival == nil)
    }

    @Test func anotherWayTakenForgetsWhatWasToBeDone() async {
        let desk = await Desk(isCalm: false)
        _ = desk.element(desk.pages[4].placed[0].id).accessibilityPerformPress()
        #expect(desk.stage.arrival != nil)
        desk.stage.fly(to: .all); desk.settle()
        #expect(desk.stage.arrival == nil && desk.stage.focused.photo == nil && desk.stage.isHome)
    }

    /// On a slow Mac the flight takes longer than its seconds; the photo was selected on the way then, and taken back before the pages were open.
    @Test func aPrintProblemSelectsItsPhotoHoweverLongTheFlightTakes() async throws {
        _ = NSApplication.shared  // what is found is also said to VoiceOver
        let desk = await Desk(isCalm: false), stage = desk.stage, id = desk.pages[4].placed[0].id
        let problem = try #require(PrintCheck.problems(in: desk.model.year, gone: [id]).first { $0.kind == .missingPhoto(id, page: desk.pages[4].id) })
        stage.fly(to: .all); desk.settle()
        stage.desk.show(problem)
        for _ in 0..<5 { _ = stage.view.step(1 / 60) }
        try await Task.sleep(for: .seconds(2))
        #expect(stage.isFlying && stage.focused.photo == nil, "it is still on its way")
        desk.settle()
        for _ in 0..<1000 where stage.focused.photo == nil { try await Task.sleep(for: .milliseconds(10)) }
        desk.settle()
        #expect(stage.focused.isClose && stage.focused.spread == problem.spread && stage.focused.photo == PhotoID(photo: id))
    }

    @Test func aPhotoGoesToTheTrayAndBack() async {
        let desk = await Desk(), before = desk.model.year, id = desk.pages[0].placed[1].id
        desk.act("Take off the Page", on: desk.element(id))
        #expect(desk.model.year.page(of: id) == nil && desk.model.loose[7]!.contains { $0.id == id } && desk.stage.view.voice.said == "In the tray")
        #expect(desk.names(desk.element(id)).contains("Put on Page"))
        desk.model.undo()
        #expect(desk.model.year == before && desk.stage.view.voice.said == "Undone")
        desk.stage.refresh(); desk.settle()
        desk.act("Put on Page", on: desk.element("secret17"))
        #expect(desk.model.year.page(of: "secret17") != nil && desk.model.loose[7] == nil)
    }

    @Test func aPhotoIsLaidAcrossBothPagesAndBack() async {
        let desk = await Desk(), before = desk.model.year, pages = desk.pages, id = pages[1].placed[1].id
        func name(_ key: VoiceOver.Key) -> String { desk.elements().first { $0.key == key }?.accessibilityLabel() ?? "" }
        desk.act("Lay across Both Pages", on: desk.element(id))
        #expect(desk.model.year.isAcross(pages[0].id) && desk.model.year.page(of: id)?.id == pages[0].id)
        // The photo of the cover was on these pages and is in the tray now. Both are heard, first what was done.
        #expect(desk.model.year.page(of: "secret0") == nil && desk.model.year.cover == before.cover)
        #expect(desk.stage.view.voice.said == "Now across both pages. The photo from the cover is in the tray, and still on the cover.")
        #expect(desk.stage.focused.photo?.photo == id && desk.stage.focused.page == pages[0].id)
        #expect(name(.page(pages[0].id)) == "Page 1, left, A photo lies across both pages" && name(.page(pages[1].id)) == "Page 2, right, A photo lies across both pages")
        #expect(name(.photo(PhotoID(photo: id))).contains("Across both pages") && !desk.elements().contains { $0.key == .words(.title(pages[0].id)) }, "the title is not on the page")
        #expect(!desk.names(desk.elements().first { $0.key == .page(pages[1].id) }!).contains("Add Title"))
        desk.act("Put Back on One Page", on: desk.elements().first { $0.key == .page(pages[1].id) }!)
        #expect(!desk.model.year.isAcross(pages[0].id) && desk.stage.view.voice.said == "On one page again" && desk.model.year.page(pages[0].id)?.placed.map(\.id) == [id])
        desk.model.undo(); desk.model.undo()
        #expect(desk.model.year == before)
        // Laid itself, the photo of the cover stays on a page, and there is nothing to add.
        desk.stage.refresh(); desk.settle()
        desk.act("Lay across Both Pages", on: desk.element("secret0"))
        #expect(desk.model.year.isAcross(pages[0].id) && desk.model.year.page(of: "secret0")?.id == pages[0].id)
        #expect(desk.stage.view.voice.said == "Now across both pages")
    }

    @Test func aPhotoMovesFromPageToPageAndSwaps() async {
        let desk = await Desk(), before = desk.model.year, pages = desk.pages, last = pages[1].inOrder.last!.id, next = pages[2].inOrder[0].id
        #expect(!desk.names(desk.element(pages[0].inOrder[0].id)).contains { $0 == "Move Photo to Page Before" || $0 == "Swap with Photo Before" })
        desk.act("Swap with Next Photo", on: desk.element(last))
        #expect(desk.model.year.page(of: last)?.id == pages[2].id && desk.model.year.page(of: next)?.id == pages[1].id)
        #expect(desk.stage.focused.photo?.photo == last && desk.stage.focused.spread == pages[2].id && desk.stage.view.voice.said == "Swapped with a photo on page 3")
        desk.model.undo(); desk.stage.refresh(); desk.settle()
        #expect(desk.model.year == before)
        desk.act("Move Photo to Next Page", on: desk.element(last))
        #expect(desk.model.year.page(of: last)?.id == pages[2].id && desk.model.year.page(pages[1].id)?.placed.count == 2 && desk.stage.view.voice.said == "Moved to page 3")
        #expect(desk.stage.focused.photo?.photo == last && desk.stage.focused.isClose)
        desk.model.undo()
        #expect(desk.model.year == before, "one step")
    }

    @Test func pagesAndDoublePagesMoveAndLayoutsChange() async {
        let desk = await Desk(), before = desk.model.year, ids = desk.pages.map(\.id)
        func element(_ key: VoiceOver.Key) -> Spoken { desk.elements().first { $0.key == key }! }
        #expect(desk.names(element(.spread(ids[0]))) == ["Move Double Page Forward", "Add Empty Double Page", "Remove Double Page"])
        desk.act("Move Double Page Forward", on: element(.spread(ids[0])))
        #expect(desk.pages.map(\.id) == [ids[2], ids[3], ids[0], ids[1], ids[4], ids[5]] && desk.stage.focused.spread == ids[0] && desk.stage.view.voice.said == "Now pages 3 and 4")
        desk.model.undo(); #expect(desk.model.year == before)
        desk.stage.refresh(); desk.settle()
        desk.act("Move Page Forward", on: element(.page(ids[4])))
        #expect(desk.pages.map(\.id).suffix(2) == [ids[5], ids[4]])
        desk.model.undo(); desk.stage.refresh(); desk.settle()
        desk.act("Next Layout", on: element(.page(ids[0])))
        #expect(desk.model.year.page(ids[0])?.template == LayoutTemplate.all(for: 4)[1].id && desk.stage.view.voice.said?.hasPrefix("Layout 2, ") == true, "with where its largest photo lies")
        desk.model.undo(); #expect(desk.model.year == before)
    }

    @Test func wordsAndTheVisiblePartAreReachedFromRowsToo() async {
        let desk = await Desk(), id = desk.pages[2].placed[0].id
        desk.stage.show(.flow); desk.settle()
        (desk.stage.placement as? FlowPlacement)?.morph(to: 0, stage: desk.stage); desk.settle()
        desk.act("Choose Visible Part", on: desk.element(id)); desk.tools.follow()
        #expect(desk.tools.cropping?.photo.photo == id && desk.stage.camera.morph == 1)
        desk.tools.endCrop(keep: false)
        desk.act("Add Caption", on: desk.element(id))
        #expect(desk.tools.typing == .caption(desk.pages[2].id, id))
        desk.tools.endTyping()
    }

    @Test func aPhotoGoesOnTheCover() async {
        let desk = await Desk(), id = desk.pages[3].placed[0].id, before = desk.model.year
        desk.act("Put Photo on Cover", on: desk.element(id))
        #expect(desk.model.year.cover.front?.photo.id == id && desk.model.year.months == before.months)
        desk.model.undo(); #expect(desk.model.year == before)
        desk.stage.refresh(); desk.settle()
        _ = desk.elements().first { $0.key == .side(.back) }!.accessibilityPerformPress(); desk.settle()
        #expect(desk.tools.isCoverOpen && desk.tools.side == .back)
    }
}
