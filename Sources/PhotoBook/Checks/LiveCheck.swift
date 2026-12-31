#if CHECKS
import AppKit
import BookCore
import Foundation
import QuartzCore

/// Run with ./check.sh Live: both links, following, the flight, albums, the filter, the divider, a large library, and the way from and to the other views.
@MainActor func liveCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage, live = stage.placement(for: .live) as! LivePlacement
    if model.year.month(7) == nil { for month in [7, 3, 5] { model.fill(month) } }
    await run.until("three months are filled", within: 40) { model.fills.isEmpty }
    await run.settle()
    guard let july = run.july(atLeast: 6) else { return }
    let open = july.first { ($0.left?.placed.count ?? 0) > 1 && ($0.right?.placed.count ?? 0) > 0 && $0.number > july[1].number }!
    func frame() -> LiveFrame { live.frame(stage.size) }
    func top() -> Double { stage.camera.y - stage.size.height / 2 }
    /// Where a photo stands in the grid, on screen.
    func inGrid(_ id: String) -> CGRect { live.listing.index[id].map { frame().rect($0).offsetBy(dx: 0, dy: -top()) } ?? .zero }
    func shown(_ spread: Spread) -> Bool { [spread.left, spread.right].compactMap { $0 }.flatMap(\.placed).contains { inGrid($0.id).minY > 0 && inGrid($0.id).maxY < stage.size.height } }
    func spot(_ id: PhotoID) -> PhotoSpot? { stage.scene.photos.first { $0.id == id } }
    func pointIn(_ p: CGPoint?) async { stage.view.point(to: p); await run.wait(0.7) }

    /// Long enough for every spring; the soft light behind the book takes longer. A flight over many months takes more than that, and on a slow Mac the more so:
    /// until it has landed, `inGrid` says where a photo is just then, and the grid moves on under the pointer.
    func rest() async { await run.wait(0.8); await run.until("the flight lands", within: 5) { !stage.isFlying } }

    // From Canvas.
    stage.fly(to: .spread(open.id)); await run.settle()
    await run.frames("switching from Canvas") { stage.show(.live); await run.wait(0.12); run.shot("01-from-canvas-1"); await run.wait(0.12); run.shot("01-from-canvas-2"); await run.settle() }
    run.expect("the same spread is open, its photos are in the grid", stage.focused.spread == open.id && shown(open))
    run.expect("the title names the pages, and the way back stands beside it", stage.whereabouts.detail.hasPrefix("Pages \(open.leftNumber) and \(open.rightNumber)") && stage.hasBack)
    run.shot("02-live")
    run.press("+"); await run.settle()
    run.expect("there is nothing to zoom, and all comes to rest", stage.camera.zoom == 1 && !stage.isMoving)
    await run.dark(true); run.shot("03-live-dark"); await run.dark(false)

    // From the grid to the page.
    let onPage = open.left!.placed[0].id
    await pointIn(inGrid(onPage).middle)
    run.expect("pointing at a photo lights it up on its page", spot(PhotoID(photo: onPage))!.place.lift > 0.5 && stage.scene.photos.contains { $0.home == .page(open.left!.id) && $0.place.opacity < 0.5 })
    run.shot("04-grid-to-page")
    let near = july.first { $0.number == open.number + 1 }!, elsewhere = [near.left, near.right].compactMap { $0 }.flatMap(\.placed).first { inGrid($0.id).minY > 60 && inGrid($0.id).maxY < 800 }
    if let elsewhere {
        stage.view.point(to: inGrid(elsewhere.id).middle); await run.wait(0.2); await run.settle()
        run.expect("another page comes as a small one", live.peek?.spread == near.id && stage.scene.pages.filter { $0.spread == near.id }.allSatisfy { $0.place.opacity == 1 && $0.place.rect.width < 200 })
        run.shot("06-peek"); await run.dark(true); run.shot("07-peek-dark"); await run.dark(false)
    } else { run.expect("a photo of the next spread is in sight", false) }

    // From the page to the grid.
    let place = stage.rect(of: .photo(PhotoID(photo: onPage)))!.middle
    await run.frames("pointing at a page") { await pointIn(place) }
    run.expect("pointing at a page raises the photo in the grid", spot(.inGrid(onPage))!.place.rect.width > frame().cell * 1.25 && stage.scene.veil == 0.5)
    run.shot("08-page-to-grid"); await run.dark(true); run.shot("09-page-to-grid-dark"); await run.dark(false)

    // Following, both ways.
    let before = stage.focused.spread
    await pointIn(CGPoint(x: 200, y: 450))
    await run.frames("scrolling the grid") { for i in 0..<34 { run.scroll(-24); if i == 28 { run.shot("10-scrolling") }; await run.wait(0.008) } }
    await rest()
    let now = model.year.spreads.first { $0.id == stage.focused.spread }!
    print("scrolled from \(open.number) to \(now.number) of \(model.year.spreads.count - 1)")
    run.expect("the book follows the grid", now.id != before && shown(now))
    let y = stage.camera.y
    stage.view.point(to: nil)
    await run.frames("turning on") { for _ in 0..<2 { run.realClick(CGPoint(x: frame().page.maxX + 54, y: frame().page.maxY + 10 + 27)); await run.wait(0.25) }; await rest() }
    let later = model.year.spreads.first { $0.id == stage.focused.spread }!
    print("turned to \(later.number)")
    run.expect("the grid follows the book", later.number == now.number + 2 && shown(later) && stage.camera.y != y)
    run.press("\u{F702}"); await run.wait(0.4)
    run.expect("the arrow keys turn too", stage.focused.spread == model.year.spreads[later.number - 1].id)
    let lying = model.year.spreads[later.number - 1], pages = [lying.left, lying.right].compactMap { $0.flatMap { stage.rect(of: .page($0.id)) } }, book = live.turner.shape
    run.expect("right over the stage's own pages", pages.count == 2 && abs(pages[0].minY - (book.middle.y - book.side / 2)) < 1 && abs(pages[0].maxX - book.middle.x) < 1 && abs(pages[0].width - book.side) < 1)
    run.expect("as a leaf that bends", live.turner.isUp && !live.turner.leaves.isResting); run.shot("10a-turning")
    await rest(); await run.settle()
    run.expect("and leaves the stage to itself", !live.turner.isUp && live.turner.layer!.isHidden)
    let beside = CGPoint(x: frame().page.maxX, y: frame().page.midY), was = stage.focused.spread
    await run.frames("two fingers turn a page") {
        for i in 0...40 { run.swipe(dx: i == 0 ? 0 : -12, phase: i == 0 ? .began : .changed, at: beside); if i == 24 { run.shot("10b-following") }; await run.wait(0.008) }
    }
    run.expect("the leaf follows the fingers", live.turner.leaves.isHeld && stage.focused.spread == was)
    run.swipe(dx: 0, phase: .ended, at: beside); await run.settle()
    run.expect("and falls over", !live.turner.isUp && stage.focused.spread == model.year.spreads[later.number].id)
    for i in 0...10 { run.swipe(dx: i == 0 ? 0 : 6, phase: i == 0 ? .began : .changed, at: beside); await run.wait(0.012) }
    await run.wait(0.2); run.swipe(dx: 0, phase: .ended, at: beside); await run.settle()
    run.expect("a short push falls back", !live.turner.isUp && stage.focused.spread == model.year.spreads[later.number].id)
    stage.step(1); await run.wait(0.15); stage.show(.canvas); await run.wait(0.1)
    run.expect("leaving takes a turning leaf away", live.turner.layer!.isHidden)
    await run.settle(); stage.show(.live); await run.settle()

    // The cover, opened out: its back lies beside the photos, not over them.
    let first = model.year.spreads[0].id
    stage.fly(to: .spread(first)); await run.settle()
    run.expect("the way back is there at the top too", stage.hasBack)
    if let tools = stage.tools as? Tools {
        stage.select(nil, page: first); tools.openCover(true); await run.settle()
        let back = stage.page(Tools.backID).map { stage.camera.toScreen($0.place.rect, stage.size) } ?? .zero
        run.expect("the opened cover leaves the photos alone: \(Int(back.minX)) after \(Int(frame().split))", back.minX > frame().split)
        let front = stage.page(first).map { stage.camera.toScreen($0.place.rect, stage.size) } ?? .zero, middle = (back.minX + front.maxX) / 2
        run.expect("it has one middle with the switch under it: \(Int(middle)) and \(Int(frame().page.maxX))", abs(middle - frame().page.maxX) < 2)
        run.shot("10c-open-cover"); await run.dark(true); run.shot("10d-open-cover-dark"); await run.dark(false)
        tools.openCover(false); stage.select(nil, page: nil); await run.settle()
    }
    // A click at the cover puts a photo on a page of its month.
    if let spare = live.listing.photos.first(where: { model.year.page(of: $0.id) == nil && inGrid($0.id).minY > 60 && inGrid($0.id).maxY < 780 }) {
        let cover = model.year.cover, before = model.year
        run.click(inGrid(spare.id).middle); await rest()
        let page = model.year.page(of: spare.id)
        let now = model.year.spreads.first { $0.id == stage.focused.spread }, isOpen = page != nil && (now?.left?.id == page?.id || now?.right?.id == page?.id)
        run.expect("a click at the cover makes no other cover, but puts the photo on a page that opens", model.year.cover == cover && isOpen)
        run.shot("10e-from-the-cover")
        model.undo(); await rest(); run.expect("in one step", model.year.isLike(before))
    }

    // The flight.
    stage.fly(to: .spread(open.id)); await rest()
    run.expect("flying to pages takes the grid along", shown(open))
    let spare = live.listing.photos.first { model.year.page(of: $0.id) == nil && inGrid($0.id).minY > 45 && inGrid($0.id).maxY < 780 }
    if let spare {
        await pointIn(inGrid(spare.id).middle)
        run.expect("the page that would take it shows itself", stage.scene.outline != nil)
        run.shot("11-loose-photo")
        let from = inGrid(spare.id).middle, id = stage.scene.photos.first { $0.photo.id == spare.id }!.id
        await run.frames("a photo flies to the page") {
            run.click(from)
            var way: [CGPoint] = []
            for i in 1...8 { await run.wait(0.07); if let r = stage.rect(of: .photo(id)) { way.append(r.middle) }; if i % 2 == 0 { run.shot("12-flight-\(i / 2)") } }
            run.expect("it moves across the window", way.count > 3 && way.contains { $0.x > from.x + 60 && $0.x < frame().page.maxX })
            await rest()
        }
        let page = model.year.page(of: spare.id)
        run.expect("it is on the open pages, and still in the grid", page != nil && [open.left!.id, open.right!.id].contains(page!.id) && spot(.inGrid(spare.id))?.mark.ring == 1)
        run.shot("13-landed")
        // Back into the grid by hand.
        let onIt = stage.rect(of: .photo(id))!.middle
        await run.drag(from: onIt, to: CGPoint(x: 240, y: 520), seconds: 0.5); await run.wait(0.4); run.shot("14-back-to-the-grid")
        run.release(at: CGPoint(x: 240, y: 520)); await rest()
        run.expect("dropped on the grid it leaves the page", model.year.page(of: spare.id) == nil && model.loose[7]!.contains { $0.id == spare.id })
        model.undo(); model.undo(); await rest()
    } else { run.expect("a loose photo is in sight", false) }

    // A photo that is on another page moves; let go in the grid it stays.
    stage.view.point(to: nil)
    if let elsewhere {
        let from = inGrid(elsewhere.id).middle, to = stage.rect(of: .page(open.right!.id))!, corner = CGPoint(x: to.maxX - 4, y: to.maxY - 4), old = model.year.page(of: elsewhere.id)!.id
        await run.drag(from: from, to: CGPoint(x: 200, y: 500), seconds: 0.3); run.release(at: CGPoint(x: 200, y: 500)); await run.wait(0.5)
        run.expect("let go in the grid it stays on its page", model.year.page(of: elsewhere.id)?.id == old)
        await run.frames("dragging from the grid") { await run.drag(from: from, to: corner); await run.wait(0.5) }
        run.shot("15-dragging")
        run.expect("it is under the pointer", stage.rect(of: .photo(PhotoID(photo: elsewhere.id)))?.contains(corner) ?? false)
        run.release(at: corner); await rest()
        run.expect("a photo from another page has moved", model.year.page(of: elsewhere.id)?.id == open.right!.id && model.year.pages.flatMap(\.placed).filter { $0.id == elsewhere.id }.count == 1)
        model.undo(); await rest()
    }

    // An album from outside the month.
    let album = model.folders.flatMap(\.albums).last { $0.id.contains("/12-") } ?? model.folders.flatMap(\.albums)[0]
    live.show(.album(album.id), name: album.name, albums: [album.id], on: stage)
    await run.until("the album is listed") { !live.isLoading }
    await rest(); run.shot("16-album")
    let guest = live.listing.photos.first { model.year.page(of: $0.id) == nil }!
    let to = stage.rect(of: .page(open.left!.id))!, edge = CGPoint(x: to.minX + 4, y: to.minY + 4)
    await run.drag(from: inGrid(guest.id).middle, to: edge); await run.wait(0.3); run.shot("17-from-the-album"); run.release(at: edge); await rest()
    run.expect("a photo from another month's album is on the page", model.year.page(of: guest.id)?.id == open.left!.id && !(model.loose.values.joined().contains { $0.id == guest.id }))
    let second = live.listing.photos.first { model.year.page(of: $0.id) == nil && inGrid($0.id).maxY < 780 }!
    run.click(inGrid(second.id).middle); await rest()
    run.expect("and one by a click", [open.left!.id, open.right!.id].contains(model.year.page(of: second.id)?.id))
    model.undo(); model.undo(); await rest()
    live.show(.year, name: "This Book", albums: [], on: stage); await rest()
    run.expect("the year is back at the open pages", shown(open) && stage.focused.spread == open.id)

    // Not in the book.
    let all = live.listing.photos.count
    live.setOnlyLoose(true, on: stage); await run.wait(0.15); run.shot("18-filter-coming"); await rest()
    run.expect("only photos that are not in the book", live.listing.photos.count < all && live.listing.photos.allSatisfy { model.year.page(of: $0.id) == nil })
    run.shot("19-not-in-book")
    live.setOnlyLoose(false, on: stage); await rest()
    live.show(.album("nothing"), name: "Nothing", albums: [], on: stage); await run.until("an empty album is listed") { !live.isLoading }; await rest()
    run.expect("a grid without photos says so", live.shown.empty == .noPhotos && stage.view.frame(ofPin: "live empty") != nil); run.shot("19d-no-photos")
    live.show(.year, name: "This Book", albums: [], on: stage); await rest()
    run.expect("all are back", live.listing.photos.count == all && shown(open))

    // A month without pages in the middle of the grid has its button above the book.
    stage.fly(to: .month(4)); await run.settle()
    let make = live.rect(of: "month 4", size: stage.size)
    run.expect("one button, for the empty month in the middle", make != nil && model.year.numbers.filter { live.rect(of: "month \($0)", size: stage.size) != nil } == [4])
    run.shot("19a-empty-month"); await run.dark(true); run.shot("19b-empty-month-dark"); await run.dark(false)
    if let make {
        run.realClick(CGPoint(x: make.midX, y: make.minY - 21)); await run.wait(0.4); run.shot("19c-filling")
        run.expect("the button works", model.isFilling(4)); model.cancelFill(4)
    }
    stage.fly(to: .spread(open.id)); await run.settle()

    // The divider.
    let bar = CGPoint(x: frame().split, y: 300)
    await run.frames("moving the divider") { await run.drag(from: bar, to: CGPoint(x: 690, y: 300), seconds: 0.7); run.shot("20-divider") ; await run.wait(0.2); run.release(at: CGPoint(x: 690, y: 300)); await rest() }
    run.expect("it snaps to the middle", abs(live.share - 0.5) < 0.001 && shown(open)); run.shot("21-half")
    await run.drag(from: CGPoint(x: 720, y: 300), to: CGPoint(x: 1250, y: 300), seconds: 0.3); run.release(at: CGPoint(x: 1250, y: 300)); await rest()
    run.expect("far right the photos take the window", live.share == 1)
    run.expect("and the side bar makes way", (stage.tools as? Tools)?.hasRail == false); run.shot("22-photos")
    run.click(CGPoint(x: frame().page.maxX, y: frame().page.midY)); await run.wait(0.7)
    run.expect("a click on the small book opens it again", abs(live.share - LiveFrame.normal) < 0.001)
    await run.drag(from: CGPoint(x: frame().split, y: 300), to: CGPoint(x: 100, y: 300), seconds: 0.3); run.release(at: CGPoint(x: 100, y: 300)); await rest()
    run.expect("far left the book does", live.share == 0)
    await pointIn(CGPoint(x: frame().page.midX, y: frame().page.midY)); run.shot("23-book")
    let slivers = stage.scene.photos.filter { $0.home.isLoose && $0.place.opacity > 0 }.map(\.place.rect).filter { $0.maxX > 1 && $0.minX < 40 }
    run.expect("nothing of the grid shows while pointing", stage.scene.veil == 0 && slivers.isEmpty)
    stage.view.point(to: nil)
    stage.back(); await run.wait(0.7)
    run.expect("Escape brings both back", abs(live.share - LiveFrame.normal) < 0.001)

    // A large library. The clock on the main thread must not stand still while it is listed.
    var last = CACurrentMediaTime(), longest = 0.0
    live.show(.album("many 30000"), name: "Everything", albums: ["many 30000"], on: stage)
    while live.isLoading { await run.wait(0.002); let t = CACurrentMediaTime(); longest = max(longest, t - last); last = t }
    print("longest pause while listing 30,000 photos: \(Int(longest * 1000)) ms")
    run.expect("all of them are listed", live.listing.photos.count == 30_000)
    run.quick("listing leaves the window free", longest * 1000, under: 100)
    await rest(); await pointIn(CGPoint(x: 200, y: 450))
    await run.frames("scrolling 30,000 photos") { for i in 0..<200 { run.scroll(i < 100 ? -40 : -160); if i == 90 { run.shot("24-many") }; await run.wait(0.008) } }
    print("spots in the scene:", stage.scene.photos.count)
    let handle = live.rect(of: "thumb", size: stage.size)!.middle
    await run.frames("pulling the scroller") { await run.drag(from: handle, to: CGPoint(x: handle.x, y: 600), seconds: 0.8); run.shot("25-scroller"); run.release(at: CGPoint(x: handle.x, y: 600)); await rest() }
    run.expect("the scroller goes far", top() > 300_000)
    run.shot("26-far"); stage.view.point(to: nil)
    live.show(.year, name: "This Book", albums: [], on: stage); await rest()

    // And on to the other views and back.
    await run.frames("switching to Flow") { stage.show(.flow); await run.wait(0.2); run.shot("27-to-flow"); await run.settle() }
    run.expect("Flow has the same spread", stage.focused.spread == open.id)
    await run.frames("switching back") { stage.show(.live); await run.wait(0.2); run.shot("28-from-flow"); await rest() }
    run.expect("Live has it too", stage.focused.spread == open.id && shown(open))
    // From a month without pages the place stays.
    stage.show(.canvas); stage.fly(to: .month(4)); await run.settle()
    stage.show(.live); await run.settle(); run.expect("Live shows the month that has no pages", stage.emptyMonth == 4); run.shot("29-empty-month")
    stage.fly(to: .spread(open.id)); await rest()
    // Undo shows what it changed.
    if let photo = open.left?.placed.first?.photo, let far = july.last, far.id != open.id {
        let year = model.year
        model.drop(photo, on: .loose(7)); await rest()
        stage.fly(to: .spread(far.id)); await rest()
        model.undo(); await rest()
        run.expect("undo opens the pages it changed", model.year.isLike(year) && stage.focused.spread == open.id); run.shot("30-undone")
    }
    stage.show(.canvas); await rest()
    run.expect("and Canvas", stage.focused.spread == open.id && !stage.scene.photos.contains { $0.id.isInGrid })
    run.expect("no problem came up", model.problem == nil)
}

private extension CheckRun {
    /// Two fingers on the trackpad, with the phases that a real one sends.
    func swipe(dx: Int32, phase: CGScrollPhase, at p: CGPoint) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        let at = stage.view.convert(p, to: nil)
        event.location = CGPoint(x: at.x, y: (NSScreen.screens.first?.frame.height ?? 0) - at.y)
        if let event = NSEvent(cgEvent: event) { stage.view.scrollWheel(with: event) }
    }
}
#endif
