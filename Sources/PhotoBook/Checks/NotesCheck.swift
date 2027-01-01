#if CHECKS
import AppKit
import BookCore
import PDFKit

/// Run with ./check.sh Notes: a paper note, a speech bubble and words on a photo, laid by hand; the same in every view, while a page turns, and in the print file.
@MainActor func notesCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage
    if model.year.month(7) == nil { model.fill(7) }
    await run.until("July is filled", within: 40) { model.fills.isEmpty }
    await run.settle()
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
    guard let tools = stage.tools as? Tools else { return run.expect("the tools are there", false) }
    run.keepSmallPictures()
    await run.dark(false)
    let spread = model.year.spreads.first { $0.month == 7 && $0.left!.placed.count > 1 && $0.right!.placed.count > 1 }!, left = spread.left!, right = spread.right!, before = model.year
    func type(_ text: String) async { for letter in text { (run.window?.firstResponder as? NSTextView)?.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)); await run.wait(0.02) } }
    func at(_ p: Note.Point, _ page: UUID) -> CGPoint { tools.onScreen(Slot(x: p.x, y: p.y, width: 0, height: 0), on: stage.page(page)!).origin }
    func shown() -> Note.Drawn { tools.drawn(tools.note)!.note }
    /// Takes hold of something with real mouse events, and stops on the way for a picture.
    /// With `rest` it stops as soon as the hand is that far to the right, until the stage has caught up.
    func pull(from a: CGPoint, to b: CGPoint, _ name: String, _ picture: String, rest: Double? = nil) async {
        run.mouse(.leftMouseDown, a)
        var isDone = false
        await run.frames(name) { for i in 1...50 { let t = smooth(Double(i) / 50); run.mouse(.leftMouseDragged, CGPoint(x: mix(a.x, b.x, t), y: mix(a.y, b.y, t))); await run.wait(0.012)
            if let rest { if !isDone, mix(a.x, b.x, t) >= rest { isDone = true; await run.wait(CheckRun.isSlow ? 2 : 0.5); run.shot(picture) } } else if i == 28 { run.shot(picture) }
        } }
        run.mouse(.leftMouseUp, b); await run.settle()
    }

    // A paper note, typed where it appears.
    stage.show(.canvas); stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(nil, page: left.id); tools.show(.text); await run.settle(); tools.choose(.notes); await run.wait(0.4); run.shot("01-none-yet")
    let button = run.control("Add Note") ?? .zero
    await run.press(control: "Add Note"); await run.settle(); run.shot("02-new")
    run.expect("nothing is in the book before the first letter", model.year.isLike(before) && tools.typing?.part == .notes)
    await run.frames("typing a note") { await type("Lunch with a view, and nobody else around") }
    await run.settle(); run.shot("03-typed")
    run.press("\u{1b}"); await run.settle(); await run.wait(0.3); run.shot("04-selected")
    run.expect("the note is in the book and still selected", model.year.page(left.id)?.notes?.count == 1 && tools.note != nil && tools.typing == nil)
    tools.show(nil); await run.settle()
    var note = shown()
    await pull(from: at(note.middle, left.id), to: at(.init(x: 134, y: 90), left.id), "moving a note", "05-moving")
    run.expect("it snapped to the middle of the page", abs(shown().middle.x - 135) < 0.01)
    note = shown()
    let mm = 270 / tools.onScreen(stage.page(left.id)!.place.rect).width, knob = Tools.handles(of: note, mm: mm)[1]
    await pull(from: at(note.onPage(x: 0, y: knob.y), left.id), to: at(note.onPage(x: -9, y: knob.y), left.id), "turning a note", "06-turning")
    run.expect("it is turned", shown().turn < -0.05)
    note = shown()
    await pull(from: at(note.onPage(x: note.box.width / 2, y: 0), left.id), to: at(note.onPage(x: note.box.width / 2 + 26, y: 0), left.id), "making a note wider", "07-wider")
    run.expect("it is wider", abs(shown().slot.width - note.slot.width - 26) < 1)
    await run.wait(0.3); run.shot("08-turned"); await run.dark(true); run.shot("09-turned-dark"); await run.dark(false)
    run.realClick(at(shown().middle, left.id)); await run.settle(); run.shot("10-typing-turned")
    run.expect("a click on the selected note types", tools.typing == tools.note && tools.typing != nil)
    run.realClick(at(.init(x: 3, y: 135), left.id)); await run.settle()
    run.expect("a click beside it lets go", tools.typing == nil && tools.note == nil)

    // A bubble on the other page, whose tip is pulled to somebody.
    stage.select(nil, page: right.id); await run.wait(0.2)
    tools.addNote(); await run.settle(); await type("Cheese!"); tools.endTyping(); await run.wait(0.3)
    tools.hover(.noteKind(tools.note!, .bubble), true); await run.settle(); run.shot("11-bubble-tried")
    run.expect("a bubble is only tried on", model.year.page(right.id)?.notes?.first?.kind == .paper)
    tools.keep(.noteKind(tools.note!, .bubble)); await run.settle()
    note = shown()
    await pull(from: at(note.middle, right.id), to: at(.init(x: 90, y: 60), right.id), "moving a bubble", "12-bubble-moving")
    await pull(from: at(shown().tip!, right.id), to: at(.init(x: 150, y: 120), right.id), "pulling the tip", "13-tip")
    run.shot("14-bubble")

    func menu(_ view: NSView, _ p: CGPoint) -> [String] { NSEvent.mouseEvent(with: .rightMouseDown, location: stage.view.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: run.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1).flatMap { view.menu(for: $0) }?.items.map(\.title) ?? [] }
    run.expect("a note has a menu", menu(tools.hands, at(shown().middle, right.id)).contains("Duplicate Note"))
    run.expect("so has the page", menu(stage.view, at(.init(x: 267, y: 3), right.id)).contains("Add Note"))

    // Words on a photo, from the photo itself.
    if let photo = stage.scene.photos.filter({ $0.home == .page(right.id) }).max(by: { $0.place.rect.height < $1.place.rect.height }) {
        stage.select(photo.id, page: right.id); await run.wait(0.5); run.shot("15-photo")
        await run.press(control: "Add Note on Photo"); await run.settle(); run.shot("16-words-empty"); await type("Above the clouds"); await run.settle(); run.shot("17-words-on-photo"); tools.endTyping()
        run.expect("the words are on the page", model.year.page(right.id)?.notes?.count == 2)
    }
    tools.show(.text); await run.settle(); await run.wait(0.4); run.shot("18-side-bar")
    let now = run.control("Add Note") ?? .zero
    run.expect("“Add Note” stands where it stood without a note", button.width > 0 && abs(now.minX - button.minX) < 1 && abs(now.maxX - button.maxX) < 1 && abs(now.minY - button.minY) < 1)
    await run.dark(true); run.shot("19-side-bar-dark"); await run.dark(false)
    tools.show(nil); tools.select(note: nil); stage.select(nil, page: nil); await run.settle()

    // The same everywhere.
    for kind in [ViewKind.flow, .live, .book] { stage.show(kind); await run.wait(0.2); if kind == .live { run.shot("20-on-the-way") }; await run.settle(); await run.wait(0.3); run.shot("21-\(kind.name)") }
    let turner = (stage.placement(for: .book) as! BookPlacement).turner
    stage.view.point(to: CGPoint(x: 330, y: 884)); await run.settle()
    await run.same("the notes", turner, CGRect(origin: .zero, size: stage.size))
    run.press(String(UnicodeScalar(NSRightArrowFunctionKey)!))
    // While the leaf is still over the right page, the notes on the left one are in sight. How long that takes depends on the Mac.
    for _ in 0..<60 { if let leaf = turner.leaves.leaves.first, leaf.progress > 0.12 { break }; await run.wait(0.02) }
    run.shot("22-turning"); await run.settle()
    let pages = [model.year.page(left.id)!, model.year.page(right.id)!]
    await print(run, pages, "23-print-file", "24-screen")
    // Without photos, whose fine grain is scaled in two ways, every difference is one of the notes.
    await print(run, pages.map { page in var bare = page; bare.placed = []; return bare }, "25-print-notes", "26-screen-notes", isStrict: true)

    var steps = 0
    while !model.year.isLike(before), model.canUndo, steps < 30 { model.undo(); steps += 1 }
    run.expect("everything undone in 9 steps, it took \(steps)", model.year.isLike(before) && steps == 9)

    // Over the fold with the hand, back by the menu, and once more by Copy and Paste.
    stage.show(.canvas); stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(nil, page: left.id); tools.addNote(); await run.settle(); await type("Over there"); tools.endTyping(); await run.settle()
    await pull(from: at(shown().middle, left.id), to: at(.init(x: 80, y: 90), right.id), "a note over the fold", "27-over-the-fold", rest: Double(tools.onScreen(stage.page(right.id)!.place.rect).minX))
    run.shot("28-other-page")
    run.expect("the note is on the other page, and only there", model.year.page(left.id)?.notes == nil && model.year.page(right.id)?.notes?.count == 1 && tools.note?.page == right.id)
    tools.moveNote(toPage: -1); await run.settle()
    run.expect("the menu moves it back", model.year.page(left.id)?.notes?.count == 1 && model.year.page(right.id)?.notes == nil && tools.note?.page == left.id)
    stage.view.copy(nil as Any?); tools.select(note: nil); stage.select(nil, page: right.id); await run.wait(0.2); stage.view.paste(nil); await run.settle(); run.shot("29-pasted")
    run.expect("the same note is on both pages", model.year.page(right.id)?.notes?.map(\.text) == ["Over there"] && model.year.page(left.id)?.notes?.count == 1)
    steps = 0
    while !model.year.isLike(before), model.canUndo, steps < 30 { model.undo(); steps += 1 }
    run.expect("undone in 4 steps, it took \(steps)", model.year.isLike(before) && steps == 4)
    run.expect("no problem came up", model.problem == nil)
}

/// The print file beside what the screen draws, and how far they are apart.
@MainActor private func print(_ run: CheckRun, _ pages: [Page], _ paper: String, _ screen: String, isStrict: Bool = false) async {
    let url = run.folder.appending(path: "notes.pdf"), library = run.model.library, side = 1400
    do { try await writePDF(pages, to: url) { try await library.image($0.id, pixels: $1) } } catch { return run.expect("the print file is written: \(error)", false) }
    guard let document = PDFDocument(url: url), let file = document.page(at: 0) else { return run.expect("the print file can be read", false) }
    func canvas() -> CGContext { CGContext(data: nil, width: 2 * side, height: side, bitsPerComponent: 8, bytesPerRow: 8 * side, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)! }
    let printed = canvas(), seen = canvas(), k = Double(side) / 270
    printed.scaleBy(x: k * PageText.mmPerPoint, y: k * PageText.mmPerPoint); printed.translateBy(x: -3 / PageText.mmPerPoint, y: -3 / PageText.mmPerPoint); withExtendedLifetime(document) { file.draw(with: .mediaBox, to: printed) }
    for (i, page) in pages.enumerated() {
        guard let surface = await PagePainter.picture(of: page, pixels: side, from: library), let picture = CIContext().createCGImage(CIImage(ioSurface: surface), from: CGRect(x: 0, y: 0, width: side, height: side)) else { return run.expect("the page is drawn", false) }
        seen.draw(picture, in: CGRect(x: i * side, y: 0, width: side, height: side))
    }
    for (name, context) in [(paper, printed), (screen, seen)] { try? NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.9])?.write(to: run.folder.appending(path: "\(name).jpg")) }
    if !isStrict { return }
    let a = printed.data!.assumingMemoryBound(to: UInt8.self), b = seen.data!.assumingMemoryBound(to: UInt8.self)
    for (i, page) in pages.enumerated() { for note in page.notes ?? [] {
        let r = page.drawn(note).reach
        var sum = 0, count = 0
        for y in Int(max(r.y, 0) * k)..<Int(min(r.y + r.height, 270) * k) { for x in Int(max(r.x, 0) * k)..<Int(min(r.x + r.width, 270) * k) { for c in 0..<3 { let at = (y * 2 * side + x + i * side) * 4 + c; sum += abs(Int(a[at]) - Int(b[at])); count += 1 } } }
        run.expect("“\(note.text)” in the print file is on average \(String(format: "%.2f", Double(sum) / Double(max(count, 1)))) of 255 off the screen", count > 0 && sum < count * 2)
    } }
}
#endif
