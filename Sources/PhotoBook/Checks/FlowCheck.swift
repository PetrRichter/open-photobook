#if CHECKS
import AppKit
import BookCore

/// Run with ./check.sh Flow: the way from pages over rows to the wall and back, names at the top, scrubber, editing in rows, windows of other sizes.
@MainActor func flowCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage
    if model.year.month(7) == nil { for month in [7, 3, 5] { model.fill(month) } }
    await run.until("three months are filled", within: 40) { model.fills.isEmpty }
    await run.settle()
    guard let july = run.july(atLeast: 4) else { return }
    let flow = stage.placement(for: .flow) as! FlowPlacement
    func rect(_ id: PhotoID) -> CGRect { stage.rect(of: .photo(id)) ?? .zero }
    func pictures(_ name: String) async { await run.settle(); run.shot(name); await run.dark(true); run.shot(name + "-dark"); await run.dark(false) }
    func pinch(_ amounts: [Double], at p: CGPoint) async {
        stage.placement.pinch(0, .began, at: p, stage: stage)
        for amount in amounts { stage.placement.pinch(amount, .changed, at: p, stage: stage); await run.wait(0.012) }
        stage.placement.pinch(0, .ended, at: p, stage: stage)
    }

    // From the pages to the rows, held at a photo.
    stage.show(.flow); stage.fly(to: .spread(july[2].id)); await run.settle()
    await pictures("1-pages")
    let held = stage.scene.photos.first { $0.photo.id == july[2].left!.placed[0].id && $0.home.page != nil }!.id, at = rect(held).middle
    var strays = 0.0
    for m in stride(from: 1.0, through: 0, by: -0.02) { flow.setMorph(m, at: at, stage: stage); await run.wait(0.012); strays = max(strays, abs(rect(held).midY - at.y)) }
    flow.setMorph(0, at: at, stage: stage)
    print("strays by", strays)
    run.expect("the photo under the pointer keeps its height", strays < 50 && stage.camera.morph == 0)
    await run.settle()
    run.expect("in rows nothing is moved", stage.camera.rows == 0)
    await pictures("4-rows")
    flow.setMorph(0.3, at: at, stage: stage); await pictures("3-morph-30")
    flow.setMorph(0.7, at: at, stage: stage); await pictures("2-morph-70")
    await run.frames("the morph to rows") { flow.morph(to: 0, stage: stage); await run.settle() }
    await run.frames("the morph to the wall") { flow.morph(to: -1, stage: stage); await run.wait(0.45); run.expect("on the way", stage.camera.morph < 0 && stage.camera.morph > -1); await run.settle() }
    run.expect("the wall fits the window", stage.camera.morph == -1 && stage.scene.photos.allSatisfy { CGRect(origin: .zero, size: stage.size).insetBy(dx: -1, dy: -1).contains(stage.camera.toScreen($0.place.rect, stage.size)) })
    run.expect("the closed book is there", flow.book.isShowing)
    await pictures("5-wall")

    // A month in the wall shows its pages; a click goes there.
    let cell = stage.scene.photos.first { $0.photo.id == july[0].left!.placed[0].id && $0.home.page != nil }.map { rect($0.id).middle }!
    await run.frames("a month arranges itself") { stage.view.point(to: cell); await run.wait(0.3); run.shot("6-wall-pointing-on-the-way"); await run.settle() }
    run.shot("6-wall-pointing")
    run.expect("its photos lie on its pages", stage.scene.pages.filter { $0.month == 7 }.allSatisfy { $0.place.opacity == 1 })
    stage.view.point(to: nil); await run.settle()
    if let name = stage.scene.labels.first(where: { $0.id == "wall 3" }) { run.realClick(stage.camera.toScreen(CGPoint(x: name.place.rect.minX + 12, y: name.place.rect.midY), stage.size)) }
    await run.wait(0.4); flow.setMorph(-0.5, stage: stage); await run.settle()
    run.expect("no button is left without its name", (1...12).allSatisfy { stage.rect(of: .label("month \($0)")) == nil })
    await pictures("7-between-wall-and-rows")
    flow.morph(to: -1, stage: stage); await run.settle()
    await run.frames("from the wall to a month") { stage.fly(to: .month(3)); await run.settle() }
    run.expect("a month of the wall opens in rows", stage.camera.morph == 0 && stage.month == 3)
    flow.morph(to: 1, stage: stage); await run.settle()
    await run.frames("straight from pages to the wall") { flow.morph(to: -1, stage: stage); await run.settle() }
    flow.morph(to: 1, stage: stage); await run.wait(0.4)
    let other = stage.scene.photos.first { $0.home.page == july[2].left!.id }!.id, otherWas = rect(other)
    flow.setMorph(3 - 2 * stage.camera.morph, stage: stage); await run.wait(0.05)
    run.expect("the control takes over without a jump", hypot(rect(other).midX - otherWas.midX, rect(other).midY - otherWas.midY) < 60)
    flow.morph(to: 1, stage: stage); await run.settle()
    run.expect("and back to the same month", stage.camera.morph == 1 && stage.month == 3)

    // Names and scrubber.
    stage.fly(to: .spread(july[1].id)); await run.settle()
    await run.frames("scrolling") { for _ in 0..<60 { stage.pan(by: CGSize(width: 0, height: -24)); await run.wait(0.008) } }
    let name = stage.rect(of: .label("month 7")) ?? .zero
    print("July's name at", name)
    run.expect("the month's name stays below the title", name.minY >= 56 && name.minY < 64)
    run.shot("8-names")
    let rail = flow.rail
    run.expect("the scrubber is there", rail.shown.isHere && rail.window != nil)
    // From three quarters up to the first mark that is a spread: a month without pages has a mark too, but nothing to show.
    for part in stride(from: 0.75, through: 0.2, by: -0.01) { rail.point(to: rail.bounds.height * part); await run.wait(0.05); if rail.shown.stop?.spread != nil { break } }
    await run.wait(0.6)
    await run.expectSoon("it shows a small spread") { rail.shown.stop?.spread != nil && !rail.shown.pictures.isEmpty }
    run.shot("9-scrubber")
    await run.frames("travelling") {
        rail.hold(at: rail.bounds.height * 0.6)
        for i in 0...40 { rail.pull(to: rail.bounds.height * (0.6 - 0.56 * Double(i) / 40)); await run.wait(0.012) }
        rail.letGo(isOver: false); await run.settle()
    }
    run.expect("dragging it travels to the start", stage.camera.y < stage.size.height)
    await run.dark(true); rail.point(to: rail.bounds.height * 0.45); await run.wait(0.5); run.shot("9-scrubber-dark"); rail.point(to: nil); await run.dark(false)

    // Editing in rows.
    stage.fly(to: .spread(july[2].id)); await run.settle(); flow.morph(to: 0, stage: stage); await run.settle()
    func inRow(_ photo: String) -> CGRect { stage.scene.photos.first { $0.photo.id == photo && $0.home.page != nil }.map { rect($0.id) } ?? .zero }
    // Two photos of different spreads that stand close to each other in the rows, brought to the middle of the window as a hand would by scrolling.
    let here = july[2].left!, before = model.year, away = july.filter { $0.id != july[2].id }.flatMap { [$0.left, $0.right] }.compactMap { $0 }
    let pairs: [(a: Placed, b: Placed, there: Page)] = here.placed.flatMap { a in away.flatMap { page in page.placed.map { (a, $0, page) } } }
    func apart(_ pair: (a: Placed, b: Placed, there: Page)) -> Double { let a = inRow(pair.a.id).middle, b = inRow(pair.b.id).middle; return hypot(a.x - b.x, a.y - b.y) }
    guard let (a, b, there) = pairs.min(by: { apart($0) < apart($1) }) else { return run.expect("two pages have photos", false) }
    stage.pan(by: CGSize(width: 0, height: stage.size.height / 2 - (inRow(a.id).midY + inRow(b.id).midY) / 2)); await run.settle()
    print("the two photos at", inRow(a.id), inRow(b.id))
    run.realClick(inRow(a.id).middle); await run.wait(0.3)
    run.expect("a click selects in rows", stage.focused.photo?.photo == a.id && stage.camera.morph == 0)
    run.shot("10-selected")
    func others() -> [CGRect] { here.placed.filter { $0.id != a.id }.map { inRow($0.id) } }
    let stood = others()
    await run.drag(from: inRow(a.id).middle, to: inRow(b.id).middle); await run.wait(0.6); run.shot("11-dragging-in-rows")
    let moved = zip(stood, others()).map { hypot($0.minX - $1.minX, $0.minY - $1.minY) }.max() ?? 0
    print("the others moved by", moved)
    run.expect("the other photos stay", moved < 1 && others().allSatisfy { $0.width > 40 })
    run.expect("the page that would change is shown", stage.scene.pages.contains { $0.id == there.id } && stage.drag?.goal == .swap(b.id) && model.year.isLike(before))
    stage.back(); run.release(at: .zero); await run.settle()
    run.expect("Escape puts it back", model.year.isLike(before) && stage.drag == nil && stage.kind == .flow)
    let to = inRow(b.id).middle
    await run.drag(from: inRow(a.id).middle, to: to); run.release(at: to); await run.settle()
    run.expect("they changed places", model.year.page(of: a.id)?.id == there.id && model.year.page(of: b.id)?.id == here.id)
    model.undo(); await run.settle()
    run.realClick(inRow(a.id).middle); await run.wait(0.2); run.press("\u{7f}", code: 51); await run.settle()
    run.expect("Delete makes it loose", model.year.page(of: a.id) == nil)
    model.undo(); await run.settle()
    let was = stage.focused.spread
    run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await run.settle()
    run.expect("the right arrow goes on", stage.focused.spread != was && stage.camera.morph == 0)
    run.expect("VoiceOver finds photos", run.spoken.contains { $0.isInSight && $0.accessibilityLabel()?.hasPrefix("Photo, ") == true })

    // Other windows.
    for (name, size) in [("12-small", CGSize(width: 820, height: 560)), ("13-wide", CGSize(width: 1700, height: 860))] {
        run.window?.setContentSize(size); await run.settle(); run.shot(name + "-rows")
        flow.morph(to: -1, stage: stage); await run.settle(); run.shot(name + "-wall")
        flow.morph(to: 1, stage: stage); await run.settle(); run.shot(name + "-pages")
        flow.morph(to: 0, stage: stage); await run.settle()
    }
    run.window?.setContentSize(CGSize(width: 1440, height: 900)); await run.settle()

    // Without motion, and out over the end.
    stage.isCalm = true
    flow.morph(to: -1, stage: stage); await run.wait(0.1)
    run.expect("less motion: the wall is simply there", stage.camera.morph == -1)
    stage.isCalm = false
    await run.frames("from the wall to Canvas") { await pinch(Array(repeating: -0.05, count: 9), at: CGPoint(x: 700, y: 450)); await run.wait(0.2); run.shot("14-to-canvas"); await run.settle() }
    run.expect("pinching on over the wall opens Canvas", stage.kind == .canvas && stage.isHome)
    run.expect("no problem came up", model.problem == nil)
}
#endif
