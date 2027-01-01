#if CHECKS
import AppKit
import BookCore

/// Run with ./check.sh Tools: every tool on Canvas and on Flow, with real clicks and letters, proved in the book, and undone.
@MainActor func toolsCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage
    if model.year.month(7) == nil { model.fill(7) }
    await run.until("July is filled", within: 40) { model.fills.isEmpty }
    await run.settle()
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))  // so that SwiftUI names its controls
    guard let tools = stage.tools as? Tools else { return run.expect("the tools are there", false) }
    run.keepSmallPictures()
    let part = ProcessInfo.processInfo.environment["PB_PART"]
    for kind in [ViewKind.canvas, .flow] {
        if part == kind.name || part != "Canvas" && part != "Flow" { stage.show(kind); await run.settle() }
        if part == "Replace" { await replace(run, tools, kind) }
        if part == kind.name { await photoAndPage(run, tools, kind) }
        if part == "Words" { await words(run, tools, kind) }
        if part == "Cover" { await cover(run, tools, kind) }
    }
    if part == "Layouts" { await layouts(run, tools) }
    if part == "Designs" { await designs(run, tools) }
    if part == "Across" { await across(run, tools) }
    if part == "Texts" { await texts(run, tools) }
    if part == "Numbers" { await numbers(run, tools) }
    if part == "Cover" { await tray(run, tools) }
    run.expect("no problem came up", model.problem == nil)
}

private let smallNames = Set(["Automatic"] + Look.allCases.map(\.name) + Page.Border.allCases.map(\.name) + Cover.Design.allCases.map(\.name))

/// Undoes until the book is as it was, and says how many steps that took.
@MainActor private func undo(_ run: CheckRun, _ what: String, to before: YearBook, steps: Int = 1) async {
    var count = 0
    while !run.model.year.isLike(before), run.model.canUndo, count < steps + 3 { run.model.undo(); count += 1 }
    run.expect("\(what): undone in \(steps), it took \(count)", run.model.year.isLike(before) && count == steps)
    await run.settle()
}

/// Photos to the edges and over each other look the same in every view, and while the page turns.
@MainActor private func layouts(_ run: CheckRun, _ tools: Tools) async {
    let model = run.model, stage = run.stage, before = model.year
    guard let july = run.july(atLeast: 1) else { return }
    // The full layouts are for up to five photos; the right page needs more than two, for the tray.
    func fits(_ spread: Spread, _ left: ClosedRange<Int>, _ right: ClosedRange<Int>) -> Bool { left.contains(spread.left!.placed.count) && right.contains(spread.right!.placed.count) }
    guard let spread = july.first(where: { fits($0, 3...4, 3...4) }) ?? july.first(where: { fits($0, 2...5, 3...6) }) else { return run.expect("July has a double page with three or four photos on both sides", false) }
    func all(_ page: Page) -> [LayoutTemplate] { LayoutTemplate.all(for: page.placed.count) }
    stage.show(.canvas); stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(nil, page: spread.left!.id); tools.show(.layouts); await run.settle(); await run.wait(0.6); run.shot("Layouts-1")
    run.inLine("the layouts, just opened,", "Automatic", with: "Across Both Pages")
    tools.keep(.layout(all(spread.left!).first { $0.id.hasPrefix("full") }!)); await run.settle()
    stage.select(nil, page: spread.right!.id); tools.keep(.layout(all(spread.right!).first { $0.id.hasPrefix("p(") }!)); await run.settle(); run.shot("Layouts-2-canvas")
    run.expect("the page the side bar works on is marked", tools.markedPage == spread.right!.id && !stage.view.selection.isHidden)
    await run.dark(true); run.shot("Layouts-2f-marked-dark"); await run.dark(false)
    run.expect("both pages have their layout", [spread.left!.id, spread.right!.id].allSatisfy { model.year.page($0)?.template != nil && !model.year.page($0)!.needsLayout })
    let two = Choice.count(2), five = Choice.count(5)
    tools.hover(two, true); await run.settle(); run.shot("Layouts-2b-two-tried")
    func inSight() -> Int { stage.scene.photos.filter { $0.home == .page(spread.right!.id) && $0.place.opacity > 0.5 }.count }
    run.expect("while two are tried on only two are seen", inSight() == 2)
    tools.hover(two, false)
    // One more than there are comes out of the tray.
    let more = spread.right!.placed.count + 1
    if !tools.free.isEmpty { tools.hover(.count(more), true); await run.settle(); await run.wait(0.4); run.shot("Layouts-2e-one-more-tried"); run.expect("the one that would join is seen", inSight() == more); tools.hover(.count(more), false); await run.settle() }
    tools.keep(two); await run.until("two are arranged") { !model.year.page(spread.right!.id)!.needsLayout }; await run.settle(); run.shot("Layouts-2c-two")
    run.expect("two photos on the page, the others in the tray", model.year.page(spread.right!.id)!.placed.count == 2)
    if model.loose[7]?.count ?? 0 >= 3 { tools.keep(five); await run.until("five are arranged") { !model.year.page(spread.right!.id)!.needsLayout }; await run.settle(); run.shot("Layouts-2d-five"); run.expect("five photos on the page", model.year.page(spread.right!.id)!.placed.count == 5); model.undo() }
    model.undo(); await run.settle()
    tools.keep(.look(.night)); await run.settle(); run.shot("Layouts-3-night"); model.undo(); await run.settle()
    tools.show(nil); await run.settle()
    for kind in [ViewKind.flow, .live, .book] { stage.show(kind); await run.settle(); await run.wait(0.3); run.shot("Layouts-4-\(kind.name)") }
    stage.select(nil, page: nil); run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.wait(0.3); run.shot("Layouts-5-turning"); await run.settle()
    await undo(run, "the layouts", to: before, steps: 2)
}

/// One photo over both pages: made in the side bar, moved in its frame, the same in every view and while the page turns, and one undo brings the others back.
@MainActor private func across(_ run: CheckRun, _ tools: Tools) async {
    let model = run.model, stage = run.stage, before = model.year, turner = (stage.placement(for: .book) as! BookPlacement).turner
    // The widest photo that shares its double page with others.
    let july = before.spreads.filter { $0.month == 7 && !$0.left!.placed.isEmpty && !$0.right!.placed.isEmpty }
    let (spread, photo) = july.flatMap { spread in (spread.left!.placed + spread.right!.placed).map { (spread, $0.photo) } }.max { $0.1.aspect < $1.1.aspect }!
    let left = spread.left!.id, right = spread.right!.id, others = spread.left!.placed.count + spread.right!.placed.count - 1, loose = model.loose[7]?.count ?? 0
    func spot() -> PhotoSpot? { stage.scene.photos.first { $0.photo.id == photo.id && $0.home == .page(left) } }
    stage.show(.canvas); stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(stage.scene.photos.first { $0.photo.id == photo.id && $0.home.page == before.page(of: photo.id)?.id }!.id, page: before.page(of: photo.id)!.id); tools.show(.layouts); await run.settle(); await run.wait(0.4); run.shot("Across-1-before")
    tools.hover(.across(true), true); await run.settle(); run.shot("Across-2-tried")
    run.expect("it is only tried on", model.year.isLike(before)); tools.hover(.across(true), false); await run.settle()
    await run.press(control: "Across Both Pages"); await run.settle(); await run.wait(0.4)
    run.expect("the photo lies across, the others are in the tray", model.year.isAcross(left) && model.year.page(right)?.placed.isEmpty == true && model.loose[7]?.count == loose + others)
    let page = stage.page(left)!.place.rect
    run.expect("from edge to edge over both pages", spot().map { abs($0.place.rect.width - 2 * page.width) < 0.01 && abs($0.place.rect.minX - page.minX) < 0.01 } ?? false)
    run.shot("Across-3-canvas"); await run.dark(true); run.shot("Across-3-canvas-dark"); await run.dark(false)
    tools.startCrop(); tools.zoomCrop(to: 1.3); tools.moveCrop(by: CGSize(width: -120, height: 20)); await run.settle(); await run.wait(0.3); run.shot("Across-4-crop")
    tools.endCrop(keep: true); await run.settle()
    run.expect("the visible part is in the book", model.year.page(left)?.placed.first?.focus?.zoom == 1.3 && model.year.isAcross(left))
    tools.type(.caption(left, photo.id)); await run.settle()
    for letter in "From one end of the lake to the other" { (run.window?.firstResponder as? NSTextView)?.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)); await run.wait(0.02) }
    await run.settle(); run.shot("Across-5-caption")  // the letters are drawn beside the main thread
    run.expect("the caption is a little larger than one on paper", stage.page(left)!.words.contains { if case .text(_, _, let size, _, _) = $0 { size == 12 } else { false } } && tools.points(of: .caption(left, photo.id)) == 12)
    tools.endTyping(); if tools.open != .text { tools.show(.text) }; tools.choose(.title); await run.settle(); await run.wait(0.4); run.shot("Across-6-title-waits")
    await run.dark(true); run.shot("Across-6-title-waits-dark"); await run.dark(false)
    tools.show(nil); stage.select(nil, page: nil); await run.settle()
    for kind in [ViewKind.flow, .live, .book] { stage.show(kind); await run.settle(); await run.wait(0.3); run.shot("Across-7-\(kind.name)") }
    stage.view.point(to: CGPoint(x: 330, y: 884)); await run.settle()
    await run.same("a photo across both pages", turner, CGRect(origin: .zero, size: stage.size))
    await run.dark(true); run.shot("Across-7-Book-dark"); await run.dark(false)
    run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.wait(0.35); run.shot("Across-8-turning"); await run.settle()
    run.press(String(UnicodeScalar(NSLeftArrowFunctionKey)!)); await run.wait(0.35); run.shot("Across-9-turning-back"); await run.settle()
    stage.show(.canvas); stage.fly(to: .spread(spread.id)); await run.settle()
    while let one = model.year.page(left)?.placed.first, one.caption != nil || one.focus != nil, model.canUndo { model.undo() }
    await undo(run, "the photo across both pages", to: before); run.shot("Across-10-undone")
}

/// Fonts, size, colour and place of the texts, and words under photos: chosen in the side bar, the same in every view.
@MainActor private func texts(_ run: CheckRun, _ tools: Tools) async {
    let model = run.model, stage = run.stage
    // At most five on the left: only those have a full layout, which comes at the end.
    guard let july = run.july(atLeast: 1), let spread = july.first(where: { !$0.left!.title.isEmpty && (2...5).contains($0.left!.placed.count) && $0.right!.placed.count > 1 }) else { return run.expect("a trip begins on a left page of July", false) }
    let left = spread.left!, right = spread.right!, title = Field.title(left.id)
    func type(_ text: String) async { for letter in text { (run.window?.firstResponder as? NSTextView)?.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)); await run.wait(0.02) } }
    stage.show(.canvas); stage.fly(to: .spread(spread.id)); await run.settle()
    let before = model.year
    tools.type(title); await run.settle(); await run.wait(0.4); run.shot("Texts-1-typing")
    await run.press(control: "Style"); await run.settle(); await run.wait(0.4)
    run.expect("the side bar has the texts, the title is still typed", tools.open == .text && tools.typing == title && tools.field == title)
    run.shot("Texts-2-side-bar")
    tools.hover(.text(title, .face(.didot)), true); await run.settle(); run.shot("Texts-3-font-tried")
    run.expect("a font is only tried on", model.year.isLike(before))
    tools.hover(.text(title, .face(.didot)), false)
    await run.press(control: "Didot"); await run.settle()
    run.expect("the font is in the book", model.year.page(left.id)?.titleStyle == TextStyle(face: .didot))
    await run.frames("the title grows") { for size in stride(from: 18.0, through: 58, by: 1) { tools.resize(title, to: size); await run.wait(0.016) } }
    tools.endResizing(); await run.settle()
    await run.press(control: "Centred"); await run.press(control: "Gold"); await run.settle(); await run.until("the page is arranged") { !model.year.page(left.id)!.needsLayout }; await run.settle(); run.shot("Texts-4-set")
    await run.press(control: "On the Photos"); await run.press(control: "Automatic Colour"); await run.settle(); await run.wait(0.4); run.shot("Texts-5-on-photos")
    await run.press(control: "Under the Photos"); await run.settle(); await run.wait(0.4); run.shot("Texts-6-under")
    run.expect("size, side and place are in the book", model.year.page(left.id)?.titleStyle == TextStyle(face: .didot, size: 58, align: .center) && model.year.page(left.id)?.titlePlace == .below)
    tools.endTyping()

    // Words under two photos: one from the side bar, one from the photo itself.
    stage.select(nil, page: right.id); await run.settle(); tools.choose(.captions); await run.wait(0.4); run.shot("Texts-7-captions")
    await run.press(control: "Add Caption"); await run.settle()
    run.expect("the first photo's caption is typed", tools.typing == .caption(right.id, right.placed[0].id))
    (run.window?.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.insertTab(_:))); await run.settle()
    run.expect("Tab goes to the next caption", tools.typing == .caption(right.id, right.placed[1].id)); run.shot("Texts-7b-tab")
    (run.window?.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.insertBacktab(_:))); await run.settle()
    await run.frames("typing a caption") { await type("On the way to the top, before the rain") }
    tools.endTyping(); await run.until("the page is arranged again") { !model.year.page(right.id)!.needsLayout }; await run.settle()
    tools.show(nil); await run.settle()
    let second = model.year.page(right.id)!.placed.first { $0.caption == nil }!
    stage.select(stage.scene.photos.first { $0.photo.id == second.id && $0.home == .page(right.id) }!.id, page: right.id); await run.wait(0.5); run.shot("Texts-8-photo")
    await run.press(control: "Add Caption"); await run.settle(); await type("Lunch"); run.shot("Texts-9-typing-caption")
    tools.endTyping(); await run.until("and again") { !model.year.page(right.id)!.needsLayout }; await run.settle()
    run.expect("both captions are in the book", model.year.page(right.id)!.placed.filter { $0.caption != nil }.count == 2 && model.year.page(right.id)!.placed.indices.allSatisfy { !model.year.page(right.id)!.captionIsCut($0) })
    // Words over another photo: the first page gets a caption for its large photo and a layout that goes to the edges.
    stage.select(nil, page: left.id); tools.type(.caption(left.id, left.placed[0].id)); await run.settle(); await type("The whole lake to ourselves"); tools.endTyping()
    tools.keep(.layout(LayoutTemplate.all(for: left.placed.count).first { $0.id.hasPrefix("full") }!)); await run.settle(); run.shot("Texts-10-full")
    for kind in [ViewKind.flow, .live, .book] { stage.show(kind); await run.settle(); await run.wait(0.3); run.shot("Texts-11-\(kind.name)") }
    stage.select(nil, page: nil); run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.wait(0.3); run.shot("Texts-12-turning"); await run.settle()

    // The cover.
    stage.fly(to: .spread(model.year.spreads[0].id)); await run.settle()
    tools.select(.front); tools.show(.text); await run.settle()
    tools.keep(.text(.coverTitle, .face(.bodoni))); tools.keep(.text(.coverTitle, .align(.center))); tools.keep(.text(.coverTitle, .colour(.red))); await run.settle(); await run.wait(0.4); run.shot("Texts-13-cover")
    await run.dark(true); run.shot("Texts-14-cover-dark"); await run.dark(false)
    tools.choose(.spine); await run.settle(); await run.wait(0.4); run.shot("Texts-15-spine")
    run.expect("the spine is in sight", tools.isCoverOpen && tools.field == .spine)
    let spine = tools.sizes(of: .spine), drawn = tools.drawnPoints(of: .spine)
    run.expect("the slider says how large the spine is and ends where there is no more room", spine.contains(drawn) && tools.line(.spine).map { abs($0.line.size - drawn) < 0.01 } == true)
    tools.openCover(false); tools.show(nil); await run.settle()
    await undo(run, "the texts", to: before, steps: 14)
}

/// Page numbers: one switch for the whole book, the same in every view and while the page turns.
@MainActor private func numbers(_ run: CheckRun, _ tools: Tools) async {
    let model = run.model, stage = run.stage, before = model.year, turner = (stage.placement(for: .book) as! BookPlacement).turner
    let spread = before.spreads.first { $0.month == 7 && $0.left!.placed.count > 1 && $0.right!.placed.count > 1 }!, left = spread.left!, right = spread.right!
    func shown(_ id: UUID, _ number: Int) -> Bool { stage.page(id)?.words.contains { if case .text(String(number), _, _, _, _) = $0 { true } else { false } } ?? false }
    /// The lower outer corner of a page, 60 mm of it, or the foot of both pages, with a little of what is around the paper.
    func zoom(to id: UUID, isLeft: Bool = true, both: Bool = false) async {
        guard let page = stage.page(id)?.place.rect else { return run.expect("the page is there to zoom in on", false) }
        let mm = page.width / PageSize.trim, out = 6 * mm, wide = both ? 2 * page.width + 2 * out : 66 * mm, high = 34 * mm
        let foot = CGRect(x: isLeft ? page.minX - out : page.maxX + out - wide, y: page.maxY + out - high, width: wide, height: high)
        let bar = both ? Rail.room : 0  // the folded side bar lies over the outer corner otherwise
        stage.camera = Camera.framing(foot, in: CGRect(x: 20, y: 80, width: stage.size.width - 40 - bar, height: stage.size.height - 170), of: stage.size)
        await run.settle(); await run.wait(0.6)
    }
    stage.show(.canvas); stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(nil, page: left.id); tools.show(.text); tools.scope = .book; await run.settle(); await run.wait(0.5); run.shot("Numbers-1-off")
    if run.control("Add Title") != nil { run.inLine("the texts, just opened,", "Add Title", with: "Page Numbers in the Whole Book") }
    await run.press(control: "Page Numbers in the Whole Book"); await run.settle(); await run.wait(0.4)
    run.expect("nothing covers the number, and nothing says so", !tools.isPageNumberCovered)
    run.expect("the switch is on", tools.hasPageNumbers)
    if !tools.hasPageNumbers { tools.hasPageNumbers = true; await run.settle() }
    run.expect("both pages have their number", shown(left.id, spread.leftNumber) && shown(right.id, spread.rightNumber))
    run.expect("no photo has moved", model.year.months == before.months)
    run.shot("Numbers-2-on"); await run.dark(true); run.shot("Numbers-3-on-dark"); await run.dark(false)
    tools.show(nil); await run.settle()
    await zoom(to: left.id); run.shot("Numbers-3a-left-corner"); await run.dark(true); run.shot("Numbers-3b-left-corner-dark"); await run.dark(false)
    await zoom(to: right.id, isLeft: false); run.shot("Numbers-3c-right-corner")
    await zoom(to: left.id, both: true); run.shot("Numbers-3d-both-feet")
    stage.fly(to: .spread(spread.id)); await run.settle(); stage.select(nil, page: left.id); tools.show(.text); await run.settle()
    tools.scope = .page; tools.keep(.look(.night)); stage.select(nil, page: right.id); tools.keep(.border(.none))
    await run.until("the page is arranged") { !model.year.page(right.id)!.needsLayout }; await run.settle(); run.shot("Numbers-4-night-and-borderless")
    tools.show(.layouts); await run.settle(); await run.wait(0.4); run.shot("Numbers-4c-borderless-layouts")
    // A layout that fills the page to its edges leaves no room for the number.
    let bare = model.year.page(right.id)!, at = model.year.pages.firstIndex { $0.id == right.id }!, number = model.year.pageNumbers?[at]
    let covering = LayoutTemplate.all(for: bare.placed.count).first { let page = bare.arranged($0); return page.words(with: number).count == page.words.count }
    guard let covering else { return run.expect("a layout covers the number", false) }
    tools.keep(.layout(covering)); tools.show(.text); tools.scope = .book; await run.settle(); await run.wait(0.4)
    run.expect("the number is covered, and the side bar says it", tools.isPageNumberCovered && !shown(right.id, spread.rightNumber))
    run.shot("Numbers-4a-covered"); tools.scope = .page
    run.expect("the number has the look's ink on the left", shown(left.id, spread.leftNumber))
    tools.show(nil); await run.settle(); await zoom(to: left.id); run.shot("Numbers-4b-night-corner")
    stage.fly(to: .spread(spread.id)); await run.settle(); stage.select(nil, page: nil); await run.settle()
    for kind in [ViewKind.flow, .live, .book] { stage.show(kind); await run.settle(); await run.wait(0.3); run.shot("Numbers-5-\(kind.name)") }
    await run.dark(true); run.shot("Numbers-6-Book-dark"); await run.dark(false); stage.view.point(to: CGPoint(x: 330, y: 884)); await run.settle()
    await run.same("pages with numbers", turner, CGRect(origin: .zero, size: stage.size))
    run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.wait(0.45); run.shot("Numbers-7-turning"); await run.settle()
    await undo(run, "the numbers", to: before, steps: 4)
}

/// Another photo for the selected one: from the side bar, by click and by hand.
@MainActor private func replace(_ run: CheckRun, _ tools: Tools, _ kind: ViewKind) async {
    let model = run.model, stage = run.stage, name = kind.name, browser = tools.browser
    let spread = model.year.spreads.first { $0.month == 7 && $0.left!.placed.count > 1 && $0.right!.placed.count > 1 }!, page = spread.left!, old = page.placed[0].photo
    stage.fly(to: .spread(spread.id)); await run.settle(); await run.wait(0.4)
    run.shot("\(name)-0-folded")
    let before = model.year
    stage.select(stage.scene.photos.first { $0.photo.id == old.id && $0.home == .page(page.id) }!.id, page: page.id); await run.wait(0.4)
    await run.press(control: "Replace"); await run.settle()
    await run.until("\(name): the month's photos are listed") { !browser.photos.isEmpty }; await run.wait(1.2)
    run.shot("\(name)-0b-photos")
    if let other = browser.photos.first(where: { photo in model.year.page(of: photo.id).map { $0.id != page.id } ?? false }) {
        browser.pointed = other.id; await run.wait(0.3); run.shot("\(name)-0h-photo-of-another-page"); browser.pointed = nil
    }
    run.expect("\(name): the book lies beside the side bar", stage.rect(of: .page(spread.right!.id))!.maxX < stage.window.width - stage.inset)
    await run.press(control: "Photos from"); await run.wait(0.5); browser.unfolded = ["book", "dates"]; await run.wait(0.5); run.shot("\(name)-0c-places")
    if let year = model.years?.min() { browser.choose(.year(year)) }
    await run.until("\(name): a whole year is listed") { browser.photos.count > (model.offered[7]?.count ?? 0) }; await run.wait(0.8); await run.until("\(name): the small pictures are there") { tools.hasAllThumbs }; await run.wait(0.2); run.shot("\(name)-0d-year")
    browser.onlyNew = true; await run.wait(0.8); await run.until("\(name): and those that are not in the book") { tools.hasAllThumbs }; await run.wait(0.2); run.shot("\(name)-0e-not-in-the-book")
    if run.window?.isKeyWindow == true { await run.press(run.photoNotInTheBook, "a photo that is not in the book") } else {
        print("the click in the side bar was left out: SwiftUI only takes a tap while the app is in front")
        tools.use(browser.photos.first { model.year.page(of: $0.id) == nil }!)
    }
    await run.settle()
    let new = stage.focused.photo?.photo
    run.expect("\(name): a click replaces the photo", model.year.page(of: old.id) == nil && new != old.id && model.year.page(page.id)?.placed.contains { $0.id == new } == true && model.year.page(page.id)?.placed.count == page.placed.count)
    run.shot("\(name)-0f-replaced")
    await undo(run, "\(name): replacing a photo", to: before)
    if run.window?.isKeyWindow == true, let from = run.photoNotInTheBook, let to = stage.rect(of: .page(spread.right!.id)) {
        await run.realDrag(from: from.middle, to: CGPoint(x: to.minX + 14, y: to.midY)) { run.shot("\(name)-0g-dragged") }
        await run.settle()
        run.expect("\(name): a photo dragged out of the side bar is on the page", model.year.page(spread.right!.id)!.placed.contains { photo in !before.pages.contains { $0.placed.contains { $0.id == photo.id } } })
        await undo(run, "\(name): the drag from the side bar", to: before)
    } else { print("the drag from the side bar was left out: SwiftUI only takes it while the app is in front") }
    browser.onlyNew = false; browser.choose(.chapter(7))
    // Out of the side bar and back into it: what runs on under it is not meant.
    let bar = CGPoint(x: stage.size.width + stage.inset / 2, y: stage.window.height / 2)
    tools.pickUp(old, at: bar); stage.moveDrag(to: CGPoint(x: bar.x, y: bar.y + 40)); await run.wait(0.4); run.shot("\(name)-0i-over-the-side-bar")
    run.expect("\(name): over the side bar a drop would do nothing", stage.drag != nil && stage.drag?.goal == nil)
    run.expect("\(name): the photo in the hand is seen above the side bar", stage.carried?.photo.id == old.id)
    await run.real("\(name)-0j-over-the-side-bar-real")
    stage.drop(); await run.settle(); run.expect("\(name): and does nothing", model.year.isLike(before))
    run.press("\u{1b}", code: 53); await run.settle()
    run.expect("\(name): Escape folds the side bar", tools.open == nil && stage.inset == 0 && stage.focused.isClose)
    await run.wait(0.4); stage.select(nil, page: nil); await run.settle()
    if kind == .flow { await rows(run, tools) } else { await byHand(run, tools) }
}

/// A photo in Flow's rows, where no page is shown: looked at closely, and led to its page.
@MainActor private func rows(_ run: CheckRun, _ tools: Tools) async {
    let model = run.model, stage = run.stage
    guard let flow = stage.placement as? FlowPlacement, let page = model.year.spreads.first(where: { $0.month == 7 && $0.left!.placed.count > 1 })?.left else { return run.expect("Flow has July", false) }
    flow.morph(to: 0, stage: stage); await run.settle(); stage.fly(to: .spread(page.id)); await run.settle()
    guard let spot = stage.scene.photos.first(where: { $0.home == .page(page.id) }) else { return run.expect("the photo is in the rows", false) }
    stage.select(spot.id, page: page.id); run.press(" "); await run.settle(); await run.wait(0.4); run.shot("Flow-0j-closer-in-the-rows")
    run.expect("Space looks closer in the rows", tools.closer == spot.id && stage.camera.morph == 0)
    run.press(" "); await run.settle()
    run.expect("no double page is moved from here", tools.openSpread == nil)
    tools.showOnItsPage(spot.photo); await run.settle(); await run.wait(0.4); run.shot("Flow-0k-on-its-page")
    run.expect("the photo leads to its page", stage.camera.morph == 1 && stage.focused.photo == spot.id && stage.focused.page == page.id)
    stage.select(nil, page: nil); await run.settle()
}

/// What is refused while pages are made, a month that begins with an empty page, and a double page as a whole.
@MainActor private func byHand(_ run: CheckRun, _ tools: Tools) async {
    let model = run.model, stage = run.stage, before = model.year, spread = before.spreads.first { $0.month == 7 }!
    stage.fly(to: .spread(spread.id)); await run.settle(); stage.select(nil, page: spread.left!.id)
    model.fill(7); tools.type(.title(spread.left!.id)); model.cancelFill(7)  // the word about it stays for a moment
    run.expect("nothing is typed on pages that are being made", tools.typing == nil && stage.notice != nil)
    await run.wait(0.5); run.shot("Canvas-0l-being-made"); await run.dark(true); run.shot("Canvas-0l-being-made-dark"); await run.dark(false)
    await run.until("the word goes again", within: 6) { stage.notice == nil }
    tools.addSpread(after: spread.id); await run.settle(); await run.wait(0.4); run.shot("Canvas-0m-empty-double-page")
    run.expect("the pages behind it still face each other", model.year.spreads.map(\.id).filter { id in before.spreads.contains { $0.id == id } } == before.spreads.map(\.id) && stage.focused.isClose)
    tools.removeSpread(tools.openSpread); await run.settle()
    await undo(run, "an empty double page", to: before, steps: 0)
    model.undo(); model.undo(); await run.settle()
    guard let month = before.numbers.first(where: { tools.canBegin($0) && (model.loose[$0]?.count ?? 0) > 2 }) else { return run.expect("there is a month without pages", false) }
    tools.begin(month); await run.settle(); await run.wait(0.4); run.shot("Canvas-0n-first-page")
    run.expect("a month begins with one empty page, its photos in the tray", model.year.month(month)?.pages.count == 1 && tools.page?.id == model.year.month(month)?.pages[0].id && model.year.month(month)?.aside.isEmpty == false && model.late[month] == nil)
    await undo(run, "the first page", to: before)
    stage.fly(to: .spread(spread.id)); await run.settle(); stage.select(nil, page: nil)
}

@MainActor private func photoAndPage(_ run: CheckRun, _ tools: Tools, _ kind: ViewKind) async {
    let model = run.model, stage = run.stage, name = kind.name
    let july = model.year.spreads.filter { $0.month == 7 }, spread = july.first { $0.left!.placed.count > 2 && $0.right!.placed.count > 2 }!, page = spread.right!
    stage.fly(to: .spread(spread.id)); await run.settle()
    let before = model.year, photo = page.placed[1]
    func spot() -> PhotoSpot { stage.scene.photos.first { $0.photo.id == photo.id && $0.home == .page(page.id) }! }
    func middle() -> CGPoint { stage.rect(of: .photo(spot().id))!.middle }

    // The crop: by hand, with the wheel, with the slider; kept and taken back.
    run.realClick(middle()); await run.wait(0.4)
    run.shot("\(name)-1-photo")
    run.expect("\(name): the photo's control is there", run.control("Choose Visible Part") != nil)
    run.realClick(middle(), count: 1); run.realClick(middle(), count: 2); await run.wait(0.3)
    run.expect("\(name): a double-click starts the crop", tools.cropping != nil)
    let start = middle()
    for _ in 0..<12 { run.realScroll(14, at: start); await run.wait(0.012) }
    await run.wait(0.3); run.shot("\(name)-2-crop")
    let zoom = tools.cropping?.placed.focus?.zoom ?? 0
    run.expect("\(name): scrolling zooms", zoom > 1.5 && zoom < 4)
    await run.frames("\(name): moving the photo in its frame") { await run.realDrag(from: start, to: CGPoint(x: start.x + 60, y: start.y + 30)) }
    run.shot("\(name)-3-crop-moved")
    let held = tools.cropping?.placed.focus
    run.expect("\(name): the book waits for the end of the crop", model.year.isLike(before))
    run.press("\u{1b}"); await run.wait(0.3)
    run.expect("\(name): Escape takes the crop back", tools.cropping == nil && model.year.isLike(before) && stage.focused.photo != nil)
    tools.zoomCrop(to: 2); tools.moveCrop(by: CGSize(width: 40, height: -20)); await run.wait(0.2)
    run.press("\r"); await run.settle()
    run.expect("\(name): Return keeps it", model.year.page(page.id)!.placed[1].focus?.zoom == 2 && held?.zoom == zoom)
    run.shot("\(name)-4-cropped")
    await undo(run, "\(name): the crop", to: before)

    // The same with the bar's own buttons, and the visible part handed back to the app.
    func focus() -> Focus? { model.year.page(page.id)?.placed.first { $0.id == photo.id }?.focus }
    stage.select(spot().id, page: page.id); await run.wait(0.4)
    await run.press(control: "Choose Visible Part"); await run.wait(0.8)
    run.expect("\(name): the bar has Cancel and Done, and nothing that takes the photo away", run.control("Cancel") != nil && run.control("Done") != nil && run.control("Take off the Page") == nil && run.control("Replace") == nil)
    tools.zoomCrop(to: 1.7); await run.wait(0.4); run.shot("\(name)-4a-crop-bar")
    await run.press(control: "Cancel"); await run.settle()
    run.expect("\(name): Cancel takes the crop back", tools.cropping == nil && model.year.isLike(before))
    await run.press(control: "Choose Visible Part"); await run.wait(0.4); tools.zoomCrop(to: 1.7); await run.wait(0.2)
    await run.press(control: "Done"); await run.settle()
    run.expect("\(name): Done keeps it", tools.cropping == nil && focus()?.zoom == 1.7)
    await run.press(control: "Choose Visible Part"); await run.wait(0.4)
    await run.press(control: "Back to the automatic part"); await run.settle(); run.shot("\(name)-4b-crop-reset")
    await run.press(control: "Done"); await run.settle()
    run.expect("\(name): Reset hands the visible part back to the app", tools.cropping == nil && focus() == nil && model.year.isLike(before))
    model.undo(); model.undo(); await run.settle()
    run.expect("\(name): the buttons of the crop made two steps", model.year.isLike(before))

    // Layouts: shown on the page while the pointer is on them, kept with a click.
    stage.select(spot().id, page: page.id); await run.wait(0.4)
    run.shot("\(name)-5a-photo")
    await run.frames("\(name): the side bar unfolds") { await run.press(control: "Layouts"); await run.wait(0.12); run.shot("\(name)-5b-unfolding"); await run.settle() }
    await run.wait(0.6)
    run.expect("\(name): layouts are there", run.control("Automatic") != nil && run.control("Layout 2") != nil)
    run.shot("\(name)-5-layouts")
    let templates = LayoutTemplate.all(for: page.placed.count), other = templates[2], was = spot().place.rect
    await run.frames("\(name): trying a layout on") { tools.hover(.layout(other), true); await run.wait(0.15); run.shot("\(name)-6-layout-on-its-way"); await run.settle() }
    run.expect("\(name): a layout under the pointer shows on the page", spot().place.rect != was && model.year.isLike(before))
    let paper = tools.trial?.result.pages.first { $0.id == page.id }.map { tried in tried.placed.indices.filter { tried.edge(of: $0) > 0 }.count }
    run.expect("\(name): with the paper around photos that lie over others", stage.scene.photos.filter { $0.home == .page(page.id) && $0.edge != nil }.count == paper)
    run.shot("\(name)-6-layout-tried")
    tools.hover(.layout(other), false); await run.settle()
    run.expect("\(name): and goes back", spot().place.rect == was && model.year.isLike(before))
    await run.press(control: "Layout 3"); await run.settle()
    run.expect("\(name): a click keeps it", model.year.page(page.id)?.template == other.id)
    await run.press(control: "Automatic"); await run.settle()
    run.expect("\(name): Automatic brings the same page back", model.year.isLike(before))
    model.undo(); await run.settle(); run.expect("\(name): undo goes back to the layout", model.year.page(page.id)?.template == other.id)
    await undo(run, "\(name): the layouts", to: before)

    // Borders and looks.
    tools.hover(.border(.wide), true); await run.settle(); run.shot("\(name)-7-border-tried")
    run.expect("\(name): a border is only tried on", model.year.isLike(before))
    tools.hover(.border(.wide), false)
    await run.press(control: "No Border"); await run.settle()
    run.expect("\(name): the border is off", model.year.page(page.id)?.border == Page.Border.none && !model.year.page(page.id)!.needsLayout)
    await undo(run, "\(name): the border", to: before)
    // "Looks" stands at the top of the window too.
    await run.press(run.controls { $0 == "Looks" }.max { $0.minY < $1.minY }, "Looks in the side bar"); await run.wait(0.5)
    run.expect("\(name): the side bar's Looks are there", tools.open == .colours)
    tools.hover(.look(.forest), true); await run.settle(); run.shot("\(name)-8-look-page")
    tools.hover(.look(.forest), false)
    tools.scope = .month
    await run.frames("\(name): a look for the month") { tools.hover(.look(.warm), true); await run.settle() }
    run.shot("\(name)-9-look-month")
    run.expect("\(name): a look is only tried on", model.year.isLike(before) && stage.page(spread.left!.id)?.paper == Look.warm.paper)
    tools.hover(.look(.warm), false)
    await run.press(control: "Night"); await run.settle()
    run.expect("\(name): the whole month is dark", model.year.month(7)!.pages.allSatisfy { $0.look == .night } && !model.year.pages.contains(where: \.needsLayout))
    await run.dark(true); run.shot("\(name)-10-night-dark"); await run.dark(false)
    await undo(run, "\(name): the look", to: before)
    tools.scope = .book; tools.keep(.look(.sky)); await run.settle()
    run.expect("\(name): the whole book is blue", model.year.pages.allSatisfy { $0.appearance == .sky } && model.year.cover.look == .sky)
    await undo(run, "\(name): the book's look", to: before)
    tools.scope = .page

    // The looks from the top of the window, from far away and close.
    stage.fly(to: .all); await run.settle(); await run.wait(0.4)
    if kind == .flow { tools.show(nil); await run.settle() }  // its start is the cover, which is close
    run.expect("\(name): far away there is no side bar", tools.open == nil && stage.inset == 0)
    func top() -> CGRect? { run.controls { $0 == "Looks" }.min { $0.minY < $1.minY } }
    await run.press(top(), "Looks at the top"); await run.settle(); await run.wait(0.4)
    run.expect("\(name): the looks open for the whole book", stage.focused.isClose && tools.open == .colours && tools.scope == .book && run.control("Forest") != nil)
    run.shot("\(name)-9b-looks-from-afar")
    await run.press(top(), "Looks at the top"); await run.wait(0.4)
    run.expect("\(name): and close again", tools.open == nil && run.control("Forest") == nil && tools.scope == .page)
    stage.fly(to: .spread(spread.id)); await run.settle()

    // Another view keeps the photo.
    stage.select(spot().id, page: page.id)
    for other in [ViewKind.live, .book] {
        stage.show(other); await run.settle(); await run.wait(0.3); run.shot("\(name)-9c-selected-in-\(other.name)")
        run.expect("\(name): \(other.name) has the same photo selected", stage.focused.photo == spot().id && stage.focused.page == page.id && run.control("Choose Visible Part") != nil)
    }
    stage.show(kind); await run.settle(); stage.fly(to: .spread(spread.id)); await run.settle()

    // Moving a page, taking a photo off.
    stage.select(nil, page: page.id); tools.movePage(1); await run.settle()
    run.expect("\(name): the page moved on and is still selected", model.year.month(7)!.pages.firstIndex { $0.id == page.id } == before.month(7)!.pages.firstIndex { $0.id == page.id }! + 1 && tools.page?.id == page.id && stage.focused.isClose)
    await undo(run, "\(name): moving a page", to: before)
    stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(nil, page: page.id); tools.addPage(); await run.settle()
    run.expect("\(name): there is an empty page", model.year.month(7)!.pages.count == before.month(7)!.pages.count + 1)
    stage.select(nil, page: page.id); await run.wait(0.3)
    tools.removePage(); await run.settle()
    run.expect("\(name): the page is gone, its photos are loose", model.year.page(page.id) == nil && page.placed.allSatisfy { p in model.loose[7]!.contains { $0.id == p.id } })
    await undo(run, "\(name): the pages", to: before, steps: 2)
    stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(spot().id, page: page.id); await run.wait(0.4)
    await run.press(control: "Take off the Page"); await run.settle()
    run.expect("\(name): the photo is loose", model.year.page(of: photo.id) == nil)
    if let loose = stage.scene.photos.first(where: { $0.photo.id == photo.id }) {
        if kind == .flow {  // there it lies under the pages with the photo taken closest to it, which need not be those it came from
            let y = stage.rect(of: .photo(loose.id))?.minY ?? 0
            func away(_ spread: Spread) -> Double { stage.rect(of: .spread(spread.id)).map { abs(y - $0.maxY) } ?? .infinity }
            stage.fly(to: .spread(july.min { away($0) < away($1) }!.id)); await run.settle()
        }
        stage.select(loose.id, page: nil); await run.wait(0.4); run.shot("\(name)-11-loose")
        await run.press(control: "Put on Page"); await run.settle()
        run.expect("\(name): and back on a page", model.year.page(of: photo.id) != nil)
    }
    await undo(run, "\(name): off and on", to: before, steps: 2)

    // The keyboard goes everywhere.
    stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(nil, page: nil)
    run.press("\t", code: 48); let first = stage.focused
    run.press("\t", code: 48); let second = stage.focused
    run.expect("\(name): Tab goes from the page to its photo", first.page == spread.left!.id && first.photo == nil && second.photo != nil)
    let corner = stage.rect(of: .page(page.id))!
    run.realClick(CGPoint(x: corner.maxX - 6, y: corner.maxY - 6)); await run.wait(0.4)
    run.expect("\(name): a click on the paper selects the page", stage.focused.page == page.id && stage.focused.photo == nil && run.control("Layouts") != nil)
    await run.dark(true); run.shot("\(name)-12-page-dark")
    stage.select(spot().id, page: page.id); await run.wait(0.4); run.shot("\(name)-13-photo-dark")
    tools.zoomCrop(to: 2.2); await run.wait(0.4); run.shot("\(name)-14-crop-dark"); run.press("\u{1b}")
    await run.dark(false)
    stage.select(nil, page: nil)
}

@MainActor private func words(_ run: CheckRun, _ tools: Tools, _ kind: ViewKind) async {
    let model = run.model, stage = run.stage, name = kind.name
    let july = model.year.spreads.filter { $0.month == 7 }, page = july[0].left!, plain = july.flatMap { [$0.left!, $0.right!] }.first { $0.title.isEmpty && $0.placed.count > 1 }!
    stage.fly(to: .spread(july[0].id)); await run.settle()
    let before = model.year
    func type(_ text: String) async { for letter in text { (run.window?.firstResponder as? NSTextView)?.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)); await run.wait(0.03) } }

    // A click on the title, at the end of its letters.
    let box = tools.box(.title(page.id))!
    tools.hands.point(at: box.middle); await run.wait(0.1); run.shot("\(name)-20-pointing-at-title"); tools.hands.point(at: nil)
    run.realClick(CGPoint(x: box.maxX - 1, y: box.midY)); await run.wait(0.4)
    run.expect("\(name): a click starts typing", tools.typing == .title(page.id) && run.window?.firstResponder is NSTextView)
    run.shot("\(name)-21-title")
    run.expect("\(name): the letters stay where they were", tools.box(.title(page.id)) == box)
    await run.frames("\(name): typing") { await type(" in the mountains, by the lake") }
    await run.settle(); run.shot("\(name)-22-typed")
    run.expect("\(name): the title is in the book", model.year.page(page.id)?.title == page.title + " in the mountains, by the lake")
    let typed = tools.box(.title(page.id))!
    (run.window?.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:))); await run.settle()
    await run.until("\(name): the page is arranged") { !model.year.page(page.id)!.needsLayout }
    run.expect("\(name): the typing is over", tools.typing == nil && abs(tools.box(.title(page.id))!.minY - typed.minY) < 0.5 && abs(tools.box(.title(page.id))!.width - typed.width) < 0.5)
    run.shot("\(name)-23-title-done")
    await undo(run, "\(name): the typing", to: before)

    // A page without words gets a title and a text.
    let spread = july.first { $0.left?.id == plain.id || $0.right?.id == plain.id }!
    stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(nil, page: plain.id); await run.wait(0.4)
    let clean = model.year
    await run.press(control: "Text"); await run.settle(); await run.press(control: "Add Title"); await run.settle(); run.shot("\(name)-24-new-title")
    run.expect("\(name): nothing is in the book before the first letter", model.year.isLike(clean) && tools.typing == .title(plain.id))
    await type("Über den Pass"); await run.wait(0.1); run.shot("\(name)-25-new-title-typed"); await run.settle()
    tools.keep(.text(.title(plain.id), .size(44))); await run.settle(); run.shot("\(name)-26-large-title")
    tools.type(.text(plain.id)); await run.settle()
    await type("A long way up, and a longer way down.\nWe were tired and happy."); await run.settle(); run.shot("\(name)-27-text")
    run.expect("\(name): title and text are in the book", model.year.page(plain.id)?.title == "Über den Pass" && model.year.page(plain.id)?.text.hasSuffix("happy.") == true && model.year.page(plain.id)?.titleStyle?.size == 44)
    (run.window?.firstResponder as? NSTextView)?.insertText(String(repeating: " And so on, and on, and on, up and down the hills.", count: 110), replacementRange: NSRange(location: NSNotFound, length: 0))
    await run.settle(); run.shot("\(name)-28-too-long")
    run.expect("\(name): a text that does not fit says so", tools.isCut(.text(plain.id)))
    tools.endTyping(); await run.settle(); await run.wait(0.3); run.shot("\(name)-29-too-long-not-typed")
    await undo(run, "\(name): title, size, text and what was pasted into it", to: clean, steps: 4)
    if kind != .flow {  // there several double pages are open at once
        tools.type(.title(plain.id)); await run.settle(); stage.step(model.year.spreads.last?.id == spread.id ? -1 : 1); await run.settle()
        run.expect("\(name): the typing ends when its page is turned away", tools.typing == nil && run.window?.firstResponder === stage.view)
        stage.fly(to: .spread(spread.id)); await run.settle()
    }
    // Red dots under what macOS does not know. Its service answers when it likes, so only the picture tells.
    stage.select(nil, page: plain.id); tools.type(.text(plain.id)); await run.settle()
    await type("We were tierd and happpy"); await type(" at last"); await run.wait(1.5); run.shot("\(name)-29b-spelling")
    tools.endTyping(); await run.settle(); await undo(run, "\(name): the misspelled words", to: clean)
    tools.show(nil); await run.settle()
    stage.select(nil, page: nil)
}

/// Every design of the cover, and the place of its title.
@MainActor private func designs(_ run: CheckRun, _ tools: Tools) async {
    let model = run.model, stage = run.stage, before = model.year, id = model.year.spreads[0].id
    stage.fly(to: .spread(id)); await run.settle()
    stage.select(nil, page: id); await run.wait(0.6)
    for design in Cover.Design.allCases.reversed() {  // from "Only the Photo" to words again
        tools.keep(.design(design)); let tab = design == .over || design == .photo ? Tools.Tab.text : .layouts; if tools.open != tab { tools.show(tab) }; await run.settle(); await run.wait(0.3); run.shot("Cover-\(design)")
        run.expect("\(design) has its words", tools.fields(of: tools.coverID).count == (design.hasWords ? 2 : 0) && (tools.line(.coverTitle) != nil) == design.hasWords)
    }
    tools.keep(.design(.over)); if tools.open != .layouts { tools.show(.layouts) }; await run.settle(); await run.wait(0.3)
    await run.press(control: "Title at the Bottom"); await run.settle(); run.shot("Cover-title-below")
    run.expect("the title goes to the bottom", model.year.cover.titlePlace == .bottom)
    await undo(run, "the designs", to: before, steps: 2)  // the last of the designs was the first one again
}

@MainActor private func cover(_ run: CheckRun, _ tools: Tools, _ kind: ViewKind) async {
    let model = run.model, stage = run.stage, name = kind.name, before = model.year, id = model.year.spreads[0].id
    stage.fly(to: .spread(id)); await run.settle()
    stage.select(nil, page: id); await run.wait(0.6); run.shot("\(name)-30-cover")
    tools.hover(.design(.framed), true); await run.settle(); run.shot("\(name)-31-design-tried")
    run.expect("\(name): a design is only tried on", model.year.isLike(before))
    tools.hover(.design(.framed), false)
    tools.show(.layouts); await run.settle(); await run.wait(0.4); run.shot("\(name)-31b-designs")
    await run.press(control: "Framed"); await run.settle()
    tools.show(.photos); await run.settle(); await run.wait(0.8); run.shot("\(name)-32-cover-photos")
    let photo = model.year.month(7)!.pages[3].placed[0].photo
    tools.keep(.photo(photo)); await run.settle()
    run.expect("\(name): design and photo are in the book", model.year.cover.design == .framed && model.year.cover.front?.photo == photo)
    tools.show(nil); await run.settle()
    tools.type(.subtitle); await run.settle()
    (run.window?.firstResponder as? NSTextView)?.insertText("Mountains and lakes", replacementRange: NSRange(location: NSNotFound, length: 0)); await run.settle(); run.shot("\(name)-33-subtitle")
    tools.endTyping()
    await run.frames("\(name): opening the cover") { tools.openCover(true); await run.wait(0.12); run.shot("\(name)-34-opening"); await run.settle() }
    if let back = stage.rect(of: .page(Tools.backID))?.middle {
        let front = model.year.cover.front
        tools.pickUp(model.year.month(7)!.pages[2].placed[0].photo, at: CGPoint(x: back.x + 60, y: back.y)); stage.moveDrag(to: back); await run.wait(0.5); run.shot("\(name)-34a-onto-the-back")
        run.expect("\(name): a photo held over the back is meant for the back", stage.drag?.goal == .cover(.back) && model.year.cover.front == front)
        stage.cancelDrag(); await run.settle()
    } else { run.expect("\(name): the back is in sight", false) }
    stage.select(nil, page: Tools.backID); tools.show(.layouts); await run.settle(); await run.wait(0.4); run.shot("\(name)-34b-empty-back"); tools.show(nil); await run.settle()
    tools.keep(.photo(model.year.month(7)!.pages[2].placed[0].photo)); await run.settle()
    tools.type(.back); await run.settle()
    (run.window?.firstResponder as? NSTextView)?.insertText("A year outside.", replacementRange: NSRange(location: NSNotFound, length: 0)); await run.settle(); run.shot("\(name)-35-back")
    run.expect("\(name): the side bar has one word for spine and back", run.control("Spine and Back") != nil)
    tools.type(.spine); await run.settle(); run.shot("\(name)-36-spine")
    tools.endTyping()
    run.expect("\(name): subtitle and back are in the book", model.year.cover.subtitle == "Mountains and lakes" && model.year.cover.text == "A year outside." && model.year.cover.back != nil)
    if let back = stage.scene.photos.first(where: { $0.home == .cover(.back) }) {
        run.realClick(stage.camera.toScreen(back.place.rect, stage.size).middle); await run.wait(0.4)
        tools.zoomCrop(to: 1.8); await run.wait(0.4); run.shot("\(name)-37-back-crop"); run.press("\r"); await run.settle()
        run.expect("\(name): the photo on the back is cropped", model.year.cover.back?.focus?.zoom == 1.8)
    } else { run.expect("\(name): the back has a photo", false) }
    await run.dark(true); run.shot("\(name)-38-open-dark"); await run.dark(false)
    await undo(run, "\(name): the cover", to: before, steps: 6)
    stage.select(nil, page: nil); stage.back(); await run.settle()
}

@MainActor private func tray(_ run: CheckRun, _ tools: Tools) async {
    let model = run.model, stage = run.stage, before = model.year
    stage.show(.book); stage.fly(to: .spread(model.year.spreads.first { $0.month == 7 }!.id)); await run.settle()
    // On the controls, or everything but the book would leave.
    stage.view.point(to: CGPoint(x: 330, y: 884)); await run.wait(0.3)
    run.shot("Book-40-pile"); tools.isTrayOpen = true; await run.wait(0.8); run.shot("Book-41-tray")
    run.expect("the open tray is on one line with the bar", run.photoInTheTray.map { $0.minY >= stage.size.height - 66 && $0.maxY <= stage.size.height - 20 } == true)
    if let photo = model.loose[7]?.first {
        tools.lookCloser(at: photo); await run.settle(); await run.wait(0.4); run.shot("Book-41b-tray-closer")
        run.expect("a waiting photo is looked at before it goes on the page", tools.closer != nil && model.year.isLike(before))
        tools.endCloser(); await run.settle()
        tools.putOnPage(photo); await run.settle()
        run.expect("a loose photo from the tray is on the page", model.year.page(of: photo.id) != nil)
        run.shot("Book-42-photo")
        run.expect("the open tray ends before the view switch", stage.barWidth > 100 && run.photoInTheTray.map { $0.minX >= (stage.size.width + stage.barWidth) / 2 } == true)
        await undo(run, "the tray", to: before)
        await run.wait(0.5)
        // By hand, from the tray onto the right page.
        guard let from = run.photoInTheTray, let page = model.year.spreads.first(where: { $0.month == 7 })?.right, let to = stage.rect(of: .page(page.id)) else { return run.expect("the tray and the page are there", false) }
        if run.window?.isKeyWindow == true {
            await run.realDrag(from: from.middle, to: CGPoint(x: to.midX, y: to.maxY - 14)) { run.shot("Book-43-dragged") }
            await run.settle(); run.shot("Book-44-dropped")
            run.expect("a photo dragged from the tray is on the page", model.year.page(page.id)!.placed.count == page.placed.count + 1 || model.year.page(of: photo.id)?.id == page.id)
            await undo(run, "the drag from the tray", to: before)
        } else { print("the drag from the tray was left out: SwiftUI only takes it while the app is in front") }
        // Little room beside the page.
        tools.isTrayOpen = false; stage.select(nil, page: page.id); await run.wait(0.8); run.shot("Book-45-page")
        await run.frames("Book: the side bar unfolds") { tools.show(.colours); await run.wait(0.12); run.shot("Book-46a-unfolding"); await run.settle() }
        await run.wait(0.4); run.shot("Book-46-look"); tools.show(nil); await run.settle()
        tools.type(.title(page.id)); await run.settle(); await run.wait(0.5); run.shot("Book-47-title"); tools.endTyping()
        // Hardly any room: Live fills the window.
        // Where the pointer was for Book lie photos in Live, and one under it shows its double page.
        stage.show(.live); stage.view.point(to: nil); await run.settle(); stage.select(nil, page: page.id); await run.wait(0.6); run.shot("Live-48-page")
        await run.frames("Live: the side bar unfolds") { tools.show(.photos); await run.settle() }
        await run.wait(0.6); run.shot("Live-49-photos"); tools.show(nil); await run.settle()
    } else { run.expect("July has loose photos", false) }
}


extension CheckRun {
    /// Sends mouse events the way macOS does.
    func mouse(_ type: NSEvent.EventType, _ p: CGPoint, count: Int = 1) {
        guard let window, let event = NSEvent.mouseEvent(with: type, location: stage.view.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1) else { return }
        window.sendEvent(event)
    }
    func realClick(_ p: CGPoint, count: Int) { mouse(.leftMouseDown, p, count: count); mouse(.leftMouseUp, p, count: count) }
    func realDrag(from a: CGPoint, to b: CGPoint, meanwhile: () -> Void = {}) async {
        mouse(.leftMouseDown, a)
        for i in 1...30 { mouse(.leftMouseDragged, CGPoint(x: mix(a.x, b.x, Double(i) / 30), y: mix(a.y, b.y, Double(i) / 30))); await wait(0.012) }
        await wait(0.3); meanwhile()
        mouse(.leftMouseUp, b)
    }
    func realScroll(_ dy: Int32, at p: CGPoint) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0) else { return }
        let at = stage.view.convert(p, to: nil)
        event.location = CGPoint(x: at.x, y: (NSScreen.screens.first?.frame.height ?? 0) - at.y)
        if let event = NSEvent(cgEvent: event) { stage.view.hitTest(stage.view.convert(p, to: stage.view.superview))?.scrollWheel(with: event) }
    }

    /// Where the controls with these names are, found the way VoiceOver finds them.
    func controls(_ isWanted: (String) -> Bool) -> [CGRect] {
        guard let window, let content = window.contentView else { return [] }
        // SwiftUI's elements have the methods of NSAccessibilityProtocol without saying so.
        func value(_ element: NSObject, _ key: String) -> Any? { element.responds(to: Selector((key))) ? element.value(forKey: key) : nil }
        var found: [CGRect] = []
        func search(_ element: Any, _ depth: Int) {
            guard depth < 40, let element = element as? NSObject, !(element is StageView) else { return }
            if let name = value(element, "accessibilityLabel") as? String, isWanted(name), let frame = value(element, "accessibilityFrame") as? CGRect { found.append(stage.view.convert(window.convertFromScreen(frame), from: nil)) }
            (value(element, "accessibilityChildren") as? [Any])?.forEach { search($0, depth + 1) }
        }
        search(content, 0)
        return found
    }
    func control(_ name: String) -> CGRect? { controls { $0 == name }.first }
    /// What a list in the side bar holds begins where the controls above it do, but for the air around a small page.
    func inLine(_ what: String, _ name: String, with above: String) {
        guard let one = control(name), let other = control(above) else { return expect("\(what) “\(name)” and “\(above)” are there", false) }
        expect("\(what) stand in line with what is above: \(one.minX), \(other.minX)", (-1...8).contains(one.minX - other.minX))
    }
    /// The swatches and thumbnails on the tool strip keep their colours in `shot`, and the pointer over them its white edge.
    func keepSmallPictures() {
        smallPictures = { self.controls { name in ["Photo, ", "Foto, ", "Fotka, "].contains { name.hasPrefix($0) } } + self.controls { $0.hasPrefix("Layout ") || $0.hasPrefix("Rozvržení ") || $0.hasPrefix("Photo ") || $0 == String(localized: "Photo in the tray") || smallNames.contains($0.replacing(", an extra", with: "")) }.map { $0.insetBy(dx: $0.height > 40 ? 4 : 0, dy: $0.height > 40 ? 4 : 0) }.filter { $0.height > 34 } }
    }
    /// Clicks a control through the window. A control that has only just come is waited for a moment, as a hand would;
    /// one that never comes is said together with what is there, which mostly tells why.
    func press(control name: String) async {
        let end = CACurrentMediaTime() + (Self.isSlow ? 6 : 1.5)
        while control(name) == nil, CACurrentMediaTime() < end { await wait(0.05) }
        if control(name) == nil {
            var names: [String] = []
            _ = controls { name in if !name.isEmpty, !names.contains(name) { names.append(name) }; return false }
            print("\(clock)no “\(name)” among: \(names.prefix(60).joined(separator: " | "))")
        }
        await press(control(name), name)
    }
    func press(_ rect: CGRect?, _ name: String) async {
        guard let rect else { return expect("“\(name)” is there", false) }
        realClick(rect.middle); await wait(0.05)
    }
    /// In the side bar, where the date stands in its name. One that is scrolled away lies under the bar at the top: a click there met "Undo".
    var photoNotInTheBook: CGRect? {
        let top = control("Photos from")?.maxY ?? 0
        return controls { $0.hasPrefix("Photo, ") && $0.hasSuffix("not in the book") }.first { $0.minY > top && $0.maxY < stage.view.bounds.height }
    }
    /// The first one in the open tray of Book.
    var photoInTheTray: CGRect? { controls { $0.hasPrefix("Photo, ") && $0.hasSuffix(", in the tray") || $0 == "Photo in the tray" }.first }
}
#endif
