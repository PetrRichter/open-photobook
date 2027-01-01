#if CHECKS
import AppKit
import BookCore

/// Run with ./check.sh Print: the counter, the list, flying to problems and solving them in every view, undo, saving a proof and both files, and another printer.
@MainActor func printCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage, desk = stage.desk
    if model.year.month(7) == nil { model.fill(7) }
    await run.until("July is filled", within: 30) { model.fills.isEmpty && model.year.month(7) != nil }
    await run.settle()
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))  // so that SwiftUI names its controls

    // Nobody has chosen a printer yet, and the list says so. The rest of this check is about a book for Saal.
    model.edit { $0.choose(.saal28, forNow: true) }
    desk.toggle(); await run.wait(0.5); run.expect("the printer is still open", desk.lacksPrinter); await run.real("00-printer-open"); await run.dark(true); await run.real("00-printer-open-dark"); await run.dark(false); desk.close()
    desk.choose(.saal28); await run.settle(); run.expect("Saal's first size can be chosen", !desk.lacksPrinter && desk.product == .saal28)

    // SwiftUI tells nobody inside the app where its controls are, so they are clicked where they are known to lie.
    var width: Double { stage.size.width }
    func counter() -> CGPoint { CGPoint(x: width - 100, y: 30) }
    func save() -> CGPoint { CGPoint(x: width - 36, y: 30) }
    /// A row of the open list, and the button under it.
    func row(_ kind: PrintProblem.Kind) -> CGPoint {
        guard let problem = desk.problems.first(where: { $0.kind == kind }) else { return .zero }
        return run.controls { $0.hasPrefix(problem.title) && $0.contains(problem.detail(at: desk.format)) }.first?.middle ?? .zero
    }
    func button(_ name: String) -> CGPoint { run.control(name)?.middle ?? .zero }
    func underTheList() -> CGPoint { button(desk.mustFix.isEmpty ? "Save for Printing…" : "Save for Printing Anyway…") }
    /// The note, from its right edge: close, next, "It’s Fine" where nothing must be fixed, and the button that solves it.
    var noteFrame: CGRect? { stage.view.frame(ofPin: "print") }
    func isNoteThere() -> Bool { noteFrame.map { CGRect(origin: .zero, size: stage.size).contains($0) } ?? false }
    func onNote(_ x: Double) -> CGPoint { noteFrame.map { CGPoint(x: $0.maxX - x, y: $0.midY) } ?? .zero }
    let next = 57.0, solve = 125.0, solveOrLeave = 205.0
    /// The state alone does not say it: the panel was once open and not in the window.
    func isListThere() -> Bool { desk.panel == .problems && run.control("Save a Proof…") != nil }
    func has(_ kind: PrintProblem.Kind) -> Bool { desk.problems.contains { $0.kind == kind } }

    // A book with one of each: enough pages, a photo zoomed in too far, a text that is too long, an empty page.
    let good = model.year
    var year = good
    let filled = year.month(7)!.pages.filter { $0.placed.count > 1 }
    guard run.july(atLeast: 4) != nil, filled.count > 4 else { return run.expect("July has five pages with several photos", false) }
    // Of a photo with many pixels a small part is still sharp, so it is the one with the fewest on an inch. Its page is on another spread than the wordy one.
    let (softPage, soft) = filled.prefix(3).flatMap { page in page.placed.map { (page, $0) } }.min { $0.1.dpi < $1.1.dpi }!, wordy = filled[4].id
    year.edit(month: 7) { book in
        while book.pages.count < 40 { book.addPage(after: nil) }
        for i in book.pages.indices where book.pages[i].placed.isEmpty { book.setText(book.pages[i].id, text: "A page for later") }
        book.setFocus(soft.id, Focus(x: 0.4, y: 0.4, zoom: 4))
        book.setText(wordy, text: String(repeating: "A long day by the lake, and everybody wanted to write about it. ", count: 150))
        book.setText(book.pages[21].id, text: "")
    }
    let empty = year.month(7)!.pages[21].id
    model.edit { new in new = year; return Set(year.pages.filter(\.needsLayout).map(\.id)) }
    await run.settle()
    await run.until("the problems are found") { has(.softPhoto(soft.id, page: softPage.id)) && has(.textIsCut(wordy)) && has(.emptyPage(empty)) }
    print("problems:", desk.problems.map { "\($0.title) (\($0.detail(at: desk.format)))" })
    run.expect("what must be fixed comes first", desk.problems.first?.isMustFix == true && desk.problems.last?.isMustFix == false)
    let clock = ContinuousClock(), took = clock.measure { _ = PrintCheck.problems(in: model.year) }
    print("looking through \(model.year.pages.count) pages:", took)
    run.shot("01-counter"); await run.dark(true); run.shot("01-counter-dark"); await run.dark(false)
    run.expect("the button beside it says Print", run.control("Print") != nil && run.control("Save") == nil)

    // The list, and to the soft photo.
    run.realClick(counter()); await run.wait(0.5)
    run.expect("a click on the counter opens the list", desk.panel == .problems)
    run.shot("02-list"); await run.dark(true); run.shot("02-list-dark"); await run.dark(false)
    await run.frames("flying to the soft photo") { run.realClick(row(.softPhoto(soft.id, page: softPage.id))); await run.wait(0.4); run.shot("03-on-the-way"); await run.settle() }
    let spread = desk.problems.first { $0.kind == .softPhoto(soft.id, page: softPage.id) }?.spread
    run.expect("the photo is under the eye and selected", stage.focused.isClose && stage.focused.spread == spread && stage.focused.photo?.photo == soft.id && desk.panel == nil)
    run.shot("04-soft"); await run.dark(true); run.shot("04-soft-dark"); await run.dark(false)
    run.realClick(onNote(solveOrLeave)); await run.settle()
    run.expect("now it is sharp", !has(.softPhoto(soft.id, page: softPage.id)) && model.year.page(softPage.id)?.placed.first { $0.id == soft.id }?.isSoft == false)
    run.shot("05-solved")
    model.undo(); await run.settle()
    run.expect("one undo brings it back, and the note offers its fix again", model.year.page(softPage.id)?.placed.first { $0.id == soft.id }?.focus?.zoom == 4 && has(.softPhoto(soft.id, page: softPage.id)) && noteFrame != nil)
    run.press("\r"); await run.settle()
    run.expect("Return solves it too", !has(.softPhoto(soft.id, page: softPage.id)))

    // On to the next one from the note.
    run.realClick(onNote(next)); await run.settle(); await run.wait(0.3)
    run.expect("the next problem is at its place", noteFrame != nil && stage.focused.spread != spread)
    run.shot("06-next")
    run.press("\u{1b}", code: 53); await run.wait(0.2)
    run.expect("Escape takes the note away and stays there", noteFrame == nil && stage.focused.isClose)

    // The text in Book, the empty page in Live and Flow.
    func go(_ kind: PrintProblem.Kind, _ view: ViewKind, _ name: String) async {
        stage.show(view); await run.settle()
        guard let problem = desk.problems.first(where: { $0.kind == kind }) else { return run.expect("\(name) is in the list", false) }
        desk.show(problem); await run.wait(1.7); await run.settle()
        run.expect("\(view.name): the note is at its place", isNoteThere() && stage.focused.spread == problem.spread)
        run.shot(name)
    }
    await go(.textIsCut(wordy), .book, "07-text-in-book")
    run.realClick(onNote(solve)); await run.settle()
    run.expect("the text fits", !has(.textIsCut(wordy)) && model.year.page(wordy)?.text.hasSuffix("…") == true); run.shot("08-text-fits")
    await go(.emptyPage(empty), .live, "09-empty-in-live")
    stage.step(1); await run.settle(); run.expect("the note stays with its page", noteFrame == nil)
    // Somebody wants it empty.
    if let problem = desk.problems.first(where: { $0.kind == .emptyPage(empty) }) { desk.accept(problem) }
    await run.until("it is counted no more") { !has(.emptyPage(empty)) && desk.accepted == 1 }
    desk.toggle(); await run.wait(0.4); await run.real("09b-marked-as-fine")
    await run.press(control: "Show Again"); await run.until("it is in the list again") { has(.emptyPage(empty)) && desk.accepted == 0 }; desk.close()
    await go(.emptyPage(empty), .flow, "10-empty-in-flow")
    run.realClick(onNote(solveOrLeave)); await run.settle()
    run.expect("the page is gone", model.year.page(empty) == nil)
    desk.close(); await run.until("no problem is left") { desk.problems.isEmpty }
    desk.toggle(); await run.wait(0.4); run.expect("it says how many months have no pages", model.empty.isEmpty || !run.controls { $0.hasPrefix("\(model.empty.count) month") }.isEmpty); run.shot("11-ready"); await run.dark(true); run.shot("11-ready-dark"); await run.dark(false)
    desk.close()

    // A face in the fold of a photo across both pages. The painted pictures have none, so the book is told of one.
    let beforeAcross = model.year, home = beforeAcross.month(7)!.pages.first { $0.placed.contains { $0.photo.aspect > 1.9 } }?.id ?? softPage.id
    model.edit { new in
        guard var page = new.page(home), let wide = page.placed.max(by: { $0.photo.aspect < $1.photo.aspect })?.photo else { return [] }
        page.placed = Page(photos: [wide]).placed; page.see(PhotoSubject(x: 0.47, y: 0.4, width: 0.06, height: 0.2, hasFaces: true), in: wide.id)
        page.fitAtOnce(); new.put(page)
        new.layAcross(wide.id, of: home)
        let left = new.openPages(with: home)!.left.id
        new.edit(monthOf: left) { $0.setFocus(wide.id, .middle) }
        return Set(new.pages.filter(\.needsLayout).map(\.id))
    }
    func fold() -> PrintProblem? { desk.problems.first { if case .onFold = $0.kind { true } else { false } } }
    await run.until("the face in the fold is found") { fold() != nil }
    if let problem = fold() {
        await go(problem.kind, .canvas, "11b-face-in-the-fold"); await run.dark(true); run.shot("11b-face-in-the-fold-dark"); await run.dark(false)
        run.realClick(onNote(solveOrLeave)); await run.settle()
        run.expect("it is on one page now", fold() == nil && model.year.isAcross(home)); run.shot("11c-off-the-fold")
        run.press("\u{1b}", code: 53); await run.wait(0.2)
    }
    while !model.year.isLike(beforeAcross), model.canUndo { model.undo() }
    await run.settle()

    // On the back of the cover, which opens for it; a face under the title of the front; and a photo that was deleted since.
    let beforeCover = model.year, tools = stage.tools as? Tools, front = beforeCover.cover.front?.photo.id
    let onPages: [Photo] = beforeCover.month(7)!.pages.flatMap { $0.placed.map(\.photo) }
    let wide: Photo? = onPages.filter { $0.id != front && $0.aspect > 1.2 && $0.aspect < 1.6 }.max { $0.width < $1.width }
    model.edit { new in
        new.cover.text = String(repeating: "Twelve months, eight trips and one very wet tent. ", count: 150)
        if let wide {
            new.cover.design = .full
            new.cover.setPhoto(wide, on: .front); new.cover.see(PhotoSubject(x: 0.4, y: 0.74, width: 0.2, height: 0.12, hasFaces: true), on: .front)
        }
        return []
    }
    await run.until("the text on the back is found") { has(.coverTextIsCut(.back)) }
    stage.show(.canvas); await run.settle()
    if let problem = desk.problems.first(where: { $0.kind == .coverTextIsCut(.back) }) { desk.show(problem) }
    await run.until("the note is on the back") { isNoteThere() && stage.focused.page == Tools.backID }
    await run.settle()
    run.expect("the cover is open for it", tools?.isCoverOpen == true); run.shot("11d-back-of-the-cover")
    run.press("\r"); await run.settle()
    run.expect("the text on the back fits", !has(.coverTextIsCut(.back)) && model.year.cover.text.hasSuffix("…")); run.shot("11e-back-solved")
    run.press("\u{1b}", code: 53); tools?.openCover(false); await run.settle()
    run.expect("a face under the title is found", wide == nil || has(.faceUnderTitle))
    if has(.faceUnderTitle) {
        await go(.faceUnderTitle, .canvas, "11f-face-under-the-title")
        run.press("\r"); await run.settle()
        run.expect("the face is clear of the title", !has(.faceUnderTitle)); run.shot("11g-face-clear")
        run.press("\u{1b}", code: 53); await run.settle()
    }
    if let library = model.library as? FolderLibrary, let lost = model.year.page(softPage.id)?.placed.first?.id {
        library.deleted = [lost]
        desk.toggle(); await run.until("the photo that was deleted is found") { has(.missingPhoto(lost, page: softPage.id)) }
        await run.wait(0.4); run.shot("11h-missing-in-the-list"); await run.dark(true); run.shot("11h-missing-in-the-list-dark"); await run.dark(false)
        run.expect("without it nothing can be saved, not even a proof", !desk.canSave && !desk.canSaveProof)
        await go(.missingPhoto(lost, page: softPage.id), .canvas, "11i-missing-photo")
        library.deleted = []
        desk.toggle(); await run.until("it is back") { !has(.missingPhoto(lost, page: softPage.id)) }; desk.close()
    }
    while !model.year.isLike(beforeCover), model.canUndo { model.undo() }
    await run.settle()

    // A small window, the keyboard, less motion.
    model.undo(); stage.show(.canvas); stage.isCalm = true; stage.fly(to: .all); await run.settle()
    run.window?.setContentSize(CGSize(width: 820, height: 560)); await run.settle()
    await run.until("the empty page is back in the list") { has(.emptyPage(empty)) }
    desk.toggle(); await run.wait(0.3); run.shot("12-small-window")
    /// Through the window, to whatever has the keys.
    func key(_ characters: String, _ code: UInt16) {
        if let window = run.window, let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) { window.sendEvent(event) }
    }
    key("\u{f701}", 125); await run.wait(0.1)
    run.expect("the arrow keys choose", desk.selected == desk.problems.first?.id)
    key("\u{1b}", 53); await run.wait(0.3)
    run.expect("Escape closes the list, and the stage has the keys again", desk.panel == nil && run.window?.firstResponder === stage.view)
    desk.toggle(); await run.wait(0.3); run.window?.makeFirstResponder(stage.view)
    key("\u{1b}", 53); await run.wait(0.3)
    run.expect("also when the stage was clicked meanwhile", desk.panel == nil)
    if let problem = desk.problems.first(where: { $0.kind == .emptyPage(empty) }) { desk.show(problem) }; await run.wait(0.3)
    run.expect("less motion: at once there", stage.focused.isClose && noteFrame != nil)
    await run.settle(); run.shot("12-small-window-note")
    stage.isCalm = false
    run.window?.setContentSize(CGSize(width: 1440, height: 900)); stage.fly(to: .all); await run.settle()

    // Saving: only a few pages, that is quicker. Then too few pages have to be fixed first.
    model.edit { new in new = good; new.edit(month: 7) { $0.pages = Array($0.pages.prefix(4)) }; return [] }
    await run.until("too few pages") { has(.tooFewPages(missing: 22)) }
    await run.settle(); run.shot("13-growing")
    if let few = desk.problems.first(where: { $0.kind == .tooFewPages(missing: 22) }) { desk.show(few) }
    await run.settle(); await run.wait(0.3)
    run.expect("while months are empty, too few pages lead to their buttons", !stage.wish.isOpen && desk.panel == nil && stage.isHome && run.control("Make All Pages") != nil)
    run.shot("13b-more-pages"); await run.dark(true); run.shot("13b-more-pages-dark"); await run.dark(false)
    // What a book is asked whose months all have pages.
    stage.wish.ask(.book, length: 26); await run.until("it is counted") { stage.wish.likely != nil }; await run.wait(0.4)
    run.shot("13c-how-many-pages"); await run.dark(true); run.shot("13c-how-many-pages-dark"); await run.dark(false)
    stage.wish.close(); await run.wait(0.1)  // the question still fades out, and the click has to go through it
    let folder = FileManager.default.temporaryDirectory.appending(path: "photobook-print-\(ProcessInfo.processInfo.processIdentifier)/Photo Book 2025")
    desk.folder = folder
    run.realClick(save())
    // The photos are looked for first, which takes a slow Mac a moment.
    await run.expectSoon("what must be fixed is shown before saving") { isListThere() && model.exporting == nil }
    await run.wait(0.4); run.shot("14-before-saving"); await run.dark(true); run.shot("14-before-saving-dark"); await run.dark(false)
    // A proof can be made of a book that is not finished, with the quieter button under the first one.
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    run.realClick(button("Save a Proof…"))
    await run.until("the proof is saved", within: 30) { desk.panel == .proof && model.exporting == nil }
    let proof = model.proof.flatMap { CGPDFDocument($0 as CFURL) }
    run.expect("the front, two double pages and the back, in one file", proof?.numberOfPages == 4 && model.proof?.lastPathComponent == "2025 proof.pdf" && model.saved.isEmpty)
    await run.wait(0.4); run.shot("14-proof-saved"); await run.dark(true); run.shot("14-proof-saved-dark"); await run.dark(false)
    // The list may still wait there until the panel before it has left, and a click must not come sooner than its button.
    desk.close(); await run.wait(0.3); run.realClick(save()); await run.until("the list is there to save from") { isListThere() }; await run.wait(0.4)
    run.realClick(underTheList()); await run.until("saving starts", within: 3) { model.exporting != nil }
    await run.until("saving ends", within: 30) { model.exporting == nil }
    let sizes = ["2025 pages.pdf", "2025 cover.pdf"].map { (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: $0).path)[.size] as? Int) ?? 0 }
    print("files:", sizes)
    await run.wait(0.4)
    run.expect("both files are there, and what to choose at Saal", sizes.allSatisfy { $0 > 10_000 } && desk.panel == .saved)
    run.shot("15-saved"); await run.dark(true); run.shot("15-saved-dark"); await run.dark(false)
    run.realClick(button("Show Files")); run.realClick(button("Open Saal’s Page")); await run.wait(0.1)
    run.expect("the buttons would open the files and Saal's page", desk.opened == model.saved + [desk.shop.upload])
    model.edit { $0.cover.title = "Another title"; return [] }; await run.settle()
    run.expect("the files are older than the book now", model.isWrittenOld && desk.panel == .saved)
    run.shot("15b-changed-since"); await run.dark(true); run.shot("15b-changed-since-dark"); await run.dark(false)
    model.undo(); await run.settle(); run.expect("and with the change undone they are not", !model.isWrittenOld)

    // Another printer: its page counts, the sizes the app knows from its template generator, and its own files.
    func pages(_ count: Int) { model.edit { new in new.edit(month: 7) { book in while book.pages.count < count { book.addPage(after: nil) }; book.pages = Array(book.pages.prefix(count)); for i in 4..<count { book.setText(book.pages[i].id, text: "A page for later") } }; return [] } }
    pages(26); await run.settle(); await run.until("Saal prints 26 pages") { desk.problems.isEmpty }
    desk.close(); desk.toggle(); await run.wait(0.8)  // by then the old one would have left
    await run.expectSoon("closed and opened again at once, the list is there") { isListThere() }; await run.real("15c-opened-at-once")
    desk.close(); await run.expectSoon("closed, it is gone") { run.control("Save a Proof…") == nil }
    desk.toggle(); await run.wait(0.4); desk.close(); await run.wait(0.08); desk.toggle(); await run.wait(0.8)
    await run.expectSoon("opened again while it was still leaving, the list is there") { isListThere() }
    desk.choose(.saal19); await run.until("the text is small in the small book") { desk.problems.contains { if case .smallText = $0.kind { true } else { false } } }
    await run.settle(); run.expect("the list is open for the small book", isListThere()); run.shot("16-saal-19")
    desk.choose(.ceweXL); await run.until("CEWE has no book of 26 pages") { has(.wrongStep(missing: 6)) }
    await run.wait(0.4); run.shot("17-cewe-pages"); await run.real("17b-cewe-pages-real")
    await run.press(control: "Add 6 Empty Pages"); await run.until("one click adds the pages CEWE wants") { desk.problems.isEmpty && model.year.pages.count == 32 }
    model.undo(); await run.until("one undo takes them out") { has(.wrongStep(missing: 6)) && model.year.pages.count == 26 }
    pages(32); await run.until("nothing is missing") { desk.problems.isEmpty && desk.canSave }
    await run.settle(); await run.wait(0.3); run.expect("the list is still open", isListThere()); await run.real("20-cewe-ready"); await run.dark(true); await run.real("20-cewe-ready-dark"); await run.dark(false)
    desk.save(); await run.until("saving starts again", within: 3) { model.exporting != nil }
    await run.until("saving ends again", within: 30) { model.exporting == nil }
    let file = CGPDFDocument(folder.appending(path: "2025 pages.pdf") as CFURL)
    run.expect("single pages without bleed at the fold, with an empty one at both ends", file?.numberOfPages == 34 && abs((file?.page(at: 2)?.getBoxRect(.mediaBox).width ?? 0) * 25.4 / 72 - 293) < 0.01)
    await run.wait(0.4); await run.real("21-cewe-saved"); await run.dark(true); await run.real("21-cewe-saved-dark"); await run.dark(false)
    desk.close(); await run.wait(0.3); desk.toggle(); await run.wait(0.4)
    await run.press(control: "How to Order at CEWE…"); await run.wait(0.4)
    run.expect("what to choose there can be read again later", desk.panel == .ordering && run.control("Open CEWE’s Page") != nil); await run.real("21b-how-to-order"); await run.dark(true); await run.real("21b-how-to-order-dark"); await run.dark(false)
    // The same after a change: the old files are not to be uploaded.
    run.expect("the files of this book are at hand there", run.control("Show Files") != nil)
    model.edit { $0.cover.title = "Another title"; return [] }; await run.settle()
    await run.expectSoon("after a change it offers to save again, and no longer the old files") { model.isWrittenOld && desk.panel == .ordering && run.control("Save Again…") != nil && run.control("Show Files") == nil }
    await run.real("21c-how-to-order-changed"); await run.dark(true); await run.real("21c-how-to-order-changed-dark"); await run.dark(false)
    model.undo(); await run.settle()
    desk.close(); stage.show(.book); await run.settle(); run.shot("22-cewe-in-book")
    try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    run.expect("the files are removed again", !FileManager.default.fileExists(atPath: folder.path))
    model.edit { $0 = good; return [] }  // for KEEP=1
    run.expect("no problem came up", model.problem == nil)
}
#endif
