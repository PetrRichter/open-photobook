#if CHECKS
import AppKit
import BookCore

/// Every place with words, in a normal and in the smallest window, moved by code: PB_LANG=de|cs|fr|it|es|en-US ./check.sh Languages, with PB_LARGE=1 for
/// larger text. PART=Views|Panels|Guide|Shop picks one window. Look at the pictures: nothing cut off, no "…" that is not in the English, no English.
@MainActor func languagesCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage
    let wanted = ProcessInfo.processInfo.environment["PB_LANG"] ?? "en"
    run.expect("the app speaks \(wanted)", Bundle.main.preferredLocalizations.first == wanted && appLanguage == wanted.prefix(2))
    let colour = String(localized: "Automatic Colour"), pages = String(localized: "\(1) pages")
    if wanted.hasPrefix("en") { run.expect("it spells as people there do, and counts", colour == (wanted == "en-US" ? "Automatic Color" : "Automatic Colour") && pages == "1 page") }
    if model.year.month(7) == nil { model.fill(7) }
    await run.until("July is filled", within: 45) { model.fills.isEmpty }
    await run.settle()
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))  // so that SwiftUI names its controls
    run.keepSmallPictures()
    let small = run.smallPictures
    run.smallPictures = { small() + [run.control(String(localized: "Guide"))].compactMap { $0 } }  // as in `guideCheck`
    await run.dark(false)
    let before = model.year, part = ProcessInfo.processInfo.environment["PB_PART"] ?? "Views"
    for (size, name) in [(CGSize(width: 1440, height: 900), "a"), (CGSize(width: Reading.shared.leastWidth, height: 560), "b-small")] {
        run.window?.setContentSize(size); await run.settle()
        switch part {
        case "Panels": await panels(run, name)
        case "Guide": await guide(run, name)
        case "Shop": await shop(run, name)
        default: await views(run, name)
        }
        stage.show(.canvas); stage.fly(to: .all); await run.settle()
    }
    while !model.year.isLike(before), model.canUndo { model.undo() }
    if part == "Views" { menus() }
    run.expect("no problem came up", model.problem == nil)
}

@MainActor private func views(_ run: CheckRun, _ size: String) async {
    let model = run.model, stage = run.stage
    guard let tools = stage.tools as? Tools, let spread = model.year.spreads.first(where: { $0.month == 7 && $0.left?.placed.isEmpty == false && $0.right?.placed.isEmpty == false }) else { return run.expect("a double page with photos", false) }
    for kind in [ViewKind.canvas, .flow, .live, .book] {
        stage.show(kind); await run.settle()
        if kind == .book {
            // By now the controls have left, and the words with them. The pointer moves and rests on their line, where they stay.
            stage.view.point(to: CGPoint(x: 330, y: stage.size.height - 16)); await run.until("\(size): the controls of Book are back") { !stage.isQuiet }
        }
        stage.pointedView = kind; await run.wait(0.3); run.shot("\(size)-view-\(kind.name)")
        run.expect("\(size): the controls of \(kind.name) are in the picture", !stage.isQuiet)
        stage.pointedView = nil; stage.view.point(to: nil)
    }
    stage.show(.flow); await run.settle()
    let flow = stage.placement(for: .flow) as! FlowPlacement
    flow.morph(to: -1, stage: stage); await run.settle(); run.shot("\(size)-view-flow-wall"); flow.morph(to: 1, stage: stage); await run.settle()
    stage.show(.canvas); stage.fly(to: .spread(spread.id)); await run.settle()
    func bar(_ tab: Tools.Tab, _ name: String) async {
        tools.show(tab); await run.settle(); await run.wait(0.3)
        await run.until("\(size): the small pictures in the side bar are there") { tools.hasAllThumbs }; await run.wait(0.2); run.shot("\(size)-bar-\(name)")
    }
    let page = spread.right!, photo = stage.scene.photos.first { $0.home.page == page.id }
    stage.select(photo?.id, page: page.id); await run.settle(); await run.wait(0.3); run.shot("\(size)-photo")
    // Zoomed in as far as it goes. The photo of this double page with the fewest pixels on an inch, as in `printCheck`, is not sharp then, and the warning takes
    // the place of the symbol at the end of the slider. Beside the open side bar it is the first photo of the right page: there the bar has the least room.
    let seats: [(page: UUID, placed: Placed)] = [spread.left!, page].flatMap { page in page.placed.map { (page: page.id, placed: $0) } }
    let soft = seats.min { $0.placed.dpi < $1.placed.dpi }!
    func crop(_ name: String, _ id: String?, on side: UUID) async -> Double {
        func spot() -> PhotoSpot? { stage.scene.photos.first { $0.photo.id == id && $0.home == .page(side) } }
        stage.select(spot()?.id, page: side); await run.settle()
        tools.startCrop(); tools.zoomCrop(to: 4); await run.settle(); await run.wait(0.4)
        run.expect("\(size): the visible part is chosen", tools.cropping != nil)
        let dpi = spot().flatMap { tools.seat(of: $0)?.dpi } ?? .infinity
        run.shot("\(size)-crop\(name)"); tools.endCrop(keep: false)
        stage.select(photo?.id, page: page.id); await run.settle()
        return dpi
    }
    let dpi = await crop("", soft.placed.id, on: soft.page), least = PrintProduct.softDpi * model.year.cover.format.sharpness
    run.expect("\(size): zoomed in, the photo is not sharp", dpi < least)
    for (i, tab) in Tools.Tab.allCases.enumerated() { await bar(tab, "\(i)") }
    _ = await crop("-beside-bar", photo?.photo.id, on: page.id)
    stage.select(nil, page: page.id); tools.show(.text)
    for part in [Field.Part.title, .text, .captions, .notes] { tools.choose(part); await run.settle(); await run.wait(0.2); run.shot("\(size)-text-\(part)") }
    // What is only there while the texts are set for the whole book, and while a photo lies across both pages.
    tools.choose(.title); tools.scope = .book; await run.settle(); await run.wait(0.3); run.shot("\(size)-text-whole-book"); tools.scope = .page
    let whole = model.year, shared = model.year.spreads.first { $0.month == 7 && ($0.left?.placed.count ?? 0) > 1 && $0.right?.placed.isEmpty == false }
    if let shared, let left = shared.left, let widest = left.placed.max(by: { $0.photo.aspect < $1.photo.aspect }) {
        stage.fly(to: .spread(shared.id)); await run.settle()
        stage.select(stage.scene.photos.first { $0.photo.id == widest.id && $0.home == .page(left.id) }?.id, page: left.id)
        tools.setAcross(true); await run.settle(); await run.wait(0.3)
        run.expect("a photo lies across both pages", model.year.isAcross(left.id))
        run.shot("\(size)-across-photo"); await bar(.layouts, "across"); await bar(.text, "across-captions")
        stage.select(nil, page: left.id); tools.choose(.title); await run.settle(); await run.wait(0.3); run.shot("\(size)-across-title-waits")
        while !model.year.isLike(whole), model.canUndo { model.undo() }
        await run.settle(); stage.fly(to: .spread(spread.id)); await run.settle()
        stage.select(nil, page: page.id); if tools.open != .text { tools.show(.text) }
    } else { run.expect("July has a double page with photos to lay across", false) }
    if size == "a" {
        tools.choose(.title); await run.settle(); await run.wait(0.5)
        await run.press(control: String(localized: "Suggest")); await run.until("there are offers", within: 20) { !tools.suggester.isThinking && !tools.suggester.offers.isEmpty }
        await run.wait(0.4); run.shot("\(size)-suggest"); print("offers:", tools.suggester.offers)
    }
    stage.fly(to: .spread(model.year.spreads[0].id)); await run.settle(); tools.select(.front)
    for (i, tab) in Tools.Tab.allCases.enumerated() { await bar(tab, "cover-\(i)") }
    tools.openCover(true); await run.settle(); run.shot("\(size)-cover-open"); tools.openCover(false); tools.show(nil); await run.settle()
}

@MainActor private func panels(_ run: CheckRun, _ size: String) async {
    let model = run.model, stage = run.stage, desk = stage.desk, shelf = stage.shelf, before = model.year
    desk.toggle(); await run.settle(); await run.wait(0.4); run.shot("\(size)-check"); desk.toggleSizes(); await run.wait(0.4); await run.real("\(size)-check-printers"); desk.close()
    // One of each: a photo zoomed in too far, a text that is too long, an empty page.
    let filled = model.year.month(7)!.pages.filter { $0.placed.count > 1 }
    guard filled.count > 3 else { return run.expect("July has four pages with several photos", false) }
    // The photo with the fewest pixels on an inch, as in `printCheck`; and the empty page not at the end, where one may only fill up the month.
    let (softPage, soft) = filled.prefix(2).flatMap { page in page.placed.map { (page, $0) } }.min { $0.1.dpi < $1.1.dpi }!
    var empty: UUID?
    model.edit { new in
        new.edit(month: 7) { book in
            book.setFocus(soft.id, Focus(x: 0.4, y: 0.4, zoom: 4)); book.setText(filled[2].id, text: String(repeating: "A long day by the lake. ", count: 400)); empty = book.addPage(after: filled[2].id)
        }
        return Set(new.pages.filter(\.needsLayout).map(\.id))
    }
    await run.settle(); await run.until("the problems are found") {
        let kinds = desk.problems.map(\.kind)
        return kinds.contains(.softPhoto(soft.id, page: softPage.id)) && kinds.contains(.textIsCut(filled[2].id)) && empty.map { kinds.contains(.emptyPage($0)) } == true
    }
    print("problems:", desk.problems.map(\.title))
    desk.toggle(); await run.wait(0.4); run.shot("\(size)-check-problems")
    for (i, problem) in desk.problems.prefix(5).enumerated() { desk.show(problem); await run.wait(1.2); await run.settle(); run.shot("\(size)-note-\(i)") }
    // How many pages, for a month and for the whole book.
    stage.wish.ask(.month(7)); await run.until("the month is counted") { stage.wish.likely != nil }; await run.wait(0.4); run.shot("\(size)-pages-month")
    stage.wish.ask(.month(7), length: 4); await run.until("a few pages are counted") { stage.wish.likely != nil }; await run.wait(0.4); run.shot("\(size)-pages-month-4")
    stage.wish.ask(.book, length: 26); await run.until("the fewest pages are counted") { stage.wish.likely != nil }; await run.wait(0.4); run.shot("\(size)-pages-book-26")
    stage.wish.ask(.book, length: 900); await run.until("the book is counted") { stage.wish.likely != nil }; await run.wait(0.4); run.shot("\(size)-pages-book"); stage.wish.close(); await run.wait(0.4)
    while !model.year.isLike(before), model.canUndo { model.undo() }  // not further: the pages were made here too
    // A face in the fold of a photo across both pages, and one that is cut off. The painted pictures have none, so the book is told of them.
    await foldAndFace(run, size)
    while !model.year.isLike(before), model.canUndo { model.undo() }
    await run.settle()
    // An older book for CEWE asks for its sizes once the number of pages is right.
    model.edit { new in new.edit(month: 7) { book in while book.pages.count < 32 { book.addPage(after: nil) } }; return [] }
    beginAsBefore(model, .cewePortrait); await run.settle(); desk.toggle(); await run.wait(0.5); run.shot("\(size)-check-sizes"); desk.close()
    while !model.year.isLike(before), model.canUndo { model.undo() }  // not further: the pages were made here too
    await run.settle()
    if size == "a" {
        let folder = FileManager.default.temporaryDirectory.appending(path: "photobook-languages-\(ProcessInfo.processInfo.processIdentifier)/Book")
        desk.folder = folder; desk.save(anyway: true); await run.until("it is saved", within: 60) { desk.panel == .saved }
        await run.wait(0.4); run.shot("\(size)-saved"); print("files:", model.saved.map(\.lastPathComponent)); desk.close()
        desk.saveProof(); await run.until("the proof is saved", within: 60) { desk.panel == .proof }
        await run.wait(0.4); run.shot("\(size)-proof"); print("proof:", model.proof?.lastPathComponent ?? ""); desk.close()
        // The longest words about ordering: CEWE's, in a country it has no page for.
        model.edit { $0.choose(.ceweXL) }; await run.settle(); desk.showOrdering(); await run.wait(0.4); await run.real("\(size)-how-to-order"); desk.close()
        while !model.year.isLike(before), model.canUndo { model.undo() }
        await run.settle()
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    }
    shelf.toggle(); await run.wait(1.2); run.shot("\(size)-shelf")
    shelf.keepVersion(); await run.wait(0.8)
    run.expect("the version is in the list", shelf.showsVersions && !shelf.versions.isEmpty)
    await run.real("\(size)-versions")
    shelf.unfolded = Set(model.folders.prefix(1).map(\.id)); shelf.open(); await run.wait(0.5)
    if let first = model.folders.first?.albums.first, !shelf.has(first) { shelf.pick(first) }
    await run.until("the photos are counted") { shelf.canMake }; shelf.length = 60; await run.until("the wish is counted") { shelf.likely != nil }; run.shot("\(size)-new-albums"); shelf.length = nil
    shelf.chooseSize(); await run.wait(0.5); await run.real("\(size)-new-sizes"); shelf.showForm(); await run.wait(0.4)
    shelf.kind = .dates; shelf.from = Calendar.current.date(from: DateComponents(year: 2025, month: 7, day: 3))!; shelf.to = Calendar.current.date(from: DateComponents(year: 2025, month: 7, day: 24))!
    await run.wait(0.3); await run.until("the days are counted") { shelf.canMake }; run.shot("\(size)-new-dates"); print("name:", shelf.plan?.name ?? "")
    shelf.kind = .albums; shelf.close(); await run.settle()
    // The chapters of a book of one's own.
    let year = model.year.year
    if let album = model.folders.first?.albums.first, let number = model.make("Lake Days", [OwnBook.Chapter(name: "Lake", album: album.id), OwnBook.Chapter(name: "Gone", album: "no album")]) {
        await model.open(number); await run.settle(); shelf.showChapters(); await run.wait(0.6); await run.real("\(size)-chapters")
        shelf.addChapters(); await run.wait(1); shelf.pick(album); await run.until("the photos of the chapter are counted") { shelf.plan?.chapters.isEmpty == false }; await run.wait(0.3)
        run.expect("all of them are in the book, and there is nothing to add", shelf.isAllTaken && !shelf.canMake); await run.real("\(size)-more-chapters")
        shelf.close(); await model.delete(then: year); await run.settle()
        run.expect("the year is open again", model.year.year == year)
    }
    let form = String(localized: "Make Book")
    await run.expectSoon("the closed form is gone") { run.control(form) == nil }
    // The intro, and what stands there without photos.
    stage.intro.open(); await run.wait(1.2); run.shot("\(size)-intro"); run.press("\r", code: 36); await run.wait(0.9); run.shot("\(size)-intro-views"); run.press("\r", code: 36); await run.wait(0.3); await run.until("the opening is over") { !stage.view.isOpening }; await run.settle()
    run.expect("the form has not come back with the book", !shelf.isOpen && run.control(form) == nil)
    await run.real("\(size)-after-intro")
}

/// The notes at two photos: one across both pages with a face in the fold, one whose crop cuts a face.
@MainActor private func foldAndFace(_ run: CheckRun, _ size: String) async {
    let model = run.model, desk = run.stage.desk
    let pages = model.year.spreads.filter { $0.month == 7 && ($0.left?.placed.count ?? 0) > 1 }.compactMap(\.left)
    /// The widest one: a face can be moved out of the fold only where there is something to spare at the sides, and only then a note is shown.
    func widest(_ page: Page) -> Placed? { page.placed.max { $0.photo.aspect < $1.photo.aspect } }
    let home = pages.max { (widest($0)?.photo.aspect ?? 0) < (widest($1)?.photo.aspect ?? 0) }
    guard let home, let wide = widest(home)?.photo, let beside = pages.first(where: { $0.id != home.id }), let cut = beside.placed.first?.photo else { return run.expect("July has two left pages with several photos", false) }
    model.edit { new in
        guard var first = new.page(home.id), var second = new.page(beside.id) else { return [] }
        first.placed = Page(photos: [wide]).placed; first.see(PhotoSubject(x: 0.47, y: 0.4, width: 0.06, height: 0.2, hasFaces: true), in: wide.id)
        first.fitAtOnce(); new.put(first); new.layAcross(wide.id, of: first.id)
        second.see(PhotoSubject(x: 0, y: 0, width: 0.3, height: 0.3, hasFaces: true), in: cut.id); new.put(second)
        new.edit(month: 7) { $0.setFocus(wide.id, .middle); $0.setFocus(cut.id, Focus(x: 1, y: 1, zoom: 2)) }
        return Set(new.pages.filter(\.needsLayout).map(\.id))
    }
    await run.settle()
    func fold() -> PrintProblem? { desk.problems.first { if case .onFold = $0.kind { true } else { false } } }
    func face() -> PrintProblem? { desk.problems.first { if case .cutFace = $0.kind { true } else { false } } }
    await run.until("the faces are found") { fold() != nil && face() != nil }
    for (problem, name) in [(fold(), "fold"), (face(), "face")] {
        guard let problem else { continue }
        run.expect("the note offers to mend it: \(name)", model.year.fixing(problem) != nil)
        desk.show(problem); await run.wait(1.2); await run.settle(); run.shot("\(size)-note-\(name)")
        guard name == "fold" else { continue }
        // In the smallest window the bar once lay under the side bar, and "Remove" over "Layouts".
        let bar = run.control(String(localized: "Photo")), sideBar = run.control(String(localized: "Side Bar"))
        run.expect("\(size): the bar of the photo across both pages is clear of the side bar", bar.flatMap { bar in sideBar.map { !$0.intersects(bar) } } == true)
    }
    desk.close(); _ = desk.back()
}

@MainActor private func guide(_ run: CheckRun, _ size: String) async {
    let stage = run.stage, guide = stage.guide
    if size == "a" { UserDefaults.standard.set(false, forKey: Guide.offered); guide.offer(); await run.until("it is offered") { guide.isOffering }; await run.wait(0.5); run.shot("\(size)-guide-0"); guide.leave() }
    // The step that a book with pages leaves out has the most to say when it begins.
    let whole = run.model.year
    run.model.edit { new in for month in new.months.map(\.month) { new.edit(month: month) { $0.pages = [] } }; return [] }
    await run.settle(); guide.start(); await run.settle(); await run.wait(0.4); run.shot("\(size)-guide-pages"); guide.leave()
    while !run.model.year.isLike(whole), run.model.canUndo { run.model.undo() }
    await run.settle()
    guide.start()
    while guide.isOn, let step = guide.step { await run.settle(); await run.wait(0.4); run.shot("\(size)-guide-\(step.rawValue)"); guide.next() }
    await run.settle()
}

@MainActor private func shop(_ run: CheckRun, _ size: String) async {
    let shop = run.stage.shop
    await run.until("the price is known") { shop.price != nil }
    shop.offer(); await run.wait(0.5); run.shot("\(size)-offer"); await shop.restore(); await run.wait(0.4); run.shot("\(size)-nothing-to-restore"); shop.close()
    // The longest one: why the offer comes, and a note.
    shop.offer(because: BookShelf.oneIsFree); await run.until("the offer is there again") { shop.door.shown != nil }; await shop.restore(); await run.wait(0.4); run.shot("\(size)-second-book")
    await shop.buy(); await run.wait(0.4); run.shot("\(size)-thank-you"); shop.close()
    PretendCashier.owned = false; await shop.look()
}

/// The menus cannot be drawn into a picture.
@MainActor private func menus() {
    func list(_ menu: NSMenu, _ depth: Int) {
        menu.update()
        for item in menu.items where !item.isSeparatorItem { print(String(repeating: "   ", count: depth) + item.title); if let sub = item.submenu { list(sub, depth + 1) } }
    }
    if let menu = NSApp.mainMenu { list(menu, 1) }
}
#endif
