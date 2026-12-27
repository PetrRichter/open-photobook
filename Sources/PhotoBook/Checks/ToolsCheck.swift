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
        if part == kind.name || part == "Cover" { stage.show(kind); await run.settle() }
        if part == kind.name { await photoAndPage(run, tools, kind); await words(run, tools, kind) }
        if part == "Cover" { await cover(run, tools, kind) }
    }
    if part == "Cover" { await tray(run, tools) }
    run.expect("no problem came up", model.problem == nil)
}

private let smallNames = Set(["Automatic"] + Look.allCases.map(\.name) + Page.Border.allCases.map(\.name) + Cover.Design.allCases.map(\.name))

/// Undoes until the book is as it was, and says how many steps that took.
@MainActor private func undo(_ run: CheckRun, _ what: String, to before: YearBook, steps: Int = 1) async {
    var count = 0
    while run.model.year != before, run.model.canUndo, count < steps + 3 { run.model.undo(); count += 1 }
    run.expect("\(what): undone in \(steps), it took \(count)", run.model.year == before && count == steps)
    await run.settle()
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
    run.expect("\(name): the book waits for the end of the crop", model.year == before)
    run.press("\u{1b}"); await run.wait(0.3)
    run.expect("\(name): Escape takes the crop back", tools.cropping == nil && model.year == before && stage.focused.photo != nil)
    tools.zoomCrop(to: 2); tools.moveCrop(by: CGSize(width: 40, height: -20)); await run.wait(0.2)
    run.press("\r"); await run.settle()
    run.expect("\(name): Return keeps it", model.year.page(page.id)!.placed[1].focus?.zoom == 2 && held?.zoom == zoom)
    run.shot("\(name)-4-cropped")
    await undo(run, "\(name): the crop", to: before)

    // Layouts: shown on the page while the pointer is on them, kept with a click.
    stage.select(spot().id, page: page.id); await run.wait(0.4)
    await run.press(control: "Layouts of This Page"); await run.wait(0.8)
    run.expect("\(name): layouts are there", run.control("Automatic") != nil && run.control("Layout 2") != nil)
    run.shot("\(name)-5-layouts")
    let templates = LayoutTemplate.all(for: page.placed.count), other = templates[2], was = spot().place.rect
    await run.frames("\(name): trying a layout on") { tools.hover(.layout(other), true); await run.wait(0.15); run.shot("\(name)-6-layout-on-its-way"); await run.settle() }
    run.expect("\(name): a layout under the pointer shows on the page", spot().place.rect != was && model.year == before)
    run.shot("\(name)-6-layout-tried")
    tools.hover(.layout(other), false); await run.settle()
    run.expect("\(name): and goes back", spot().place.rect == was && model.year == before)
    await run.press(control: "Layout 3"); await run.settle()
    run.expect("\(name): a click keeps it", model.year.page(page.id)?.template == other.id)
    await run.press(control: "Automatic"); await run.settle()
    run.expect("\(name): Automatic comes back", model.year.page(page.id)?.template == nil && !model.year.page(page.id)!.needsLayout)
    await undo(run, "\(name): the layouts", to: before, steps: 2)

    // Borders and looks.
    await run.press(control: "Border"); await run.wait(0.3)
    tools.hover(.border(.wide), true); await run.settle(); run.shot("\(name)-7-border-tried")
    run.expect("\(name): a border is only tried on", model.year == before)
    tools.hover(.border(.wide), false)
    await run.press(control: "No Border"); await run.settle()
    run.expect("\(name): the border is off", model.year.page(page.id)?.border == Page.Border.none && !model.year.page(page.id)!.needsLayout)
    await undo(run, "\(name): the border", to: before)
    await run.press(control: "Look"); await run.wait(0.3)
    tools.hover(.look(.forest), true); await run.settle(); run.shot("\(name)-8-look-page")
    tools.hover(.look(.forest), false)
    tools.scope = .month
    await run.frames("\(name): a look for the month") { tools.hover(.look(.warm), true); await run.settle() }
    run.shot("\(name)-9-look-month")
    run.expect("\(name): a look is only tried on", model.year == before && stage.page(spread.left!.id)?.paper == Look.warm.paper)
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
    stage.fly(to: .all); await run.settle()
    await run.press(control: "Looks"); await run.settle(); await run.wait(0.4)
    run.expect("\(name): the looks open for the whole book", stage.focused.isClose && tools.tab == .look && tools.scope == .book && run.control("Forest") != nil)
    run.shot("\(name)-9b-looks-from-afar")
    await run.press(control: "Looks"); await run.wait(0.4)
    run.expect("\(name): and close again", stage.focused.page == nil && run.control("Forest") == nil)
    tools.scope = .page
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
        if kind == .flow { stage.fly(to: .spread(july[0].id)); await run.settle() }  // there they lie under the trip's first pages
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
    run.expect("\(name): a click on the paper selects the page", stage.focused.page == page.id && stage.focused.photo == nil && run.control("Look") != nil)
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
    await run.press(control: "Add Title"); await run.settle(); run.shot("\(name)-24-new-title")
    run.expect("\(name): nothing is in the book before the first letter", model.year == clean && tools.typing == .title(plain.id))
    await type("Über den Pass"); await run.wait(0.1); run.shot("\(name)-25-new-title-typed"); await run.settle()
    tools.keep(.titleSize(.month)); await run.settle(); run.shot("\(name)-26-large-title")
    tools.type(.text(plain.id)); await run.settle()
    await type("A long way up, and a longer way down.\nWe were tired and happy."); await run.settle(); run.shot("\(name)-27-text")
    run.expect("\(name): title and text are in the book", model.year.page(plain.id)?.title == "Über den Pass" && model.year.page(plain.id)?.text.hasSuffix("happy.") == true && model.year.page(plain.id)?.style == .month)
    (run.window?.firstResponder as? NSTextView)?.insertText(String(repeating: " And so on, and on, and on, up and down the hills.", count: 110), replacementRange: NSRange(location: NSNotFound, length: 0))
    await run.settle(); run.shot("\(name)-28-too-long")
    run.expect("\(name): a text that does not fit says so", tools.isCut(.text(plain.id)))
    tools.endTyping(); await run.settle()
    await undo(run, "\(name): title, size and text", to: clean, steps: 3)
    stage.select(nil, page: nil)
}

@MainActor private func cover(_ run: CheckRun, _ tools: Tools, _ kind: ViewKind) async {
    let model = run.model, stage = run.stage, name = kind.name, before = model.year, id = model.year.spreads[0].id
    stage.fly(to: .spread(id)); await run.settle()
    stage.select(nil, page: id); await run.wait(0.6); run.shot("\(name)-30-cover")
    tools.hover(.design(.framed), true); await run.settle(); run.shot("\(name)-31-design-tried")
    run.expect("\(name): a design is only tried on", model.year == before)
    tools.hover(.design(.framed), false)
    tools.tab = .design; await run.wait(0.3)
    await run.press(control: "Framed"); await run.settle()
    tools.tab = .photo; await run.wait(0.8); run.shot("\(name)-32-cover-photos")
    let photo = model.year.month(7)!.pages[3].placed[0].photo
    tools.keep(.photo(photo)); await run.settle()
    run.expect("\(name): design and photo are in the book", model.year.cover.design == .framed && model.year.cover.front?.photo == photo)
    tools.type(.subtitle); await run.settle()
    (run.window?.firstResponder as? NSTextView)?.insertText("Mountains and lakes", replacementRange: NSRange(location: NSNotFound, length: 0)); await run.settle(); run.shot("\(name)-33-subtitle")
    tools.endTyping()
    await run.frames("\(name): opening the cover") { tools.openCover(true); await run.wait(0.12); run.shot("\(name)-34-opening"); await run.settle() }
    stage.select(nil, page: Tools.backID); tools.keep(.photo(model.year.month(7)!.pages[2].placed[0].photo)); await run.settle()
    tools.type(.back); await run.settle()
    (run.window?.firstResponder as? NSTextView)?.insertText("A year outside.", replacementRange: NSRange(location: NSNotFound, length: 0)); await run.settle(); run.shot("\(name)-35-back")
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
    run.shot("Book-40-pile"); tools.isTrayOpen = true; await run.wait(0.8); run.shot("Book-41-tray")
    if let photo = model.loose[7]?.first {
        tools.putOnPage(photo); await run.settle()
        run.expect("a loose photo from the tray is on the page", model.year.page(of: photo.id) != nil)
        run.shot("Book-42-photo")
        await undo(run, "the tray", to: before)
        await run.wait(0.5)
        // By hand, from the tray onto the right page.
        guard let from = run.control("Loose photo"), let page = model.year.spreads.first(where: { $0.month == 7 })?.right, let to = stage.rect(of: .page(page.id)) else { return run.expect("the tray and the page are there", false) }
        if run.window?.isKeyWindow == true {
            await run.realDrag(from: from.middle, to: CGPoint(x: to.midX, y: to.maxY - 14)) { run.shot("Book-43-dragged") }
            await run.settle(); run.shot("Book-44-dropped")
            run.expect("a photo dragged from the tray is on the page", model.year.page(page.id)!.placed.count == page.placed.count + 1 || model.year.page(of: photo.id)?.id == page.id)
            await undo(run, "the drag from the tray", to: before)
        } else { print("the drag from the tray was left out: SwiftUI only takes it while the app is in front") }
        // Little room beside the page.
        tools.isTrayOpen = false; stage.select(nil, page: page.id); await run.wait(0.8); run.shot("Book-45-page")
        tools.tab = .look; await run.wait(0.4); run.shot("Book-46-look")
        tools.type(.title(page.id)); await run.settle(); await run.wait(0.5); run.shot("Book-47-title"); tools.endTyping()
        // Hardly any room: Live fills the window.
        stage.show(.live); await run.settle(); stage.select(nil, page: page.id); await run.wait(0.6); run.shot("Live-48-page")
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
    /// The swatches and thumbnails on the tool strip keep their colours in `shot`, and the pointer over them its white edge.
    func keepSmallPictures() {
        smallPictures = { self.controls { $0.hasPrefix("Layout ") || $0.hasPrefix("Photo ") || $0 == "Loose photo" || smallNames.contains($0) }.map { $0.insetBy(dx: $0.height > 40 ? 4 : 0, dy: $0.height > 40 ? 4 : 0) }.filter { $0.height > 34 } }
    }
    /// Clicks a control through the window.
    func press(control name: String) async {
        guard let rect = control(name) else { return expect("“\(name)” is there", false) }
        realClick(rect.middle); await wait(0.05)
    }
}
#endif
