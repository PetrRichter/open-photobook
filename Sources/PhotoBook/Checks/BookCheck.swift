#if CHECKS
import AppKit
import BookCore

/// Run with ./check.sh Book: opening, turning by hand, click, swipe and keys, long jumps, the closed back, closing, the cover laid
/// straight, other views, and whether the turner and the stage look the same.
@MainActor func bookCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage, book = stage.placement(for: .book) as! BookPlacement, turner = book.turner
    let months = [7, 3, 10]
    for month in months where model.year.month(month) == nil { model.fill(month) }
    await run.until("three months are filled", within: 45) { model.fills.isEmpty && months.allSatisfy { model.year.month($0) != nil } }
    await run.settle()
    guard let july = run.july(atLeast: 5) else { return }
    let all = model.year.spreads, last = all.count - 1
    func at(_ spread: Spread) -> Int { all.firstIndex(of: spread)! }
    /// On the controls, where the pointer changes nothing.
    let aside = CGPoint(x: 330, y: 884)
    func rest() async { stage.view.point(to: aside); await run.settle() }
    func corner(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: turner.shape.middle.x + x * turner.shape.side, y: turner.shape.middle.y + y * turner.shape.side) }
    /// Each step starts at pages of its own, so that one that went wrong does not make the next ones wrong as well.
    func from(_ spread: Spread) async { if stage.focused.spread != spread.id { print("back to pages \(spread.leftNumber) and \(spread.rightNumber)"); stage.fly(to: .spread(spread.id)); await rest() } }
    turner.chipTimes = []
    func frames(_ what: String, _ action: () async -> Void) async {
        turner.late = 0
        await run.frames(what, action)
        if turner.late > 0 { print("        \(turner.late) of them left the book as it was, because macOS had no picture to draw into") }
    }

    // From the wall to the book.
    stage.fly(to: .spread(july[2].id)); await run.settle()
    await frames("switching to Book") { stage.show(.book); await run.wait(1.6) }
    await rest()
    run.expect("the same spread lies open", stage.focused.spread == july[2].id && turner.leaves.place == at(july[2]) && turner.isFlat)
    run.shot("01-open")
    await run.same("the whole window", turner, CGRect(origin: .zero, size: stage.size))
    await run.dark(true); await rest(); run.shot("02-open-dark"); await run.dark(false)

    // A corner rises, is held, falls back, and is turned with some speed.
    stage.view.point(to: corner(0.95, 0.46)); await run.wait(0.7)
    run.expect("a corner rises to the pointer", turner.leaves.isPeeking && turner.isUp)
    run.shot("03-corner")
    stage.view.point(to: aside); await run.settle()
    run.expect("and lies down again", turner.isFlat && stage.focused.spread == july[2].id)
    await run.drag(from: corner(0.97, 0.47), to: corner(0.45, 0.2)); await run.wait(0.3)
    run.shot("04-held")
    await run.dark(true); run.shot("05-held-dark"); await run.dark(false)
    run.release(at: corner(0.45, 0.2)); await rest()
    run.expect("let go early, the page falls back", stage.focused.spread == july[2].id && turner.isFlat)
    await frames("turning by hand") {
        await run.drag(from: corner(0.98, 0.3), to: corner(-0.25, 0.1), seconds: 0.6)
        run.release(at: corner(-0.25, 0.1)); await run.wait(1)
    }
    await rest()
    run.expect("let go late, it falls over", stage.focused.spread == july[3].id && turner.isFlat)
    await from(july[3])
    await run.drag(from: corner(0.98, 0.45), to: corner(0.55, 0.3), seconds: 0.14); run.release(at: corner(0.55, 0.3)); await rest()
    run.expect("a quick flick is enough", stage.focused.spread == july[4].id)
    await from(july[4])
    await run.drag(from: corner(-0.98, 0.45), to: corner(0.3, 0.2), seconds: 0.5); await run.wait(0.2); run.shot("06-held-back"); run.release(at: corner(0.3, 0.2)); await rest()
    run.expect("and back again from the left", stage.focused.spread == july[3].id)

    // Click, keys, swipe.
    await from(july[3])
    await frames("turning by click") { run.click(corner(0.98, 0)); await run.wait(1.3) }
    await rest()
    run.expect("a click on the edge turns the page", stage.focused.spread == july[4].id)
    await from(july[4])
    run.press(String(UnicodeScalar(NSLeftArrowFunctionKey)!))
    for i in 1...2 { await run.wait(0.2); run.shot("07-turning-back-\(i)") }
    await rest()
    run.expect("the left arrow turns back", stage.focused.spread == july[3].id && turner.leaves.place == at(july[3]))
    await from(july[3])
    run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.wait(0.45); run.shot("08-turning"); await rest()
    run.shot("09-landed")
    run.expect("the right arrow turns on", stage.focused.spread == july[4].id); await from(july[4])
    await frames("three quick keys") { for _ in 0..<3 { run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.wait(0.12) }; await run.wait(1.4) }
    await rest()
    run.expect("quick keys turn one page each", stage.focused.spread == all[min(at(july[4]) + 3, last)].id)
    // One page straight after the other: the second comes to the hand as soon as the first has landed.
    await from(july[1])
    run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.wait(0.3)
    await run.drag(from: corner(0.98, 0.3), to: corner(-0.3, 0.1), seconds: 1.4); run.shot("09b-next-page-held"); run.release(at: corner(-0.3, 0.1)); await rest()
    run.expect("a page dragged while the last one still falls turns too", stage.focused.spread == july[3].id && turner.isFlat)
    await from(july[1])
    run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.wait(0.3)
    if let spot = stage.scene.photos.first(where: { $0.place.opacity > 0.5 && stage.page($0.home.page)?.side == .left }) {
        // Not at the outer edge, where the page itself would be taken.
        let start = stage.camera.toScreen(spot.place.rect, stage.size).middle
        await run.drag(from: start, to: CGPoint(x: start.x + 60, y: start.y + 30), seconds: 3)
        run.expect("a photo taken just after a page was turned comes along", stage.drag?.photo.id == spot.photo.id)
        stage.cancelDrag(); run.release(at: start); await rest()
    }
    // A key that is held.
    await from(all[1])
    for _ in 0..<40 { run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.wait(0.05) }
    let released = CACurrentMediaTime()
    await run.until("the book comes to rest", within: 8) { turner.leaves.isResting }
    run.quick("after a held key the book soon lies still", (CACurrentMediaTime() - released) * 1000, under: 2500)
    await rest(); stage.fly(to: .spread(july[4].id)); await rest()
    let before = turner.leaves.place
    await frames("a swipe") {
        run.swipe(0, .began)
        for _ in 0..<24 { run.swipe(-16, .changed); await run.wait(0.012) }
        run.expect("the page follows two fingers", turner.leaves.isHeld)
        run.swipe(0, .ended); await run.wait(1.1)
    }
    await rest()
    run.expect("the swipe has turned it", turner.leaves.place == before + 1)

    // Selecting on the flat page is the stage's, as everywhere.
    if let spot = stage.scene.photos.first(where: { $0.place.opacity > 0.5 }) {
        run.realClick(stage.rect(of: .photo(spot.id))!.middle); await run.wait(0.3)
        run.expect("a click selects a photo on the flat page", stage.focused.photo == spot.id && turner.isFlat)
        run.shot("10-selected")
        stage.back()
    }

    // Far away: the strip, a fan of leaves, the last page and the back.
    stage.view.point(to: aside); book.strip.point(to: book.strip.bounds.width * 0.62); await run.wait(0.8); await run.real("11-strip")
    await frames("the strip under the pointer") { for i in 0..<60 { book.strip.point(to: book.strip.bounds.width * (0.2 + 0.01 * Double(i))); await run.wait(0.012) } }
    let first = book.strip.convert(CGPoint(x: book.strip.spots[1].x + 8, y: book.strip.bounds.height - 26), to: stage.view)
    run.realClick(first); book.strip.point(to: nil)
    for i in 1...2 { await run.wait(0.3); run.shot("12-fan-back-\(i)") }
    await rest()
    run.expect("a click in the strip goes to the first pages", stage.focused.spread == all[1].id && turner.leaves.place == 1)
    await frames("a long jump") { book.open(last, stage); await run.wait(1.9) }
    await rest()
    run.expect("the last page", turner.leaves.place == last && turner.isFlat)
    run.shot("13-last-page")
    await run.same("the last pages", turner, CGRect(origin: .zero, size: stage.size))
    await frames("closing to the back") { stage.step(1); await run.wait(1.6) }
    run.expect("behind it the book is closed", turner.leaves.place == last + 1 && stage.focused.isAtBack)
    stage.view.point(to: aside); await run.settle(); run.shot("14-back")
    // From here on controls are looked for by name. Only now, so that the pages above turn as they do for most people.
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))  // so that SwiftUI names its controls
    await run.until("the controls have names", within: 5) { run.control("Undo") != nil }
    let cover = turner.shape.cover, tools = stage.tools as! Tools
    let around = [CGPoint(x: cover.minX - 40, y: cover.midY), CGPoint(x: cover.maxX + 40, y: cover.midY), CGPoint(x: cover.minX - 150, y: cover.minY + 60), cover.middle]
    run.expect("nothing lies unseen beside or under the closed cover", around.allSatisfy { stage.hit($0) == nil })
    run.expect("the title, the side bar and the tray know nothing of the last pages", stage.month == nil && !tools.hasRail && run.control("Side Bar") == nil && stage.whereabouts.title == "Back of the cover")
    await run.press(control: "Edit Cover")
    await run.expectSoon("its button leads to the back, laid open", within: 6) { tools.isCoverOpen && tools.side == .back }
    await run.settle(); run.shot("14b-edit-back")
    await run.dark(true); await run.settle(); run.shot("14c-edit-back-dark"); await run.dark(false)
    stage.select(nil, page: nil); await run.settle(); run.expect("then the book is closed again", turner.isClosed && turner.isUp && !tools.isCoverOpen)
    book.open(last + 1, stage); await run.wait(2.8); await rest()
    stage.step(1); await run.wait(0.2); run.expect("there is nothing behind the back", turner.leaves.place == last + 1)
    stage.step(-1); await rest()
    run.expect("and it opens again there", turner.leaves.place == last && stage.focused.spread == all[last].id)

    // Closed.
    await frames("closing") { run.press("\u{1b}", code: 53); await run.wait(2.4) }
    run.expect("Escape closes the book", turner.isClosed && stage.focused.spread == all[0].id)
    stage.view.point(to: nil); await run.settle(); run.shot("15-closed")
    await run.dark(true); await run.settle(); run.shot("16-closed-dark"); await run.dark(false)
    await frames("leaning") { for i in 0..<90 { stage.view.point(to: CGPoint(x: 200 + 12 * Double(i), y: 450 + 200 * sin(Double(i) / 12))); await run.wait(0.012) } }
    await run.settle(); run.shot("17-leaning")
    stage.view.point(to: aside)
    stage.select(nil, page: all[0].id); await run.settle()
    run.expect("for its tools the cover lies flat", !turner.isUp)
    run.shot("18-cover-flat")
    await run.same("the cover", turner, turner.shape.cover)
    stage.back(); await run.settle()
    run.expect("then it leans again", turner.isUp && turner.isClosed)
    await frames("opening") { run.realClick(turner.shape.cover.middle); await run.wait(1.5) }
    await rest()
    run.expect("a click opens it", turner.leaves.place == 1 && stage.focused.spread == all[1].id)
    run.shot("19-first-pages")
    await run.same("the first pages", turner, CGRect(origin: .zero, size: stage.size))
    stage.step(-1); await run.wait(1.5); stage.step(1)
    for i in 1...3 { await run.wait(0.2); run.shot("20-opening-\(i)") }
    await rest()

    // Undo while the book shows, less motion, and the other views.
    let spread = all[1], photo = spread.left!.placed.first ?? spread.right!.placed[0]
    model.drop(photo.photo, on: .loose(all[1].month!))
    await run.until("the page is laid out anew", within: 8) { !model.year.pages.contains(where: \.needsLayout) }
    await rest()
    run.expect("a change shows on the page", !stage.scene.photos.contains { $0.photo.id == photo.id && $0.home.page != nil })
    await run.same("the changed pages", turner, CGRect(x: turner.shape.middle.x - turner.shape.side, y: turner.shape.middle.y - turner.shape.side / 2, width: 2 * turner.shape.side, height: turner.shape.side))
    model.undo(); await rest()
    stage.isCalm = true
    stage.step(1); await run.wait(0.1)
    run.expect("less motion: no leaf turns", turner.leaves.isResting && turner.leaves.place == 2)
    stage.isCalm = false; await rest()
    stage.fly(to: .spread(july[1].id)); await rest()
    stage.view.point(to: CGPoint(x: 700, y: 400)); await run.wait(3.6)
    run.expect("the controls leave when the pointer rests", stage.isQuiet); run.shot("21-quiet")
    stage.view.point(to: CGPoint(x: 705, y: 400)); await run.wait(0.1)
    run.expect("and come back when it moves", !stage.isQuiet)
    stage.view.point(to: aside)
    stage.show(.canvas); await run.wait(0.2); run.shot("22-to-canvas"); await run.settle()
    run.expect("Canvas shows the same spread", stage.focused.spread == july[1].id)
    stage.show(.book); await run.wait(0.25); run.shot("23-from-canvas"); await rest()
    run.expect("and so does Book again", stage.focused.spread == july[1].id && turner.leaves.place == at(july[1]) && turner.isFlat)
    let chip = (turner.chipTimes ?? []).sorted()
    print(String(format: "graphics chip, %d frames: middle %.2f ms, 95 %% %.2f ms, longest %.2f ms", chip.count, chip[chip.count / 2], chip[chip.count * 95 / 100], chip.last ?? 0))
    run.quick("the graphics chip stays under 8 ms", chip[chip.count * 95 / 100], under: 8)
    run.expect("no problem came up", model.problem == nil)
}

extension CheckRun {
    /// Compares the stage's own pages with the turner on top of them, pixel by pixel.
    func same(_ what: String, _ turner: BookTurner, _ area: CGRect) async {
        let below = stage.view.picture()
        turner.staysUp = true; turner.waits = true; stage.wake(); await wait(0.15)
        let above = stage.view.picture()
        turner.staysUp = false; turner.waits = false; stage.wake(); await wait(0.15)
        guard let below, let above, let a = below.dataProvider?.data, let b = above.dataProvider?.data else { return expect("\(what) could be compared", false) }
        let p = CFDataGetBytePtr(a)!, q = CFDataGetBytePtr(b)!, scale = Double(below.width) / stage.size.width
        let row = below.bytesPerRow
        var sum = 0, count = 0, most = 0, off = 0, worst = CGPoint.zero
        for y in Int(area.minY * scale)..<Int(area.maxY * scale) { for x in Int(area.minX * scale)..<Int(area.maxX * scale) { for c in 0..<3 {
            let d = abs(Int(p[y * row + x * 4 + c]) - Int(q[y * row + x * 4 + c]))
            sum += d; count += 1; if d > 3 { off += 1 }; if d > most { most = d; worst = CGPoint(x: Double(x) / scale, y: Double(y) / scale) }
        } } }
        print("pixels, \(what): on average \(String(format: "%.4f", Double(sum) / Double(count))) of 255 apart, \(String(format: "%.4f", Double(off) / Double(count) * 100)) % more than 3, at most \(most) at \(worst)")
        // Different: leave both to look at.
        if off * 1000 > count { for (name, picture) in [("stage", below), ("turner", above)] { try? NSBitmapImageRep(cgImage: picture).representation(using: .jpeg, properties: [:])?.write(to: folder.appending(path: "unlike-\(what)-\(name).jpg")) } }
        expect("\(what) look the same from the turner and from the stage", Double(sum) / Double(count) < 0.1 && Double(off) / Double(count) < 0.001)
    }

    /// Two fingers on the trackpad.
    func swipe(_ dx: Int32, _ phase: CGScrollPhase) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        if let event = NSEvent(cgEvent: event) { stage.view.scrollWheel(with: event) }
    }
}
#endif
