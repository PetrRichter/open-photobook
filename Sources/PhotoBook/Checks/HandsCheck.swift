#if CHECKS
import AppKit
import BookCore

/// Run with ./check.sh Hands: real clicks, scrolling, pinching, keys, pointing, dragging close up, bringing pages back, saving for printing.
@MainActor func handsCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage
    if model.year.month(7) == nil { model.fill(7); model.fill(3) }
    await run.until("two months are filled", within: 30) { model.fills.isEmpty }
    await run.settle()
    run.expect("the whole year is in view again", stage.isHome)
    guard let july = run.july(atLeast: 5) else { return }
    func middle(_ spread: Spread) -> CGPoint { stage.rect(of: .spread(spread.id))?.middle ?? .zero }

    // Clicks through the window.
    // Where the button really is: a narrow month has only its symbol.
    await run.until("January has a button") { stage.view.frame(ofPin: "make 1") != nil }
    run.realClick(stage.view.frame(ofPin: "make 1")?.middle ?? .zero); await run.wait(0.2)
    run.expect("the button on January works", model.isFilling(1))
    model.cancelFill(1)
    run.realClick(middle(july[2])); await run.settle()
    run.expect("a click flies to the spread", stage.focused.isClose && stage.focused.spread == july[2].id)
    let photo = july[2].left!.placed[0]
    let spot = stage.scene.photos.first { $0.photo.id == photo.id && $0.home.page != nil }!
    run.realClick(stage.rect(of: .photo(spot.id))!.middle); await run.wait(0.3)
    run.expect("a click selects the photo", stage.focused.photo == spot.id)
    run.shot("1-selected")
    run.press("\u{7f}", code: 51); await run.settle()
    run.expect("Delete makes it loose", model.loose[7]!.contains { $0.id == photo.id } && model.year.page(of: photo.id) == nil)
    model.undo(); await run.settle()
    run.expect("undo puts it back", model.year.page(of: photo.id)?.id == july[2].left!.id)

    // From the row of loose photos onto the page.
    let loose = stage.scene.photos.first { $0.home == .loose(7) }!, from = stage.rect(of: .photo(loose.id))!.middle, page = stage.rect(of: .page(july[2].right!.id))!
    await run.drag(from: from, to: CGPoint(x: page.minX + 12, y: page.midY), seconds: 0.6)
    await run.wait(0.6); run.shot("2-onto-the-page")
    run.release(at: CGPoint(x: page.minX + 12, y: page.midY)); await run.settle()
    run.expect("the loose photo joined the page", model.year.page(of: loose.photo.id)?.id == july[2].right!.id)
    run.shot("3-joined")
    model.undo(); await run.settle()

    // Keys.
    run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.settle()
    run.expect("the right arrow goes on", stage.focused.spread == july[3].id)
    run.press("\u{1b}", code: 53); await run.settle()
    run.expect("Escape goes back to the month", !stage.focused.isClose && !stage.isHome)
    run.press("\u{1b}", code: 53); await run.settle()
    run.expect("and to the year", stage.isHome)

    // Pointing, scrolling, pinching.
    stage.view.point(to: middle(july[4])); await run.settle(); run.shot("4-pointing")
    run.expect("the spread under the pointer rises", stage.focused.hoveredSpread == july[4].id)
    let under = stage.camera.toSpace(stage.view.pointer!, stage.size), before = stage.camera.zoom
    for _ in 0..<12 { run.scroll(40, isCommand: true); await run.wait(0.012) }
    await run.wait(0.4)
    let now = stage.camera.toSpace(stage.view.pointer!, stage.size)
    print("moved by", hypot(under.x - now.x, under.y - now.y) * stage.camera.zoom, "zoom", stage.camera.zoom / before)
    run.expect("scrolling with Command zooms to the pointer", stage.camera.zoom > before * 2 && hypot(under.x - now.x, under.y - now.y) * stage.camera.zoom < 60)
    let held = stage.camera, way: Int32 = held.y < Double(stage.scene.content.midY) ? -1 : 1  // towards the middle of the wall
    for _ in 0..<10 { run.scroll(12 * way, dx: 6 * way); await run.wait(0.012) }
    let across: Double = (held.x - stage.camera.x) * held.zoom * Double(way), down: Double = (held.y - stage.camera.y) * held.zoom * Double(way)
    print("two fingers moved it by", across, down)
    run.expect("two fingers move the wall every way and leave its size", stage.camera.zoom == held.zoom && abs(down - 120) < 2 && across > 0)
    await run.settle(); run.shot("4-moved-by-two-fingers")
    let zoom = stage.camera.zoom
    for _ in 0..<4 { run.scroll(-1, isWheel: true); await run.wait(0.012) }
    await run.wait(0.3); run.expect("a mouse wheel zooms", stage.camera.zoom < zoom)
    for _ in 0..<20 { stage.placement.pinch(-0.06, .changed, at: stage.view.pointer!, stage: stage); await run.wait(0.012) }
    await run.settle()
    run.expect("pinching together ends at the whole year", stage.isHome)
    stage.view.point(to: nil)

    // Flow by hand.
    stage.show(.flow); await run.settle()
    let y = stage.camera.y
    for _ in 0..<10 { run.scroll(-60); await run.wait(0.012) }
    run.expect("Flow scrolls", abs(stage.camera.y - y - 600) < 1)
    await run.settle()
    // Dragging works the same here: a loose photo from under its pages, and one onto the cover.
    if let spare = stage.scene.photos.first(where: { $0.home == .loose(7) }), let near = stage.year.spreads.filter({ $0.month == 7 }).first(where: { spread in stage.rect(of: .spread(spread.id)).map { $0.maxY < stage.rect(of: .photo(spare.id))!.minY + 1 && stage.rect(of: .photo(spare.id))!.minY - $0.maxY < 60 } ?? false }) {
        stage.fly(to: .spread(near.id)); await run.settle()
        stage.pan(by: CGSize(width: 0, height: -120)); await run.settle()
        let page = stage.rect(of: .page(near.left!.id))!, to = CGPoint(x: page.minX + 5, y: page.midY)
        await run.drag(from: stage.rect(of: .photo(spare.id))!.middle, to: to); await run.wait(0.4)
        run.shot("5-dragging-in-flow")
        run.release(at: to); await run.settle()
        run.expect("dragging works in Flow", model.year.page(of: spare.photo.id)?.id == near.left!.id)
        model.undo(); await run.settle()
    } else { run.expect("Flow has a loose photo", false) }
    let at = CGPoint(x: 500, y: 400)
    stage.placement.pinch(0, .began, at: at, stage: stage)
    for _ in 0..<8 { stage.placement.pinch(-0.05, .changed, at: at, stage: stage); await run.wait(0.012) }
    stage.placement.pinch(0, .ended, at: at, stage: stage)
    await run.settle()
    run.expect("a pinch stops halfway", stage.camera.morph > 0.4 && stage.camera.morph < 0.7)
    run.shot("5-stopped")
    stage.show(.canvas); await run.settle()
    run.expect("Canvas again", stage.kind == .canvas)

    // A loose photo onto the cover, close enough that photos move and not spreads. The cover comes into the window as far as a hand would push it:
    // clear of the edge, where a dragged photo would move the wall along.
    let oldCover = model.year.cover
    stage.fly(to: .month(1)); await run.settle()
    func coverMiddle() -> CGPoint? { stage.rect(of: .page(stage.year.spreads[0].id))?.middle }
    if let away = coverMiddle() { stage.pan(by: CGSize(width: max(160 - away.x, 0), height: 0)); await run.settle() }
    let goal = coverMiddle() ?? .zero, room = CGRect(origin: .zero, size: stage.size).insetBy(dx: 80, dy: 80)
    /// Where a loose photo of January can be taken hold of: it is in the window, and no other one lies over its middle.
    func grip(_ spot: PhotoSpot) -> CGPoint? {
        guard spot.home == .loose(1), let at = stage.rect(of: .photo(spot.id))?.middle, room.contains(at), !stage.view.isCovered(at: stage.view.convert(at, to: nil)) else { return nil }
        if case .photo(let top)? = stage.hit(at), top.id == spot.id { return at }
        return nil
    }
    let inReach: [(spot: PhotoSpot, at: CGPoint)] = stage.scene.photos.compactMap { spot in grip(spot).map { (spot, $0) } }
    let near = inReach.min { abs($0.at.x - goal.x) < abs($1.at.x - goal.x) }
    run.expect("the cover and a loose photo of January are in sight", room.contains(goal) && near != nil)
    if room.contains(goal), let near {
        let wanted = near.spot, start = near.at
        await run.drag(from: start, to: goal); await run.wait(0.3); run.shot("5-onto-the-cover"); run.release(at: goal)
        run.expect("a photo dropped on the cover is its new photo", model.year.cover.front?.photo.id == wanted.photo.id && model.loose[1]!.contains { $0.id == wanted.photo.id })
        model.undo(); run.expect("undo brings the cover back", model.year.cover == oldCover)
    }

    // Another window size.
    stage.fly(to: .all); await run.settle()
    run.window?.setContentSize(CGSize(width: 1000, height: 640)); await run.settle()
    run.expect("the year fits a smaller window", stage.isHome && stage.scene.pages.allSatisfy { CGRect(origin: .zero, size: stage.size).contains(stage.camera.toScreen($0.place.rect, stage.size)) })
    run.shot("5-small-window")
    run.window?.setContentSize(CGSize(width: 1440, height: 900)); await run.settle()

    // With less motion everything is simply there.
    stage.isCalm = true
    stage.fly(to: .spread(july[1].id)); await run.wait(0.1)
    run.expect("less motion: no flight", stage.focused.isClose && stage.focused.spread == july[1].id)
    stage.show(.flow); (stage.placement as? FlowPlacement)?.morph(to: 0, stage: stage); await run.wait(0.1)
    run.expect("less motion: no morph", stage.camera.morph == 0)
    stage.show(.canvas); stage.isCalm = false

    // Pages from before, and the two files.
    let old = model.year.month(7)!
    model.edit { $0.drop(photo.photo, on: .loose(7)) }
    model.fill(7); await run.until("July is made again", within: 30) { model.fills.isEmpty }
    run.expect("the pages from before can come back", model.hasPrevious(7))
    run.expect("what was taken off is not put back on a page", model.year.page(of: photo.id) == nil && model.loose[7]?.contains { $0.id == photo.id } == true)
    model.bringBackPrevious(7)
    run.expect("they are back, with what was done by hand", model.year.page(of: photo.id) == nil && model.year.month(7)!.pages.map(\.id) == old.pages.map(\.id))
    let folder = FileManager.default.temporaryDirectory.appending(path: "photobook-check-\(ProcessInfo.processInfo.processIdentifier)")
    model.export(to: folder); run.expect("saving started", model.exporting != nil)
    await run.wait(0.5); run.shot("6-saving")
    await run.until("saving ends", within: 45) { model.exporting == nil }
    let sizes = ["2025 pages.pdf", "2025 cover.pdf"].map { (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: $0).path)[.size] as? Int) ?? 0 }
    print("files:", sizes)
    run.expect("two files are there", sizes.allSatisfy { $0 > 10_000 })
    try? FileManager.default.removeItem(at: folder)
    stage.fly(to: .all); await run.settle()
    // VoiceOver: the whole book as a tree, and work done through it.
    let names = run.spoken.map { $0.accessibilityLabel() ?? "" }
    print("VoiceOver:", names.count, "elements,", names.prefix(14), "…", names.filter { $0.hasPrefix("Pages ") })
    run.expect("VoiceOver finds every month and spread", names.filter { $0.hasPrefix("Pages ") }.count == model.year.spreads.count - 1
        && (1...12).allSatisfy { month in names.contains { $0.hasPrefix(model.year.name(month)) } })
    func isRight(_ all: [Spoken]) -> Bool {
        let view = stage.view, inside = view.window!.convertToScreen(view.convert(view.bounds, to: nil)).insetBy(dx: -1, dy: -1)
        let wrong = all.filter { ($0.accessibilityLabel() ?? "").isEmpty || !inside.contains($0.accessibilityFrame()) || $0.isInSight == ($0.accessibilityHelp() != nil) }
        if !wrong.isEmpty { print("wrong for VoiceOver:", wrong.prefix(8).map { ($0.key, $0.accessibilityLabel() ?? "", $0.accessibilityFrame()) }) }
        return wrong.isEmpty && !all.isEmpty
    }
    for kind in [ViewKind.flow, .live, .book, .canvas] {
        stage.show(kind); await run.settle()
        let all = run.spoken
        run.expect("\(kind.name): every element has a name, and a place in the window or a word that it is out of sight", isRight(all))
        run.expect("\(kind.name): something of the book is in sight", all.contains { $0.isInSight && [.image, .group].contains($0.accessibilityRole()) })
    }
    let home = model.year.month(7)!.pages.last { $0.placed.count > 1 }!, chosen = home.placed[0].photo, places = model.year.month(7)!.pages.map { $0.placed.map(\.id) }
    func element() -> Spoken? { run.spoken.first { $0.key == .photo(PhotoID(photo: chosen.id)) } }
    _ = element()?.accessibilityPerformPress(); await run.settle()
    run.expect("pressing a photo's element goes there and selects it", stage.focused.isClose && stage.focused.photo?.photo == chosen.id && stage.focused.page == home.id)
    run.shot("7-chosen-by-voice")
    _ = element()?.accessibilityCustomActions()?.first { $0.name == "Take off the Page" }?.handler?(); await run.settle()
    run.expect("its action takes it to the tray", model.year.page(of: chosen.id) == nil && model.loose[7]!.contains { $0.id == chosen.id } && element()?.accessibilityLabel()?.contains("In the tray") == true)
    run.expect("and says so", stage.view.voice.said == "In the tray")
    run.shot("8-in-the-tray-by-voice")
    model.undo(); await run.settle()
    run.expect("undo brings it back and says so", model.year.month(7)!.pages.map { $0.placed.map(\.id) } == places && stage.view.voice.said == "Undone")

    // The photo on the cover leaves its page. In sight of the page nobody sees the cover, so one line says it.
    if let front = model.year.cover.front?.photo.id, let first = model.year.page(of: front), let tools = stage.tools as? Tools {
        let cover = model.year.cover
        /// Each picture gets a line of its own, for it goes again after a moment.
        func takeOff() async {
            stage.select(stage.scene.photos.first { $0.photo.id == front && $0.home == .page(first.id) }?.id, page: first.id)
            tools.removePhoto(); await run.wait(0.4)
        }
        if let spread = model.year.spreads.first(where: { $0.left?.id == first.id || $0.right?.id == first.id }) { stage.fly(to: .spread(spread.id)); await run.settle() }
        await takeOff()
        run.expect("the cover keeps its photo, and it is said", model.year.page(of: front) == nil && model.year.cover == cover && stage.notice == "The photo from the cover is in the tray, and still on the cover.")
        run.shot("8-still-on-the-cover"); model.undo(); await run.settle()
        run.expect("undone, nothing is said any more", stage.notice == nil && model.year.page(of: front)?.id == first.id)
        await run.dark(true); await takeOff(); run.shot("8-still-on-the-cover-dark"); await run.dark(false)
        model.undo(); await run.settle()
    } else { run.expect("the photo on the cover is on a page", false) }

    // Photos that come after their month was made. A look at the photos soon after another one is left out when they take long to read, so it asks more than once.
    if let library = model.library as? FolderLibrary, let all = model.offered[9], all.count > 14 {
        func look(until isDone: () -> Bool) async { for _ in 0..<40 where !isDone() { _ = await model.refresh(); await run.wait(0.5) } }
        library.hidden = Set(all.suffix(8).map(\.id))
        await look { model.offered[9]?.count == all.count - 8 }
        model.fill(9); await run.until("September is filled", within: 30) { model.fills.isEmpty }; await run.settle()
        run.expect("nothing is new", model.late.isEmpty)
        library.hidden = []
        await look { model.late[9]?.count == 8 }
        run.expect("eight photos came later, and lie in the tray", model.late[9]?.count == 8 && model.loose[9]?.count ?? 0 >= 8)
        // The panel of the saved files is still open from above and would lie over the month's name.
        stage.desk.close(); stage.fly(to: .all); await run.settle(); run.shot("9-new-photos")
        stage.fly(to: .month(9)); await run.settle()
        run.expect("it says so beside the month's name", stage.view.pins.contains { $0.pin.id == "new 9" && !$0.host.isHidden })
        run.shot("9-new-photos-month"); await run.dark(true); run.shot("9-new-photos-month-dark"); await run.dark(false)
        for kind in [ViewKind.flow, .live] {
            stage.show(kind); stage.fly(to: .month(9)); await run.settle(); await run.wait(0.3); run.shot("9-new-photos-\(kind.name)")
            guard kind == .flow else { continue }
            let button: CGRect = stage.view.frame(ofPin: "new 9") ?? .zero, names: [CGRect] = stage.scene.labels.compactMap { stage.rect(of: .label($0.id)) }
            run.expect("in Flow the button stands beside all names, over none", button.width > 0 && !names.contains { $0.intersects(button) })
        }
        stage.show(.canvas); stage.fly(to: .month(9)); await run.settle()
        let made = model.year.month(9)!.pages, name = stage.rect(of: .label("month 9")) ?? .zero
        model.fillLate(9)
        await run.until("the ring stands beside the month's name") { model.fills.isEmpty || stage.view.pins.contains { $0.pin.id == "make 9" && !$0.host.isHidden } }
        run.expect("the undo button stays while pages are made", model.hasUndo); run.shot("9-new-photos-looking")
        await run.until("they have their pages", within: 30) { model.fills.isEmpty }; await run.settle(); run.shot("9-new-photos-placed")
        let nameNow = stage.rect(of: .label("month 9")) ?? .zero
        run.expect("the month has stayed where it was", name.width > 0 && abs(nameNow.minX - name.minX) < 2 && abs(nameNow.maxY - name.maxY) < 2)
        let now = model.year.month(9)!.pages
        run.expect("behind those that were there, which stay as they are", now.count > made.count && Array(now.prefix(made.count)) == made && model.late.isEmpty)
        stage.fly(to: .all); await run.settle()
    } else { run.expect("September has photos", false) }
    run.expect("no problem came up", model.problem == nil)
}

extension CheckRun {
    /// Everything VoiceOver finds on the stage, in the order it is read.
    var spoken: [Spoken] {
        func all(_ element: Any) -> [Spoken] { (element as? Spoken).map { [$0] + ($0.accessibilityChildren() ?? []).flatMap(all) } ?? [] }
        return (stage.view.accessibilityChildren() ?? []).flatMap(all)
    }
}
#endif
