#if CHECKS
import BookCore
import Foundation

/// Run with ./check.sh Stage: camera, switching, filling, dragging and undo, in Canvas and Flow.
@MainActor func stageCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage
    await run.settle()
    run.shot("01-empty-year")

    // Filling, first alone and cancelled, then many in line.
    if model.year.pages.isEmpty {
        model.fill(7)
        await run.until("filling shows progress") { model.fills[7]?.progress ?? 0 > 0.2 }
        run.shot("02-filling")
        model.cancelFill(7)
        await run.wait(0.4)
        run.expect("a cancelled fill leaves nothing", model.fills.isEmpty && model.year.pages.isEmpty)
        for month in [7, 3, 5, 6, 8, 9, 10] { model.fill(month) }
        await run.until("July is filled", within: 30) { model.year.month(7) != nil }
        for i in 1...4 { await run.wait(0.12); run.shot("03-photos-fly-\(i)") }
        await run.until("seven months are filled", within: 50) { model.fills.isEmpty }
    }
    await run.settle()
    run.expect("all pages are arranged", !model.year.pages.contains(where: \.needsLayout))
    run.shot("04-year")
    await run.dark(true); run.shot("05-year-dark"); await run.dark(false)

    // Flying.
    guard let july = run.july(atLeast: 6) else { return }
    let spread = july[2]
    await run.frames("pointing across the year") {
        for other in model.year.spreads.dropFirst().prefix(24) { stage.view.point(to: stage.rect(of: .spread(other.id))?.middle); await run.wait(0.08) }
        stage.view.point(to: nil); await run.settle()
    }
    await run.frames("flying to July") { stage.fly(to: .month(7)); await run.wait(0.45); run.shot("06-on-the-way"); await run.settle() }
    run.shot("07-month")
    await run.frames("flying to a spread") { stage.fly(to: .spread(spread.id)); await run.settle() }
    run.expect("the spread is under the eye", stage.focused.spread == spread.id && stage.focused.isClose)
    run.shot("08-close")
    await run.dark(true); run.shot("09-close-dark"); await run.dark(false)
    await run.frames("flying out") { stage.fly(to: .all); await run.wait(1.3) }
    await run.frames("flying back") { stage.fly(to: .spread(july[5].id)); await run.settle() }
    await run.frames("zooming with the wheel") {
        for i in 0..<60 { stage.zoom(by: i < 30 ? -0.06 : 0.06, at: CGPoint(x: 700, y: 400), within: 0.3...20, quickly: false); await run.wait(0.012) }
        await run.settle()
    }

    // Dragging between two spreads, seen from the middle distance.
    stage.fly(to: .month(7)); await run.settle()
    let pages = model.year.month(7)!.pages.filter { $0.placed.count > 1 }
    let a = pages[1].placed[0], b = pages[4].placed[1], before = model.year
    func place(_ photo: String) -> CGPoint { stage.scene.photos.first { $0.photo.id == photo && $0.home.page != nil }.flatMap { stage.rect(of: .photo($0.id)) }?.middle ?? .zero }
    await run.frames("dragging") { await run.drag(from: place(a.id), to: place(b.id)) }
    run.shot("10-dragging")
    await run.wait(0.5); run.shot("11-preview")
    run.expect("the book waits for the drop", model.year == before)
    stage.back()
    run.expect("Escape puts the photo back", stage.drag == nil && model.year == before)
    run.release(at: .zero)
    await run.settle()
    // As a person drags: a photo that rose under the pointer.
    stage.view.point(to: place(a.id)); await run.settle()
    run.expect("the photo rises under the pointer", (stage.placement as? CanvasPlacement)?.pointed?.photo == a.id)
    let to = place(b.id)
    await run.drag(from: place(a.id), to: to); run.release(at: to); stage.view.point(to: nil)
    await run.settle()
    run.expect("the two photos changed places", model.year.page(of: a.id)?.id == pages[4].id && model.year.page(of: b.id)?.id == pages[1].id)
    model.undo(); await run.settle()
    run.expect("undo brings them back", model.year.page(of: a.id)?.id == pages[1].id && model.year.page(of: b.id)?.id == pages[4].id)
    model.redo(); model.undo(); await run.settle()
    // Off the page, and from the loose photos back onto one.
    let first = stage.rect(of: .page(model.year.month(7)!.pages[0].id)) ?? .zero, edge = CGPoint(x: first.minX - 15, y: first.midY)
    await run.drag(from: place(a.id), to: edge); run.release(at: edge); await run.settle()
    run.expect("dropped beside the pages it is loose", model.loose[7]?.contains { $0.id == a.id } == true && model.year.page(of: a.id) == nil)
    if let loose = stage.scene.photos.first(where: { $0.photo.id == a.id }), let from = stage.rect(of: .photo(loose.id)), let page = stage.rect(of: .page(pages[1].id)) {
        let corner = CGPoint(x: page.minX + 4, y: page.minY + 4)
        await run.drag(from: from.middle, to: corner); run.release(at: corner); await run.settle()
        run.expect("a loose photo lands on a page", model.year.page(of: a.id)?.id == pages[1].id)
    }
    while model.canUndo, model.year.month(7) != before.month(7) { model.undo() }

    // Flow, with the same spread under the eye.
    stage.fly(to: .spread(spread.id)); await run.settle()
    await run.frames("switching to Flow") { stage.show(.flow); await run.wait(0.25); run.shot("12-switching"); await run.settle() }
    run.expect("the spread stays under the eye", stage.focused.spread == spread.id)
    run.shot("13-flow-pages")
    await run.dark(true); run.shot("14-flow-pages-dark"); await run.dark(false)
    let flow = stage.placement as! FlowPlacement
    await run.frames("the morph to photos") { flow.morph(to: 0, stage: stage); await run.settle() }
    run.expect("photos stand in rows", stage.camera.morph == 0 && stage.camera.rows == 0)
    run.shot("15-flow-photos")
    for (i, m) in [0.25, 0.5, 0.75].enumerated() { flow.setMorph(m, stage: stage); await run.settle(); run.shot("16-morph-\(i + 1)") }
    await run.dark(true); run.shot("17-morph-dark"); await run.dark(false)
    await run.frames("the morph to pages") { flow.morph(to: 1, stage: stage); await run.settle() }
    await run.frames("scrolling Flow") { for _ in 0..<90 { stage.pan(by: CGSize(width: 0, height: -45)); await run.wait(0.008) } }
    stage.fly(to: .all); await run.settle(); run.shot("18-flow-top")
    stage.fly(to: .month(4)); await run.settle(); run.shot("19-flow-empty-month")
    stage.fly(to: .spread(spread.id)); await run.settle()
    let there = stage.focused.spread
    await run.frames("switching to Canvas") { stage.show(.canvas); await run.settle() }
    run.expect("the spread is still under the eye", stage.focused.spread == there)
    run.shot("20-canvas-again")
    for kind in [ViewKind.live, .book] { stage.show(kind); await run.settle(); run.shot("21-\(kind.name)") }
    run.expect("no problem came up", model.problem == nil)
}
#endif
