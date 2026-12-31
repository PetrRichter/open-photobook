#if CHECKS
import AppKit
import BookCore

/// The guide with someone's own first book: ./check.sh Guide. PB_DEMO=<folder with a few photos> tries it with hardly any, PB_LARGE=1 with larger text.
@MainActor func guideCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage, guide = stage.guide
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))  // so that SwiftUI names its controls
    run.keepSmallPictures()
    let small = run.smallPictures
    run.smallPictures = { small() + [run.control("Guide")].compactMap { $0 } }  // its ground is not glass, so it keeps its colours
    func at(_ step: Guide.Step) async { await run.until("the guide is at \(step)", within: 12) { guide.step == step }; await run.settle(); await run.wait(0.4) }
    func press(_ name: String) async { await run.press(control: name) }
    /// The card is in the window, and what it is about is free.
    func card(_ what: String) {
        guard let card = run.control("Guide") else { return run.expect("\(what): the card is there", false) }
        let window = CGRect(origin: .zero, size: stage.window), covered = guide.thing.map { $0.intersection(window).intersection(card) } ?? .null
        run.expect("\(what): the card is in the window and covers little of its thing", window.contains(card) && (covered.isNull || covered.width * covered.height < (guide.thing.map { $0.width * $0.height } ?? 0) * (window.width < 1000 ? 0.3 : 0.12)))
    }
    await run.dark(false); await run.settle()
    let part = ProcessInfo.processInfo.environment["PB_PART"]
    if part == "Others" { await others(); return run.expect("no problem came up", model.problem == nil) }
    if part == "Familiar" { await familiar(); return run.expect("no problem came up", model.problem == nil) }

    // From the Help menu, before there are pages. Someone who reads slowly and clicks somewhere else.
    if model.year.pages.isEmpty {
        guide.start(); await at(.pages); card("the pages"); run.shot("01-pages")
        await press("Make Pages")
        await run.until("the pages are being made") { !model.fills.isEmpty }
        await run.wait(1); run.expect("the card leaves the month to its photos", guide.thing == nil && !guide.isBesideThing); run.shot("02-making")
        await run.until("it says well done", within: 45) { guide.isDone }
        run.expect("and only then can the pages be seen", (stage.placement(for: .canvas) as? CanvasPlacement)?.fills.isEmpty == true)
        await run.wait(0.4); run.shot("03-made"); await run.dark(true); run.shot("03-made-dark"); await run.dark(false)
    } else { guide.start() }
    await at(.canvas); card("Canvas"); run.shot("04-canvas"); await run.dark(true); run.shot("04-canvas-dark"); await run.dark(false)
    guard let month = model.year.months.first(where: { !$0.pages.isEmpty })?.month else { return run.expect("there are pages", false) }
    run.expect("it names a month that has pages", guide.text.contains("“\(model.year.name(month))”"))
    if let name = stage.rect(of: .label("month \(month)")) { run.click(CGPoint(x: name.minX + 8, y: name.midY)) }  // not Next, but the month itself
    await at(.chapter); card("the chapter"); run.shot("05-chapter")
    await press("Next"); await run.wait(0.25); run.shot("06-flying")
    await at(.photo); card("the pages"); run.shot("06-photo")
    run.expect("both pages have photos, if the month has two such", {
        func isFull(_ spread: Spread) -> Bool { spread.left?.placed.isEmpty == false && spread.right?.placed.isEmpty == false }
        let july = model.year.spreads.filter { $0.month == month }
        return !july.contains(where: isFull) || july.first { $0.id == stage.focused.spread }.map(isFull) == true
    }())
    guard let tools = stage.tools as? Tools, let spread = model.year.spreads.first(where: { $0.id == stage.focused.spread }) else { return run.expect("a double page is open", false) }
    stage.back(); await run.settle(); await run.wait(0.3)
    run.expect("whoever goes away can come back", guide.isAway && guide.step == .photo && run.control("Take Me There") != nil); run.shot("07-away")
    await press("Take Me There"); await run.settle(); await run.wait(0.3)
    run.expect("and is there again", !guide.isAway && stage.focused.spread == spread.id)
    let filled = [spread.left, spread.right].compactMap { $0 }.first { !$0.placed.isEmpty }
    guard let photo = stage.scene.photos.first(where: { $0.home.page != nil && $0.home.page == filled?.id }), let place = stage.rect(of: .photo(photo.id)) else { return run.expect("a photo is in sight", false) }
    run.click(place.middle); await run.settle(); await run.wait(0.4); card("the photo"); run.shot("08-replace"); await run.dark(true); run.shot("08-replace-dark"); await run.dark(false)
    await press("Replace"); await run.settle(); await run.wait(0.8); card("the side bar"); run.shot("09-choose")
    let before = model.year
    if let spare = run.photoNotInTheBook { run.realClick(spare.middle); await run.wait(0.2) }
    if model.year.isLike(before), let other = tools.browser.photos.first(where: { model.year.page(of: $0.id) == nil }) { tools.use(other) }  // SwiftUI takes the tap only while the app is in front
    if model.year.isLike(before) { tools.removePhoto() }
    await run.until("it notices the other photo", within: 3) { guide.isDone }
    if stage.notice != nil {
        // Beside the card the words are no wider than the bar; over the bar the card says them itself, and grows by them.
        let bar: Double = (Double(stage.windowSize.width) - stage.inset - stage.barWidth) / 2, isBeside = Double(guide.card.maxX) < bar
        run.expect("what the app says for a moment does not lie under the card", isBeside || guide.overTheBar > 100 && guide.notice == stage.notice)
        await run.wait(0.4)
        if tools.selectedPhoto != nil, let bar = guide.frames[.photo], !Reading.shared.isLarge { run.expect("nor does the card lie over the photo's bar", !guide.card.intersects(bar)) }
    }
    await run.wait(0.3); run.shot("10-well-done"); await run.dark(true); run.shot("10-well-done-dark"); await run.dark(false)
    await at(.title); card("Text"); run.shot("11-title"); await run.dark(true); run.shot("11-title-dark"); await run.dark(false)
    await press("Text"); await run.settle(); await run.wait(0.6); card("the text's side bar"); run.shot("12-text")
    guard let page = tools.page else { return run.expect("a page is selected for its title", false) }
    tools.type(.title(page.id)); await run.settle()
    for letter in page.title == "By the lake" ? "In the hills" : "By the lake" { (run.window?.firstResponder as? NSTextView)?.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)); await run.wait(0.03) }
    await run.wait(0.4); card("the title"); run.shot("13-typing"); run.expect("it waits until the typing is over", !guide.isDone)
    tools.endTyping(); await run.until("it notices the title", within: 3) { guide.isDone }
    for step in [Guide.Step.flow, .live, .book] { await at(step); card(step.kind.name); run.shot("14-\(step.kind.name)"); if step != .book { await press("Next") } }
    await run.dark(true); run.shot("14-Book-dark"); await run.dark(false)
    await run.wait(3); run.expect("nothing hides while it explains the Book", !stage.isQuiet && run.control("Guide") != nil)
    await press("Next"); await at(.print); card("Print"); run.shot("15-print")
    await press("Done"); await run.wait(0.4); run.expect("then it is over", !guide.isOn && run.control("Guide") == nil)

    run.expect("no problem came up", model.problem == nil)

    func others() async {
        // In a small window.
        run.window?.setContentSize(CGSize(width: 820, height: 560)); await run.settle()
        guide.start(); await at(.canvas); card("small, Canvas"); run.shot("20-small-canvas")
        if let month = model.year.months.first(where: { !$0.pages.isEmpty })?.month, let name = stage.rect(of: .label("month \(month)")), let card = run.control("Guide") {
            run.expect("small, the month that is to be clicked is not under the card", !card.intersects(name))
        }
        guide.next(); await at(.chapter); card("small, the chapter"); guide.next(); await at(.photo); card("small, the pages"); run.shot("21-small-photo")
        guide.next(); await at(.title); card("small, Text"); run.shot("22-small-title"); guide.next(); await at(.flow); run.shot("23-small-flow"); guide.next(); await at(.live); run.shot("24-small-live")
        guide.next(); guide.next(); await at(.print); card("small, Save"); run.shot("24-small-print"); guide.back(); guide.back(); await at(.live)
        run.press("\u{1b}", code: 53); await run.wait(0.4)
        run.expect("Escape leaves", !guide.isOn && stage.kind == .live)
        // Every bar and panel in a small window; with PB_LARGE=1 they have to fit as well.
        stage.show(.canvas); await run.settle()
        // In a book of few photos the tour may have emptied the left page.
        let filled = model.year.spreads.first { $0.right?.placed.isEmpty == false }
        run.expect("small, there is a page with photos", filled != nil)
        if let tools = stage.tools as? Tools, let filled {
            stage.fly(to: .spread(filled.id)); await run.settle()
            if let photo = stage.scene.photos.first(where: { $0.home.page != nil && $0.home.page == model.year.pages.first { !$0.placed.isEmpty }?.id }) { stage.select(photo.id, page: photo.home.page); await run.settle(); await run.wait(0.3); run.shot("25-small-photo") }
            for (i, tab) in Tools.Tab.allCases.enumerated() { tools.show(tab); await run.settle(); await run.wait(0.5); run.shot("26-small-bar-\(i + 1)") }
            tools.show(nil); await run.settle()
        }
        stage.show(.book); await run.settle(); run.shot("27-small-book"); stage.show(.canvas); stage.fly(to: .all); await run.settle()
        stage.desk.toggle(); await run.settle(); await run.wait(0.4); run.shot("28-small-check"); stage.desk.close()
        stage.shelf.open(); await run.wait(0.8); run.shot("29-small-new"); stage.shelf.close(); await run.settle()
        run.window?.setContentSize(CGSize(width: 1440, height: 900)); stage.show(.canvas); stage.fly(to: .all); await run.settle()

        // Someone in a hurry: Next, Next, Next, while everything still flies.
        guide.start(); var pressed = 0
        while guide.isOn, pressed < 20 { guide.next(); pressed += 1; await run.wait(0.12) }
        run.expect("eight times Next is the end of it", pressed == 8)
        await run.settle()

        // Offered once, after pages were made.
        UserDefaults.standard.set(false, forKey: Guide.offered)
        guide.offer(); await run.until("it is offered") { guide.isOffering }; await run.wait(0.5); run.shot("30-offer")
        await press("Not Now"); await run.wait(0.3); guide.offer(); await run.wait(0.5)
        run.expect("only once", !guide.isOffering && run.control("Guide") == nil)
        stage.isCalm = true; guide.start(); await run.wait(0.3); guide.next(); await run.wait(0.3); run.expect("less motion: at once", guide.step == .chapter && !stage.isFlying); guide.leave(); stage.isCalm = false
    }

    func familiar() async {
        // The names explained, and what people know from Apple Photos.
        for view in [ViewKind.canvas, .flow] { stage.pointedView = view; await run.wait(0.4); run.shot("40-words-\(view.name)") }
        stage.pointedView = nil
        guard let tools = stage.tools as? Tools, let spread = model.year.spreads.first(where: { $0.right?.placed.isEmpty == false }) else { return run.expect("a double page with photos", false) }
        stage.fly(to: .spread(spread.id)); await run.settle()
        guard let first = stage.scene.photos.first(where: { $0.home.page == spread.right?.id }), let place = stage.rect(of: .photo(first.id)) else { return run.expect("its photos are in sight", false) }
        run.click(place.middle); await run.settle(); run.shot("41-photo")
        run.press(" "); await run.wait(0.12); run.shot("42-closer-1"); await run.settle(); run.shot("42-closer-2"); await run.dark(true); run.shot("42-closer-dark"); await run.dark(false)
        run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.wait(0.12); run.shot("43-next"); await run.settle()
        run.press(" "); await run.settle(); run.expect("Space twice, and all lies as before", tools.closer == nil && stage.focused.isClose)
        for kind in [ViewKind.flow, .live, .book] {
            stage.show(kind); await run.settle()
            // The widest one: it goes nearest to the side bar.
            let pages: [UUID] = stage.scene.pages.filter { $0.spread == stage.focused.spread && $0.place.opacity > 0.5 }.map(\.id)
            let photos: [PhotoSpot] = stage.scene.photos.filter { spot in spot.place.opacity > 0.5 && (spot.home.page.map { pages.contains($0) } ?? false) }
            guard let one = photos.max(by: { $0.photo.aspect < $1.photo.aspect }) else { continue }
            stage.select(one.id, page: one.home.page); run.press(" "); await run.settle(); run.shot("44-closer-\(kind.name)")
            let right: Double = stage.rect(of: .photo(one.id)).map { Double($0.maxX) } ?? .infinity
            run.expect("in \(kind.name) it is clear of the side bar", right < stage.size.width - Rail.width - Rail.trailing(kind))
            run.press(" "); await run.settle()
        }
        stage.show(.canvas); stage.fly(to: .all); await run.settle()
    }
}
#endif
