#if CHECKS
import AppKit
import BookCore

/// Run with ./check.sh Pictures: fills all months and takes the pictures for the website and the README, light and dark. PB_DEMO names the photos,
/// PB_COVER the photo on the cover (a part of its file name), PB_SPREAD which double page of July is open. KEEP=1 skips the filling.
@MainActor func picturesCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage, env = ProcessInfo.processInfo.environment
    stage.isCalm = true; await run.dark(false)
    let front = env["PB_COVER"].flatMap { name in model.loose.values.joined().first { $0.id.contains(name) } }
    let empty = (1...12).filter { model.year.month($0) == nil && model.canFill($0) }
    empty.forEach(model.fill)
    guard await run.until("all months are filled", within: 80, { model.fills.isEmpty }) else { return }
    if let front { model.edit { $0.cover.setPhoto(front, on: .front); return [] } }
    stage.isCalm = false
    let july = model.year.spreads.filter { $0.month == 7 }, open = july[min(Int(env["PB_SPREAD"] ?? "") ?? 2, july.count - 1)]
    if let film = env["PB_FILM"] { return await filmed(film, open, run) }
    func both(_ name: String) async { await run.settle(); run.shot(name); await run.dark(true); await run.settle(); run.shot(name + "-dark"); await run.dark(false) }

    stage.show(.canvas); stage.fly(to: .all); await both("canvas")
    stage.fly(to: .month(7)); await both("canvas-month")
    stage.show(.flow); stage.fly(to: .spread(open.id)); await both("flow-pages")
    if let flow = stage.placement as? FlowPlacement {
        for (name, morph) in [("flow-morph", 0.55), ("flow-rows", 0), ("flow-wall", -1)] {
            flow.setMorph(morph, at: CGPoint(x: stage.size.width / 2, y: stage.size.height / 2), stage: stage); await both(name)
        }
        flow.setMorph(1, at: CGPoint(x: stage.size.width / 2, y: stage.size.height / 2), stage: stage)
    }
    stage.show(.live); stage.fly(to: .spread(open.id)); await both("live")
    stage.show(.book); stage.fly(to: .spread(open.id)); await both("book-open")
    if let book = stage.placement as? BookPlacement {
        func corner(_ x: Double, _ y: Double) -> CGPoint { let s = book.turner.shape; return CGPoint(x: s.middle.x + x * s.side, y: s.middle.y + y * s.side) }
        await run.drag(from: corner(0.97, 0.46), to: corner(0.1, 0.12)); await run.wait(0.4); run.shot("book-turning")
        await run.dark(true); run.shot("book-turning-dark"); await run.dark(false)
        run.release(at: corner(0.9, 0.4)); await run.settle()
        run.press("\u{1b}", code: 53); await run.settle(); await run.wait(1.2); await both("book-closed")
    }
}
/// PB_FILM=flow|book, with the books of the pictures (KEEP=1): 48 pictures of photos leaving their pages, or of a page being turned, that
/// `film.swift` of the website plays backwards and forwards. PB_DARK=1 takes them at night. One film a run, or 90 s are not enough.
@MainActor private func filmed(_ film: String, _ open: Spread, _ run: CheckRun) async {
    let stage = run.stage, last = 47
    await run.dark(ProcessInfo.processInfo.environment["PB_DARK"] != nil)
    stage.show(film == "flow" ? .flow : .book); stage.fly(to: .spread(open.id)); await run.settle()
    func still() async { await run.wait(0.03); await run.until("it rests", within: 3) { stage.view.isResting && stage.pictures.isIdle } }
    if let flow = stage.placement as? FlowPlacement {
        let middle = CGPoint(x: stage.size.width / 2, y: stage.size.height / 2)
        // Once there and back, so that every picture is loaded before the first one is taken.
        flow.setMorph(0, at: middle, stage: stage); await run.settle(); flow.setMorph(1, at: middle, stage: stage); await run.settle()
        for i in 0...last { flow.setMorph(1 - smooth(Double(i) / Double(last)), at: middle, stage: stage); await still(); run.shot(String(format: "%02d", i)) }
    } else if let book = stage.placement as? BookPlacement {
        let s = book.turner.shape
        func hand(_ part: Double) -> CGPoint { CGPoint(x: s.middle.x + cos(part * .pi) * 0.97 * s.side, y: s.middle.y + (0.46 - 0.3 * sin(part * .pi)) * s.side) }
        await run.wait(1); run.shot("00"); stage.view.pressDown(at: hand(0), time: CACurrentMediaTime())
        for i in 1...last { stage.view.pressMove(to: hand(smooth(Double(i) / Double(last))), time: CACurrentMediaTime()); await run.wait(0.25); run.shot(String(format: "%02d", i)) }
    }
}
#endif
