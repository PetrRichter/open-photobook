#if CHECKS
import AppKit
import BookCore
import SwiftUI

/// Fills some months before anyone watches, so that the show opens with a book. show.command keeps these books for the next time.
@MainActor func showPrepare(_ run: CheckRun) async {
    for month in [3, 5, 8, 10] where run.model.year.month(month) == nil { run.model.fill(month) }
    await run.until("the months are filled", within: 80) { run.model.fills.isEmpty }
    await run.settle()
}

/// Started with show.command: plays the best moments in the real window, at the pace of a quick hand, and then leaves the window to
/// whoever watches. Nothing waits until all is still: a beat is a fixed time. A moment whose photo or page is missing is skipped.
@MainActor func showcase(_ run: CheckRun) async {
    let model = run.model, stage = run.stage, view = stage.view, env = ProcessInfo.processInfo.environment
    var hand = CGPoint(x: 720, y: 620)
    /// Taking a picture halts the window for a moment, so only a test of the show does it.
    func shot(_ name: String) { if env["PB_PICTURES"] != nil { run.shot(name) } }
    func say(_ text: String) { print(String(format: "%5.1f s  ", CACurrentMediaTime() - start) + text); withAnimation(.smooth(duration: 0.2)) { Caption.shared.text = text } }
    let start = CACurrentMediaTime()
    func photo(_ id: String) -> CGPoint? { stage.scene.photos.first { $0.photo.id == id && $0.home.page != nil }.flatMap { stage.rect(of: .photo($0.id)) }?.middle }
    func beat(_ seconds: Double) async { await run.wait(seconds) }
    /// Until the camera is there; the last small springs may still move.
    func arrive() async { await beat(0.1); await run.until("the camera arrives", within: 4) { !stage.isMoving }; await beat(0.1) }
    func go(to goal: CGPoint, _ seconds: Double = 0.28, pressed: Bool = false) async {
        let from = hand, start = CACurrentMediaTime()
        var part = 0.0
        while part < 1 {
            part = min((CACurrentMediaTime() - start) / seconds, 1)
            hand = CGPoint(x: mix(from.x, goal.x, smooth(part)), y: mix(from.y, goal.y, smooth(part)))
            Caption.shared.hand = hand
            if pressed { view.pressMove(to: hand, time: CACurrentMediaTime()) } else { view.point(to: hand) }
            await run.wait(0.008)
        }
    }
    func press() { Caption.shared.isPressed = true; view.pressDown(at: hand, time: CACurrentMediaTime()) }
    func letGo() { Caption.shared.isPressed = false; run.release(at: hand) }
    func click(_ p: CGPoint) async { await go(to: p); press(); await beat(0.07); letGo() }
    func carry(_ from: CGPoint, _ to: CGPoint, _ name: String? = nil) async {
        await go(to: from); press(); await go(to: to, 0.5, pressed: true); await beat(0.35); if let name { shot(name) }
        letGo(); await beat(0.75)
    }
    func scroll(_ dy: Int32, _ times: Int) async { for _ in 0..<times { run.scroll(dy); await run.wait(0.008) } }

    run.window?.center(); run.window?.orderFrontRegardless(); NSApp.activate(ignoringOtherApps: true)
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))  // so that SwiftUI names its controls
    run.keepSmallPictures()
    await run.settle()

    stage.intro.open(); await run.until("the grey photos lie there", within: 3) { view.hasScatter }
    await beat(2.2); shot("0-intro"); stage.intro.goOn(); await beat(2.2); stage.intro.goOn(); await beat(0.45); shot("0b-opening")
    await run.until("the book is open", within: 3) { !view.isOpening }
    say("One year. One book."); await beat(0.5); shot("1-year")
    for spread in model.year.spreads.dropFirst().prefix(12) { if let r = stage.rect(of: .spread(spread.id)) { await go(to: r.middle, 0.13) } }
    if model.year.month(7) == nil {
        say("One click fills a month")
        if let r = stage.rect(of: .loose(7)) { await go(to: r.middle, 0.2) }
        Caption.shared.isPressed = true; model.fill(7); await beat(0.25); shot("1b-click"); Caption.shared.isPressed = false
        stage.fly(to: .month(7))
        await run.until("July is filled", within: 40) { model.year.month(7) != nil }
        await beat(1); shot("2-filling")
        await run.until("July has its pages", within: 20) { model.fills.isEmpty && (stage.placement as? CanvasPlacement)?.fills.isEmpty != false }
    }

    say("It shows you how"); stage.guide.start(); await beat(1.6); stage.guide.next(); await beat(1.6); shot("2b-guide"); stage.guide.leave()

    let july = model.year.spreads.filter { $0.month == 7 }
    guard july.count > 2, let left = july[2].left, let right = july[2].right, left.placed.count > 1, right.placed.count > 1 else { return await over() }
    func now(_ page: Page) -> Page { model.year.page(page.id) ?? page }
    stage.fly(to: .spread(july[2].id)); await arrive()
    say("Drag to swap")
    if let from = photo(left.placed[0].id), let to = photo(right.placed[0].id) { await carry(from, to, "3-swap") }
    say("Undo"); model.undo(); await beat(0.6)
    if let spare = stage.scene.photos.first(where: { $0.home == .loose(7) }).flatMap({ stage.rect(of: .photo($0.id)) }), let page = stage.rect(of: .page(right.id)) {
        say("Drop one in"); await carry(spare.middle, CGPoint(x: page.minX + 12, y: page.midY), "4-add")
    }

    if let tools = stage.tools as? Tools {
        func visit(_ control: String) async { if let r = run.control(control) { await go(to: r.middle, 0.12) } }
        if let spot = photo(left.placed[1].id) {
            say("Crop"); await click(spot); await beat(0.2); tools.startCrop()
            for i in 0..<40 { tools.zoomCrop(to: 1 + 1.3 * smooth(Double(i) / 39), at: spot); await run.wait(0.01) }
            for i in 0..<40 { tools.moveCrop(by: CGSize(width: 5 * cos(Double(i) / 6), height: 4 * sin(Double(i) / 6))); if i == 20 { shot("5-crop") }; await run.wait(0.01) }
            tools.endCrop(keep: true); await beat(0.3)
        }
        say("Any photo you have"); if let spot = photo(left.placed[0].id) { await click(spot) }; tools.show(.photos); await beat(0.8)
        for _ in 0..<2 {
            guard let spare = run.control("Photo, not in the book") else { break }
            await click(spare.middle); await beat(0.5); shot("5b-replace")
        }
        say("Try layouts"); tools.show(.layouts); await beat(0.6)
        let layouts = LayoutTemplate.all(for: now(left).placed.count).prefix(5)
        for (i, layout) in layouts.enumerated() { await visit("Layout \(i + 1)"); tools.hover(.layout(layout), true); await beat(0.5); if i == 2 { shot("6-layout") } }
        if let last = layouts.last { tools.keep(.layout(last)) }
        say("Try looks"); tools.show(.colours); tools.scope = .month; await beat(0.4)
        for look in Look.allCases.dropFirst() { await visit(look.name); tools.hover(.look(look), true); await beat(0.42) }
        shot("7-look"); tools.hover(.look(.night), false); tools.scope = .page; tools.show(nil); await beat(0.4)
        say("Type on the page"); tools.type(.title(left.id)); await beat(0.2)
        for letter in "Our best days" { (run.window?.firstResponder as? NSTextView)?.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)); await run.wait(0.045) }
        await beat(0.3); shot("8-type")
        let title = Field.title(left.id)
        say("In your own style"); tools.show(.text); await beat(0.6)
        for face in [TextStyle.Face.futura, .typewriter, .script, .didot] { await visit(face.name); tools.hover(.text(title, .face(face)), true); await beat(0.42) }
        tools.keep(.text(title, .face(.didot)))
        for i in 0..<40 { tools.resize(title, to: 17 + 35 * smooth(Double(i) / 39)); await run.wait(0.012) }
        tools.endResizing(); tools.keep(.text(title, .align(.center))); await beat(0.5); shot("8b-style"); tools.endTyping()
        stage.select(nil, page: right.id); tools.choose(.title); await beat(0.4)
        say("Ideas for a title"); await visit("Suggest"); tools.suggester.suggest(.title(right.id)); await run.until("there are ideas", within: 6) { !tools.suggester.isThinking }; await beat(0.3)
        for words in tools.suggester.offers { await visit(words); tools.hover(.words(.title(right.id), words), true); await beat(0.6) }
        shot("8d-ideas"); if let words = tools.suggester.offers.last { tools.keep(.words(.title(right.id), words)) }; await beat(0.4)
        if let first = now(right).placed.first {
            say("Words under a photo"); tools.type(.caption(right.id, first.id)); await beat(0.3)
            for letter in "Lunch with a view" { (run.window?.firstResponder as? NSTextView)?.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)); await run.wait(0.045) }
            await beat(0.4); shot("8c-caption"); tools.endTyping()
        }
        say("Or a note, anywhere"); tools.show(nil); stage.select(nil, page: right.id); await beat(0.3); tools.addNote(); await beat(0.3)
        for letter in "What a day!" { (run.window?.firstResponder as? NSTextView)?.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)); await run.wait(0.045) }
        tools.endTyping(); await beat(0.3)
        if let field = tools.note, let (note, page) = tools.drawn(field) {
            tools.keep(.noteKind(field, .bubble)); await beat(0.4)
            let whole = tools.onScreen(page.place.rect), from = tools.onScreen(note.box, on: page).middle
            await go(to: from); tools.grasp(field, .paper, at: from)
            for i in 0..<50 { let t = smooth(Double(i) / 49); hand = CGPoint(x: mix(from.x, whole.midX, t), y: mix(from.y, whole.midY, t)); Caption.shared.hand = hand; tools.moveNote(to: hand); if i == 25 { shot("8d-note") }; await run.wait(0.01) }
            tools.letGo(); await beat(0.7)
        }
        tools.show(nil); stage.select(nil, page: nil)
    }

    say("Flow"); stage.show(.flow); await arrive(); shot("9-flow")
    if let flow = stage.placement as? FlowPlacement {
        say("Pages to photos"); flow.morph(to: 0, stage: stage); await beat(1); shot("10-photos")
        say("To the whole year"); flow.morph(to: -1, stage: stage); await beat(1.1)
        for month in [3, 5, 8] { if let p = stage.scene.photos.first(where: { $0.home.page == model.year.month(month)?.pages.first?.id }).flatMap({ stage.rect(of: .photo($0.id)) }) { await go(to: p.middle, 0.2); await beat(0.4); if month == 5 { shot("10b-wall") } } }
        say("And back"); flow.morph(to: 1, stage: stage); await beat(1); await scroll(-30, 60)
    }

    if let live = stage.placement(for: .live) as? LivePlacement {
        func inGrid(_ id: String) -> CGPoint? {
            live.listing.index[id].map { live.frame(stage.size).rect($0).offsetBy(dx: 0, dy: stage.size.height / 2 - stage.camera.y) }.flatMap { $0.minY > 60 && $0.maxY < stage.size.height - 100 ? $0.middle : nil }
        }
        say("Live"); stage.show(.live); await beat(0.5); stage.fly(to: .spread(july[2].id)); await beat(0.9)
        say("Point, and see where it is")
        for (i, id) in (now(left).placed + now(right).placed).prefix(4).map(\.id).enumerated() { if let p = i % 2 == 0 ? inGrid(id) : photo(id) { await go(to: p, 0.25); await beat(0.3); if i == 2 { shot("11-live") } } }
        say("Click, and it is in the book")
        for i in 0..<2 {
            guard let spare = live.listing.photos.first(where: { model.year.page(of: $0.id) == nil && inGrid($0.id) != nil }).flatMap({ inGrid($0.id) }) else { break }
            await click(spare); await beat(0.25); if i == 0 { shot("12-live-click") }; await beat(0.6)
        }
        say("Light or dark"); await go(to: CGPoint(x: 200, y: 450), 0.2)
        await scroll(-22, 40); NSApp.appearance = NSAppearance(named: .darkAqua); await scroll(-22, 80); shot("13-dark"); NSApp.appearance = NSAppearance(named: .aqua); await scroll(-22, 30)
    }

    if let book = stage.placement(for: .book) as? BookPlacement {
        func at(_ x: Double, _ y: Double) -> CGPoint { let s = book.turner.shape; return CGPoint(x: s.middle.x + x * s.side, y: s.middle.y + y * s.side) }
        say("Book"); stage.show(.book); await beat(1.1)
        say("Turn the page"); await go(to: at(0.97, 0.46)); press(); await go(to: at(-0.4, 0.2), 1.1, pressed: true); letGo(); await beat(0.35)
        await go(to: CGPoint(x: 330, y: stage.size.height - 16), 0.2)
        for i in 0..<7 { run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!)); await beat(0.17); if i == 3 { shot("14-turning") } }
        await beat(0.7)
        say("Close it"); run.press("\u{1b}", code: 53); await beat(1.1)
        await go(to: CGPoint(x: 1200, y: 250), 0.5); await go(to: CGPoint(x: 300, y: 650), 0.5); shot("15-closed")
    }

    say("Square, landscape or portrait"); stage.show(.canvas); stage.fly(to: .month(7)); await arrive()
    for shape in [PrintProduct.Shape.landscape, .portrait] { stage.desk.choose(shape); await beat(1.3); shot("15b-\(shape.rawValue)") }
    model.undo(); model.undo(); await beat(0.7)

    say("Your cover"); stage.show(.canvas); stage.fly(to: .month(1)); await arrive()
    if let cover = stage.rect(of: .page(stage.year.spreads[0].id)), cover.minX < 60 { stage.pan(by: CGSize(width: 60 - cover.minX, height: 0)); await beat(0.25) }
    if let wanted = stage.scene.photos.first(where: { $0.home == .loose(1) }), let from = stage.rect(of: .photo(wanted.id))?.middle,
       let cover = stage.rect(of: .page(stage.year.spreads[0].id))?.middle, CGRect(origin: .zero, size: stage.size).contains(cover) { await carry(from, cover, "16-cover") }
    say("Ready to print"); stage.fly(to: .all); await arrive(); await beat(0.8)
    await over()

    func over() async {
        say("Now you"); shot("17-end")
        Caption.shared.hand = nil; view.point(to: nil)
        run.window?.ignoresMouseEvents = false
        if let folder = env["PB_SHOTS"] { FileManager.default.createFile(atPath: folder + "/over", contents: nil) }
        await run.wait(4); withAnimation { Caption.shared.text = "" }
        while !Task.isCancelled { await run.wait(3600) }  // until the window is closed
    }
}

/// What the show says, at the top where no view has photos, and the pointer it plays with, as the real one is not used. Not glass: that
/// would cost frames while the camera flies.
@Observable @MainActor final class Caption {
    static let shared = Caption()
    var text = ""
    var hand: CGPoint?
    var isPressed = false
}
struct CaptionView: View {
    var body: some View {
        let text = Caption.shared.text
        ZStack {
            if !text.isEmpty {
                Text(text).font(.system(size: 21, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 24).frame(height: 44).background(.black.opacity(0.78), in: .capsule)
                    .id(text).transition(.opacity)
            }
        }
        .padding(.top, 8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .topLeading) { HandView() }
        .ignoresSafeArea().allowsHitTesting(false)
    }
}
private struct HandView: View {
    var body: some View {
        if let p = Caption.shared.hand {
            let isPressed = Caption.shared.isPressed, spot = NSCursor.arrow.hotSpot
            ZStack(alignment: .topLeading) {
                Circle().fill(.blue.opacity(isPressed ? 0.35 : 0)).frame(width: 44, height: 44).scaleEffect(isPressed ? 1 : 0.4).offset(x: p.x - 22, y: p.y - 22)
                    .animation(.smooth(duration: 0.15), value: isPressed)
                Image(nsImage: NSCursor.arrow.image).scaleEffect(1.5, anchor: UnitPoint(x: 0.2, y: 0.15)).offset(x: p.x - spot.x, y: p.y - spot.y)
            }
        }
    }
}
#endif
