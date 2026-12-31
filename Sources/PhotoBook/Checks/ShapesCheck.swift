#if CHECKS
import AppKit
import BookCore

/// Run with ./check.sh Shapes: a landscape and a portrait book, chosen under the page counter, in all four views, in the hand, in the side
/// bar, and back to square; the printers and sizes for a new book, and an older book for CEWE, whose sizes somebody has to type in.
@MainActor func shapesCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage
    let months = [7, 3]
    for month in months where model.year.month(month) == nil { model.fill(month) }
    await run.until("two months are filled", within: 45) { model.fills.isEmpty && months.allSatisfy { model.year.month($0) != nil } }
    await run.settle()
    let square = model.year, part = ProcessInfo.processInfo.environment["PB_PART"]
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))  // so that SwiftUI names its controls
    run.keepSmallPictures()
    await run.dark(false)
    if part == "New" { await newBook(run) } else if part == "Sizes" { await sizes(run) } else {
        await shape(run, part == "Portrait" ? .saal21x28 : .saal28x19)
        model.undo(); await run.settle()
        run.expect("one undo makes the book square again", model.year.isLike(square))
    }
    run.expect("no problem came up", model.problem == nil)
}

/// The sheet of a new book with the printers and their sizes, also in the smallest window; the same for a book without pages, and in the print check.
@MainActor private func newBook(_ run: CheckRun) async {
    let shelf = run.stage.shelf, model = run.model, desk = run.stage.desk
    // `real`: `shot` paints the light ground of these panels as ink, and the buttons on the stage over them.
    func both(_ name: String) async { await run.real(name); await run.dark(true); await run.real(name + "-dark"); await run.dark(false) }
    func resize(_ width: Double, _ height: Double) async { run.window?.setContentSize(CGSize(width: width, height: height)); await run.settle() }
    shelf.unfolded = Set(model.folders.prefix(1).map(\.id)); shelf.open(); await run.wait(0.5)
    if let first = model.folders.first?.albums.first { shelf.pick(first) }
    await run.until("the photos are counted") { shelf.canMake }
    await run.real("new-1-book")
    await run.press(control: PrintProduct.Shape.landscape.name); await run.wait(0.2)
    run.expect("the new book will be landscape, for a printer chosen later", shelf.shape == .landscape && shelf.size == nil)
    await both("new-2-landscape")

    await run.press(control: "Print With"); await run.wait(0.5)
    run.expect("the printers are there", shelf.isChoosingSize && run.control("Decide Later") != nil && run.control("CEWE") != nil && run.control("Lulu") != nil)
    await both("new-3-printers")
    await run.press(control: "CEWE"); await run.wait(0.5); await both("new-4-cewe")
    await resize(820, 560); await run.real("new-6-small-window"); await resize(1440, 900)
    await run.press(control: "CEWE"); await run.wait(0.5); await run.press(control: "Bookfactory"); await run.wait(0.5); await run.real("new-5-bookfactory")
    run.expect("another printer opens", run.control(PrintProduct.bookfactoryJumbo.called.withTimes) != nil); await resize(820, 560)
    shelf.showForm(); await run.wait(0.5); await run.real("new-7-small-window-form")
    if let first = model.folders.first.flatMap({ run.control($0.name) }), let length = run.control("Automatic") {
        run.expect("an album is in sight over the number of pages: \(length.minY - first.minY) points", length.minY - first.minY > 40)
    } else { run.expect("the albums and the number of pages are there", false) }
    run.expect("the button is in the window", run.control("Make Book").map { $0.maxY < run.stage.size.height - 8 } == true)
    await resize(1440, 900)
    shelf.chooseSize(); await run.wait(0.5); await run.press(control: "CEWE"); await run.wait(0.5)
    await run.press(control: PrintProduct.ceweLandscape.called.withTimes); await run.wait(0.5)
    run.expect("a click on a size chooses it and goes back to the form", shelf.size == .ceweLandscape && !shelf.isChoosingSize)
    await both("new-8-chosen")
    shelf.make(); await run.until("the new book is open") { model.year.own != nil && !shelf.isOpen }; await run.settle()
    run.expect("it is CEWE's", model.year.cover.format.product == .ceweLandscape && !model.canUndo)

    // Before the first page the size can be changed from the bar at the top.
    await run.press(control: "Size and Printer"); await run.wait(0.5); run.expect("the list opens under it", desk.panel == .sizes); await both("new-9-without-pages")
    desk.close(); await run.wait(0.3)
    for n in model.year.numbers.prefix(2) { model.fill(n) }
    await run.until("it is filled", within: 45) { model.fills.isEmpty }; await run.settle(); run.shot("new-10-filled")
    desk.toggle(); await run.wait(0.4); await run.press(control: "Print With"); await run.wait(0.5)
    run.expect("from the print check the same list", desk.panel == .sizes); await both("new-11-print-check")
    await resize(820, 560); await run.real("new-12-print-check-small-window"); await resize(1440, 900)
    desk.pick(.whiteWallStorySquare); await run.settle(); await run.real("new-13-another-printer")
    run.expect("the pages follow, and the check is back", desk.panel == .problems && model.year.tall == 1 && model.year.pages.allSatisfy { !$0.needsLayout })
}

/// As a book for CEWE was made before the app knew its sizes.
@MainActor func beginAsBefore(_ model: BookModel, _ product: PrintProduct) { model.edit { $0.cover.product = product.id; return $0.setSizes(nil) } }

/// An older book, which still asks for its sizes: a page that is not square has a sixth number.
@MainActor private func sizes(_ run: CheckRun) async {
    let model = run.model, desk = run.stage.desk
    // 32 pages, one of the numbers CEWE prints: it is only asked for sizes once that is right.
    model.edit { new in
        let rest = new.month(3).map { ($0.pages.count + 1) / 2 * 2 } ?? 0
        new.edit(month: 7) { book in
            while book.pages.count < 32 - rest { book.addPage(after: nil) }
            book.pages = Array(book.pages.prefix(32 - rest))
            for i in book.pages.indices where book.pages[i].placed.isEmpty { book.setText(book.pages[i].id, text: "A page for later") }
        }
        return []
    }
    beginAsBefore(model, .cewePortrait); await run.settle()
    await run.until("the sizes are asked for") { desk.problems.contains { $0.kind == .sizesNeeded } }
    desk.toggle(); await run.wait(0.5); await run.real("sizes-1"); await run.dark(true); await run.real("sizes-1-dark"); await run.dark(false)
    func fields(_ view: NSView?) -> [NSTextField] { (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? (view?.subviews.flatMap { fields($0) } ?? []) }
    // Made-up numbers of a likely size.
    let numbers = ["206", "284", "430", "292", "12", "14"], places = fields(run.window?.contentView).sorted { $0.convert($0.bounds, to: nil).minY > $1.convert($1.bounds, to: nil).minY }
    run.expect("there are six fields", places.count == numbers.count)
    for (field, text) in zip(places, numbers) { run.window?.makeFirstResponder(field); (run.window?.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)); await run.wait(0.1) }
    await run.until("typed in, they are kept with the book", within: 3) { model.year.cover.template == TemplateSizes(pages: 32, side: 206, height: 284, coverWidth: 430, coverHeight: 292, spine: 14, coverBleed: 12) }
    await run.settle(); await run.until("all pages have the new height") { !model.isArranging && abs(model.year.tall - 284.0 / 206) < 1e-9 && model.year.pages.allSatisfy { !$0.needsLayout } }
    await run.real("sizes-2-typed")
    run.window?.setContentSize(CGSize(width: 820, height: 560)); await run.settle(); await run.real("sizes-3-small-window")
    run.expect("the button is in the window", run.control("Save for Printing…").map { $0.maxY < run.stage.size.height } == true)
    run.window?.setContentSize(CGSize(width: 1440, height: 900)); await run.settle()
    await run.press(control: "Use the Sizes the App Knows"); await run.settle()
    run.expect("with CEWE's own sizes there is nothing to type", !desk.format.isTyped && desk.canSave && abs(model.year.tall - 270.0 / 205) < 1e-9); await run.real("sizes-4-known")
    run.window?.setContentSize(CGSize(width: 1440, height: 900)); desk.close(); await run.settle()
}

@MainActor private func shape(_ run: CheckRun, _ product: PrintProduct) async {
    let model = run.model, stage = run.stage, tools = stage.tools as! Tools, name = product.shape.rawValue, before = model.year
    func shot(_ what: String) { run.shot("\(name)-\(what)") }
    func dark(_ what: String) async { await run.dark(true); shot(what + "-dark"); await run.dark(false) }
    guard let spreads = run.july(atLeast: 5) else { return }
    let some = spreads[3], aside = CGPoint(x: 330, y: 884)

    stage.show(.canvas); stage.fly(to: .all); await run.settle()
    let desk = stage.desk
    desk.toggle(); await run.wait(0.4); shot("00-square"); await dark("00-square")
    await run.press(control: product.shape.name); await run.wait(0.2); shot("00-changing"); await run.settle()
    run.expect("a click on the little page gives the same printer's book of this shape", desk.product == product)
    shot("00-chosen"); await dark("00-chosen"); desk.close(); await run.wait(0.4)
    run.expect("all pages have the shape, with the photos they had", model.year.pages.allSatisfy { $0.height == model.year.pageHeight && !$0.needsLayout } && model.year.pages.map { $0.placed.map(\.photo) } == before.pages.map { $0.placed.map(\.photo) })

    // Canvas.
    shot("01-canvas"); await dark("01-canvas")
    if product.shape == .landscape { run.expect("the buttons at all names say as much", Set(stage.view.pins.filter { $0.pin.side == .end && !$0.host.isHidden }.map(\.form)).count == 1) }
    stage.fly(to: .month(7)); await run.settle(); shot("02-month")
    stage.fly(to: .spread(some.id)); await run.settle(); shot("03-spread")
    run.expect("the spread is open", stage.focused.isClose && stage.focused.spread == some.id)
    stage.select(nil, page: some.right?.id ?? some.left?.id); tools.show(.layouts); await run.settle(); await run.wait(0.6); shot("04-layouts")
    tools.show(.colours); await run.settle(); await run.wait(0.4); shot("05-colours"); tools.show(nil)
    stage.select(nil, page: nil); await run.settle()

    // Flow.
    let flow = stage.placement(for: .flow) as! FlowPlacement
    stage.show(.flow); await run.settle(); shot("06-flow"); await dark("06-flow")
    flow.rail.point(to: flow.rail.bounds.height * 0.6); await run.wait(0.7); shot("07-scrubber"); flow.rail.point(to: nil)
    flow.morph(to: 0, stage: stage); await run.wait(0.35); shot("08-to-rows"); await run.settle()
    flow.morph(to: -1, stage: stage); await run.settle(); shot("09-wall")
    if let cell = stage.scene.photos.first(where: { $0.home.page == some.left?.id }) { stage.view.point(to: stage.camera.toScreen(cell.place.rect.middle, stage.size)); await run.settle(); shot("10-wall-pointing") }
    stage.view.point(to: aside); flow.morph(to: 1, stage: stage); await run.settle()

    // Live.
    stage.view.point(to: nil)  // over the grid it would open the small preview
    stage.show(.live); stage.fly(to: .spread(some.id)); await run.settle(); await run.wait(0.4); shot("11-live"); await dark("11-live")
    let live = stage.placement(for: .live) as! LivePlacement, left = live.frame(stage.size).page
    stage.step(1); await run.wait(0.35); shot("12-live-turning"); await run.settle()
    if let far = stage.scene.photos.first(where: { $0.id.isInGrid && $0.place.rect.minY > stage.camera.y - 200 && $0.mark.book > 0 }) { stage.view.point(to: stage.camera.toScreen(far.place.rect.middle, stage.size)); await run.wait(0.6); shot("13-live-peek") }
    run.expect("the open pages have the shape", abs(left.height / left.width - model.year.tall) < 0.001)
    stage.view.point(to: aside)

    // Book, where the turner and the stage have to agree.
    let book = stage.placement(for: .book) as! BookPlacement, turner = book.turner
    func rest() async { stage.view.point(to: aside); await run.settle() }
    func corner(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: turner.shape.middle.x + x * turner.shape.side, y: turner.shape.middle.y + y * turner.shape.high) }
    stage.show(.book); stage.fly(to: .spread(some.id)); await rest(); await run.wait(0.4); shot("14-book"); await dark("14-book")
    await run.same("\(name), the whole window", turner, CGRect(origin: .zero, size: stage.size))
    stage.view.point(to: corner(0.95, 0.46)); await run.wait(0.7); shot("15-corner")
    run.expect("a corner rises to the pointer", turner.leaves.isPeeking)
    await rest()
    await run.drag(from: corner(0.98, 0.47), to: corner(0.4, 0.2)); await run.wait(0.3); shot("16-held"); await dark("16-held")
    run.release(at: corner(0.4, 0.2)); await rest()
    await run.drag(from: corner(0.98, -0.47), to: corner(-0.5, -0.3)); await run.wait(0.3); shot("17-held-above"); run.release(at: corner(-0.5, -0.3)); await rest()
    run.expect("let go late, it falls over", stage.focused.spread == spreads[4].id)
    stage.step(1); await run.wait(0.4); shot("18-turning"); await rest()
    book.strip.point(to: book.strip.bounds.width * 0.4); await run.wait(0.8); shot("19-strip"); book.strip.point(to: nil); await rest()
    for design in Cover.Design.allCases {
        let was = model.year.cover.design
        model.edit { $0.cover.design = design; return [] }
        book.open(0, stage); await run.wait(2); await rest(); stage.view.point(to: nil); await run.settle(); shot("20-closed-\(design.rawValue)")
        stage.select(nil, page: model.year.spreads[0].id); await rest(); shot("21-cover-\(design.rawValue)")
        await run.same("\(name), the cover \(design.rawValue)", turner, turner.shape.cover)
        stage.back(); await run.settle()
        if design != was { model.undo(); await run.settle() }
    }
    stage.step(1); for i in 1...3 { await run.wait(0.22); shot("22-opening-\(i)") }; await rest()
    book.open(model.year.spreads.count, stage); await run.wait(2.2); stage.view.point(to: aside); await run.settle(); shot("23-back")
    run.expect("at the back nothing of the last pages is left to touch", stage.focused.isAtBack && !tools.hasRail && stage.hit(CGPoint(x: turner.shape.cover.maxX + 40, y: turner.shape.middle.y)) == nil)
    stage.show(.canvas); stage.fly(to: .all); await run.settle()
}
#endif
