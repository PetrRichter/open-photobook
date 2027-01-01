#if CHECKS
import AppKit
import BookCore

/// Arranges a page at once.
private struct InRows: PageLayouter {
    func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot] {
        let rows = max(Int(Double(aspects.count).squareRoot()), 1), high = height / Double(rows) - 4
        return (0..<rows).flatMap { row -> [Slot] in
            let mine = aspects[(row * aspects.count / rows)..<((row + 1) * aspects.count / rows)], h = min(high, (width - 4 * Double(mine.count - 1)) / mine.reduce(0, +))
            var x = (width - h * mine.reduce(0, +) - 4 * Double(mine.count - 1)) / 2
            return mine.map { aspect in defer { x += h * aspect + 4 }; return Slot(x: x, y: Double(row) * (high + 4), width: h * aspect, height: h) }
        }
    }
}

/// Run with ./check.sh Canvas: filling with its show, carrying spreads, photos to other pages and months, the small map, flying in and out,
/// and the wall for several books and windows.
/// On a busy Mac the 90 s can end too early; KEEP=1 then does what is left.
@MainActor func canvasCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage, canvas = stage.placement(for: .canvas) as! CanvasPlacement
    func page(of month: Int) -> UUID? { model.year.month(month)?.pages.first?.id }
    func fits(_ what: String) {
        let room = CGRect(origin: .zero, size: stage.size), all = stage.scene.pages.map { stage.camera.toScreen($0.place.rect, stage.size) } + stage.scene.photos.map { stage.camera.toScreen($0.place.rect, stage.size) }
        let box = all.reduce(CGRect.null) { $0.union($1) }
        print("   covers \(Int(box.width / room.width * 100)) % of the width and \(Int(box.height / room.height * 100)) % of the height")
        run.expect("\(what): the year is in the window", stage.isHome && all.allSatisfy { room.insetBy(dx: -1, dy: -1).contains($0) })
    }
    // With KEEP=1 and the full book of the last run it goes on at once.
    if !(1...12).allSatisfy({ page(of: $0) != nil }) {
        if !model.year.months.isEmpty { model.edit { $0.months = []; return [] } }
        await run.settle()
        run.shot("01-empty"); fits("empty")

        // A month fills itself.
        let before = canvas.wall!.blocks.map(\.rect)
        model.fill(3)
        await run.frames("looking at March's photos") {
            for (i, part) in [0.2, 0.5, 0.75].enumerated() { await run.until("the photos are looked at") { model.fills[3]?.progress ?? 1 > part }; if i < 2 { run.shot("02-looking-\(i + 1)") } }
        }
        await run.until("March begins to show", within: 30) { !canvas.fills.isEmpty }
        run.expect("the book has the pages before they show", page(of: 3) != nil && model.canUndo && stage.scene.pages.contains { $0.month == 3 && $0.place.opacity == 0 })
        await run.frames("March fills itself") { await run.until("the show ends", within: 5) { canvas.fills.isEmpty }; await run.settle() }
        run.expect("no month moved", canvas.wall!.blocks.map(\.rect) == before)
        run.expect("everything arrived", stage.scene.pages.allSatisfy { $0.place.opacity == 1 } && canvas.staged(canvas.flat!.scene, stage: stage).photos == canvas.flat!.scene.photos)
        run.shot("03-march-is-full")

        // The same close enough to see it, picture by picture.
        stage.fly(to: .month(7)); await run.settle()
        model.fill(7)
        await run.until("July is looked at") { model.fills[7]?.progress ?? 0 > 0.4 }; await run.wait(0.2); run.shot("04-july-looking")
        run.expect("what was done in March can be undone meanwhile", model.canUndo)
        await run.dark(true); run.shot("04-july-looking-dark"); await run.dark(false)
        await run.until("July begins to show", within: 30) { !canvas.fills.isEmpty }
        for (i, time) in [0.45, 0.8, 1.2, 1.7, 2.3].enumerated() { await run.until("the show goes on") { canvas.fills.first?.time ?? 9 > time }; run.shot("05-july-\(i + 1)") }
        await run.settle(); run.shot("06-july-is-full")
        // Made again: the photos gather from the old pages first. Undone halfway.
        let first = page(of: 7)
        model.fill(7)
        await run.until("July is looked at again") { model.fills[7]?.progress ?? 0 > 0.3 }; await run.wait(0.1); run.shot("06-again-looking")
        await run.until("July begins to show again", within: 30) { !canvas.fills.isEmpty }
        for (i, time) in [0.4, 1.3].enumerated() { await run.until("the show goes on") { canvas.fills.first?.time ?? 9 > time }; run.shot("06-again-\(i + 1)") }
        model.undo(); await run.settle()
        run.expect("undone in the middle of the show", canvas.fills.isEmpty && page(of: 7) == first && stage.scene.pages.allSatisfy { $0.place.opacity == 1 })
        stage.fly(to: .all); await run.settle()

        // Two in line: one ended early, the other seen in another view.
        model.fill(8)
        await run.until("August begins to show", within: 30) { canvas.fills.first?.month == 8 }; await run.wait(0.7)
        let held = model.year
        run.click(CGPoint(x: 5, y: stage.size.height / 2)); await run.wait(0.05)
        run.expect("a click ends the show and changes nothing", canvas.fills.isEmpty && stage.scene.pages.allSatisfy { $0.place.opacity == 1 } && model.year.isLike(held) && stage.isHome)
        model.fill(2)
        await run.until("the next month gets its own show", within: 30) { canvas.fills.first?.month == 2 }
        await run.wait(0.5); stage.show(.flow); await run.wait(0.3)
        run.expect("another view shows the finished month", stage.scene.pages.contains { $0.month == 2 } && canvas.fills.isEmpty)
        stage.show(.canvas); stage.fly(to: .all); await run.settle()
        // With less motion.
        stage.isCalm = true; model.fill(9); await run.until("September is filled", within: 30) { page(of: 9) != nil }; await run.wait(0.1)
        run.expect("less motion: no show", canvas.fills.isEmpty && stage.scene.pages.allSatisfy { $0.place.opacity == 1 })
        stage.isCalm = false; await run.settle()
        // The others without looking at each photo, to save time.
        var filled = model.year
        for month in [1, 4, 5, 6, 10, 11, 12] {
            let photos = model.loose[month] ?? []
            var book = filled.fill(month: month, from: [Source(name: "Lake", photos: photos.dropLast(8))], quality: [:]) { _, _ in nil }.book
            for i in book.pages.indices { book.pages[i] = (try? await book.pages[i].laidOut(by: InRows())) ?? book.pages[i] }
            book.aside += photos.suffix(8)
            filled.put(book)
        }
        model.edit { $0 = filled; return [] }
        await run.settle()
    }
    await run.settle()
    run.shot("07-twelve"); fits("twelve")
    await run.dark(true); run.shot("07-twelve-dark"); await run.dark(false)

    // Carrying a spread.
    guard let july = run.july(atLeast: 6) else { return }
    let year = model.year
    func middle(_ spread: Spread) -> CGPoint { stage.rect(of: .spread(spread.id))?.middle ?? .zero }
    let from = middle(july[1]), to = middle(july[5])
    stage.view.point(to: from); await run.settle(); run.shot("08-pointing")
    run.expect("the spread under the pointer rises", stage.focused.hoveredSpread == july[1].id)
    await run.frames("carrying a spread") { await run.drag(from: from, to: to, seconds: 0.8); await run.wait(0.4) }
    run.shot("09-carrying")
    run.expect("no photo was picked up, and the book waits", stage.drag == nil && canvas.isCarrying && model.year.isLike(year))
    run.expect("the others made room", stage.scene.pages.first { $0.spread == july[2].id }?.place.rect.minX == canvas.wall!.block(7)!.cell(1).minX)
    run.press("\u{1b}", code: 53); await run.settle()
    run.expect("Escape puts it back", !canvas.isCarrying && model.year.isLike(year) && stage.isHome)
    await run.drag(from: from, to: to); run.release(at: to); stage.view.point(to: nil); await run.settle()
    var order = july.map(\.id); order.insert(order.remove(at: 1), at: 5)
    run.expect("the spread moved", model.year.spreads.filter { $0.month == 7 }.map(\.id) == order)
    model.undo(); await run.settle()
    run.expect("one undo brings it back", model.year.isLike(year))

    // Photos, from nearer: to another spread, and into another month beyond the edge of the window.
    stage.fly(to: .month(7)); await run.settle()
    func spot(_ photo: String) -> CGPoint { stage.scene.photos.first { $0.photo.id == photo && $0.home.page != nil }.flatMap { stage.rect(of: .photo($0.id)) }?.middle ?? .zero }
    let full = year.month(7)!.pages.filter { $0.placed.count > 1 }, a = full[1].placed[0], b = full[4].placed[1]
    stage.view.point(to: spot(a.id)); await run.settle(); run.shot("10-pointing-at-a-photo")
    run.expect("from nearer the photo rises, not the spread", canvas.pointed?.photo == a.id && stage.focused.hoveredSpread == nil)
    let goal = spot(b.id)
    await run.drag(from: spot(a.id), to: goal); await run.wait(0.3); run.shot("11-photo-to-another-page"); run.release(at: goal); stage.view.point(to: nil); await run.settle()
    run.expect("the photos changed places between spreads", model.year.page(of: a.id)?.id == full[4].id && model.year.page(of: b.id)?.id == full[1].id)
    model.undo(); await run.settle()
    let august = year.month(8)!.pages.first { $0.placed.count > 1 }!, block = canvas.wall!.block(8)!, here = canvas.wall!.block(7)!
    let start = stage.camera, room = CGRect(origin: .zero, size: stage.size).insetBy(dx: 80, dy: 80)
    print("from", here.rect, "to", block.rect)
    await run.drag(from: spot(a.id), to: room.middle)
    // As a hand looks for it: at the edges behind which it still lies, until it is there. August may be in another line of the wall.
    // The whole page has to be clear of the edges: at a corner near one the window would move on under the pointer.
    await run.until("the window moves along", within: 8) {
        guard let at = stage.scene.pages.first(where: { $0.id == august.id }).map({ stage.camera.toScreen($0.place.rect, stage.size) }) else { return false }
        if room.contains(at) { stage.view.pressMove(to: at.middle, time: CACurrentMediaTime()); return true }
        let x = at.minX < room.minX ? 4 : at.maxX > room.maxX ? stage.size.width - 4 : at.midX, y = at.minY < room.minY ? 4 : at.maxY > room.maxY ? stage.size.height - 4 : at.midY
        stage.view.pressMove(to: CGPoint(x: x, y: y), time: CACurrentMediaTime())
        return false
    }
    run.expect("only the camera moved", stage.camera.zoom == start.zoom && model.year.isLike(year))
    func name(_ page: UUID?) -> String {
        guard let page, let month = model.year.months.first(where: { $0.pages.contains { $0.id == page } }) else { return "no page" }
        return "page \((month.pages.firstIndex { $0.id == page } ?? 0) + 1) of month \(month.month)"
    }
    /// What a photo let go of at this point of the window falls on, in the scene as it is now.
    func under(_ p: CGPoint) -> (page: UUID?, name: String) {
        switch stage.hit(p) {
        case .page(let page): return (page.id, page.month == nil ? "the cover" : name(page.id))
        case .photo(let photo):
            if case .loose(let month) = photo.home { return (nil, "the tray of month \(month)") }
            return (photo.home.page, photo.home.page.map { name($0) } ?? "the cover")
        case .label(let label): return (nil, "the name \(label.text)")
        case nil: return (nil, "nothing")
        }
    }
    // The hand goes on to the page and lets go once the photo is over it and the window stands. Within 64 points of an edge the window still moves along,
    // and the page goes on under a hand that holds still: so it takes the corner nearest to the middle of the window, and follows the page until it rests.
    var hand = stage.view.pointer ?? room.middle, stood = stage.camera
    await run.until("the photo is held over the page in August, and the window stands", within: 4) {
        guard let there = stage.rect(of: .page(august.id)) else { return false }
        let corner = CGPoint(x: there.midX < stage.size.width / 2 ? there.maxX - 3 : there.minX + 3, y: there.midY < stage.size.height / 2 ? there.maxY - 3 : there.minY + 3)
        let stands = stage.camera == stood
        stood = stage.camera
        if hypot(corner.x - hand.x, corner.y - hand.y) > 0.5 { hand = corner; stage.view.pressMove(to: corner, time: CACurrentMediaTime()); return false }
        return stands && Drag.push(at: hand, stage.size, .canvas) == nil && under(hand).page == august.id
    }
    print("let go at", hand, "over", under(hand).name, "with the goal", stage.drag?.goal.map { "\($0)" } ?? "none", "while the window", Drag.push(at: hand, stage.size, .canvas) == nil && stage.camera == stood ? "stands" : "moves along")
    run.release(at: hand); await run.settle()
    run.expect("the photo is in the other month", model.year.page(of: a.id)?.id == august.id && model.year.month(7)!.page(of: a.id) == nil)
    print("   the photo is on", name(model.year.page(of: a.id)?.id))
    run.shot("12-into-another-month")
    model.undo(); await run.settle()
    run.expect("undo brings it home", model.year.isLike(year))

    // The small map, with real clicks.
    func onMap(_ p: CGPoint) -> CGPoint { canvas.map.convert(canvas.map.windowPoint(p), to: nil) }
    func mouse(_ type: NSEvent.EventType, _ p: CGPoint) {
        if let window = run.window, let event = NSEvent.mouseEvent(with: type, location: onMap(p), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { window.sendEvent(event) }
    }
    let far = canvas.wall!.block(12)!.rect.middle, zoom = stage.camera.zoom
    mouse(.leftMouseDown, far); mouse(.leftMouseUp, far); await run.settle()
    run.expect("a click on the map travels there", stage.month == 12 && stage.camera.zoom == zoom)
    await run.frames("dragging in the map") {
        let a = CGPoint(x: stage.camera.x, y: stage.camera.y), b = canvas.wall!.block(1)!.rect.middle
        mouse(.leftMouseDown, a)
        for i in 1...50 { mouse(.leftMouseDragged, CGPoint(x: mix(a.x, b.x, Double(i) / 50), y: mix(a.y, b.y, Double(i) / 50))); await run.wait(0.01) }
        mouse(.leftMouseUp, b); await run.settle()
    }
    run.expect("dragging in the map takes the window along", stage.month == 1)
    run.shot("13-map"); await run.dark(true); run.shot("13-map-dark"); await run.dark(false)

    func isCovered(_ p: CGPoint) -> Bool { stage.view.isCovered(at: stage.view.convert(p, to: nil)) }
    run.expect("only what no control covers reacts to the pointer", !isCovered(CGPoint(x: 400, y: 300)) && isCovered(CGPoint(x: stage.size.width - 60, y: stage.size.height - 60)) && isCovered(CGPoint(x: stage.size.width / 2, y: stage.size.height - 40)))

    // In and out.
    func twice(_ p: CGPoint) { run.click(p); stage.view.pressDown(at: p, time: CACurrentMediaTime(), clicks: 2); stage.view.pressUp(at: p, time: CACurrentMediaTime(), clicks: 2) }
    stage.fly(to: .all); await run.settle()
    await run.until("the map is gone in the whole year", within: 1) { canvas.map.window == nil }
    twice(stage.rect(of: .label("month 7"))!.middle); await run.settle()
    run.expect("twice on a name flies to the month", stage.month == 7 && !stage.isHome && !stage.focused.isClose)
    await run.frames("a click flies in") { run.click(middle(july[2])); await run.settle() }
    run.expect("the spread is open", stage.focused.isClose && stage.focused.spread == july[2].id); run.shot("14-close")
    await run.frames("twice flies out") { twice(middle(july[2])); await run.settle() }
    run.expect("back in the month", stage.month == 7 && !stage.focused.isClose && !stage.isHome)
    run.press("\u{1b}", code: 53); await run.settle()
    run.expect("Escape goes back to the year", stage.isHome)
    twice(middle(july[2])); await run.settle()
    run.expect("twice on a spread is no way in and out again", stage.focused.isClose)
    // The menu's Zoom Out, first thing after flying there.
    let near = stage.camera.zoom
    stage.zoomStep(-0.5); await run.settle()
    run.expect("zooming out with the keys stays out", stage.camera.zoom < near * 0.8)

    // Undo takes away the pages that are open: the camera goes to the last ones that are left.
    if let tools = stage.tools as? Tools, let last = july.last?.left {
        stage.fly(to: .spread(july.last!.id)); await run.settle()
        stage.select(nil, page: last.id); tools.addPage(); tools.addPage(); await run.settle()
        run.expect("the new pages are open", stage.focused.isClose && stage.focused.spread != july.last!.id)
        while !model.year.isLike(year), model.canUndo { model.undo() }
        await run.settle(); await run.wait(0.2); await run.settle()
        run.expect("the camera is not left at an empty place", stage.focused.isClose && stage.focused.spread == july.last!.id)
        let there = canvas.camera(for: .spread(july.last!.id), model.year, loose: stage.loose, size: stage.size, from: stage.camera)
        run.expect("and they stand in the middle", abs(stage.camera.x - there.x) * there.zoom < 2 && abs(stage.camera.y - there.y) * there.zoom < 2)
        run.shot("15-new-pages-undone")

        // Far more photos in the tray than its row can hold.
        model.edit { year in
            let ids = (year.month(7)?.pages ?? []).dropFirst(4).map(\.id)
            year.edit(month: 7) { book in for id in ids { book.deletePage(id) } }
            return []
        }
        await run.settle(); stage.fly(to: .month(7)); await run.settle(); run.shot("21-full-tray-month")
        stage.fly(to: .spread(july[1].id)); await run.settle()
        run.expect("the row holds some of them, and a button says how many there are", canvas.waiting(on: stage) > CanvasPlacement.mostInTray)
        run.shot("21-full-tray"); await run.dark(true); run.shot("21-full-tray-dark"); await run.dark(false)
        tools.showLoose(); await run.settle(); await run.wait(0.5); run.shot("21-full-tray-side-bar")
        run.expect("the side bar shows what is not in the book", tools.open == .photos && tools.browser.onlyNew)
        tools.show(nil); tools.browser.onlyNew = false
        stage.show(.book); tools.isTrayOpen = true; await run.settle(); await run.wait(0.5); run.shot("21-full-tray-book"); tools.isTrayOpen = false
        stage.show(.canvas); model.edit { $0 = year; return [] }; await run.settle()
    }
    stage.fly(to: .all); await run.settle()

    // The wall for other books and windows.
    let sizes = [("wide", CGSize(width: 1440, height: 600)), ("narrow", CGSize(width: 860, height: 900))]
    func windows(_ name: String) async {
        for (shape, size) in sizes { run.window?.setContentSize(size); await run.settle(); run.shot("20-\(name)-\(shape)"); fits("\(name) \(shape)") }
    }
    await windows("twelve")
    model.edit { $0.months.removeAll { [1, 4, 6, 11, 12].contains($0.month) }; return [] }; await run.settle(); await windows("seven")
    model.edit { $0.months.removeAll { $0.month != 7 }; return [] }; await run.settle(); await windows("one")
    run.window?.setContentSize(CGSize(width: 1440, height: 900)); await run.settle(); run.shot("20-one")
    model.edit { $0.months = []; return [] }; await run.settle(); await windows("empty")
    run.expect("every “Make pages” has the same form", Set(stage.view.pins.filter { $0.pin.side == .end && !$0.host.isHidden }.map(\.form)).count == 1)
    model.edit { $0 = year; return [] }  // for KEEP=1
    run.expect("no problem came up", model.problem == nil)
}
#endif
