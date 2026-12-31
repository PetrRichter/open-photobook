#if CHECKS
import AppKit
import BookCore

/// Run with ./check.sh Trips: a book of two albums made in the sheet, in all four views; books by dates with 14 chapters and with one; a year
/// from the library by date; changing between them, renaming, deleting and bringing back, chapters added and renamed, a year started over, books from another folder. Four windows: PART=Albums|Dates|Year|Others picks one.
@MainActor func tripsCheck(_ run: CheckRun) async {
    let part = ProcessInfo.processInfo.environment["PB_PART"]
    let model = run.model, stage = run.stage, shelf = stage.shelf
    func day(_ month: Int, _ day: Int, _ year: Int = 2025) -> Date { Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))! }
    /// The way macOS sends keys: to whatever has the focus.
    func type(_ text: String) {
        guard let window = run.window else { return }
        for letter in text {
            if let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: String(letter), charactersIgnoringModifiers: String(letter), isARepeat: false, keyCode: letter == "\r" ? 36 : 0) { window.sendEvent(key) }
        }
    }
    func fits(_ what: String) {
        let room = CGRect(origin: .zero, size: stage.size).insetBy(dx: -1, dy: -1)
        run.expect("\(what) is in the window", stage.isHome && (stage.scene.pages.map(\.place.rect) + stage.scene.photos.map(\.place.rect)).allSatisfy { room.contains(stage.camera.toScreen($0, stage.size)) })
    }
    func opened(_ title: String) async { await run.until("“\(title)” is open") { model.year.title == title && !shelf.isOpen }; await run.settle() }
    func fillAll(within seconds: Double) async {
        for n in model.year.numbers { model.fill(n) }
        await run.until("all chapters are filled", within: seconds) { model.fills.isEmpty }; await run.settle()
    }
    /// The four views, from the whole book to the pages.
    func views(_ name: String) async {
        stage.fly(to: .all); await run.settle(); fits(name); run.shot("\(name)-1-canvas")
        stage.show(.flow); await run.settle(); run.shot("\(name)-2-flow")
        let flow = stage.placement(for: .flow) as! FlowPlacement
        flow.morph(to: -1, stage: stage); await run.settle(); run.shot("\(name)-3-flow-wall")
        flow.morph(to: 1, stage: stage); await run.settle()
        stage.show(.live); await run.settle(); await run.wait(0.5); run.shot("\(name)-4-live")
        stage.show(.book); await run.settle(); await run.wait(0.5); run.shot("\(name)-5-book")
        let strip = (stage.placement(for: .book) as! BookPlacement).strip
        stage.view.point(to: CGPoint(x: 40, y: 400)); strip.point(to: strip.bounds.width * 0.6); await run.wait(0.8); run.shot("\(name)-6-strip"); strip.point(to: nil); stage.view.point(to: nil)
        stage.show(.canvas); stage.fly(to: .all); await run.settle()
    }
    await run.settle()
    let year = model.year
    run.expect("it starts with the year that has month folders", year.title == "2025" && model.years == [2025, 2024])

    if part == "Albums" {
        // Two albums.
        shelf.open(); await run.wait(0.5)
        // The two largest trips of July; the longer name is the harder one for the walls.
        let july = model.folders[0].children!.first { $0.name == "7-July" }!, trips = july.children!.filter { $0.name != "Camera Roll" }.sorted { $0.name.count < $1.name.count }
        let long = trips.last!, short = trips[trips.count - 2]
        shelf.unfolded = [model.folders[0].id, july.id]
        shelf.pick(long); shelf.pick(short)
        await run.until("the photos are counted") { shelf.canMake }
        print("chapters:", shelf.plan?.chapters.map(\.name) ?? [], "with \(shelf.plan?.photos ?? 0) photos")
        run.expect("two chapters", shelf.plan?.chapters.map(\.name) == [short.name, long.name] && shelf.plan?.photos ?? 0 > 30)
        type("Summer"); await run.wait(0.3)
        run.expect("the name can be typed at once", shelf.name == "Summer")
        // A wish for its length.
        await run.until("the pages are counted") { shelf.plan != nil }
        shelf.length = 40; await run.until("the wish is counted") { shelf.likely != nil }; await run.wait(0.3)
        run.expect("about as many pages as were wished for", shelf.likely.map { $0.pages <= 40 && $0.pages > 24 } ?? false)
        await run.real("01a-new-book-40-pages"); await run.dark(true); await run.real("01a-new-book-40-pages-dark"); await run.dark(false)
        shelf.length = nil; await run.wait(0.3)
        await run.real("01-new-book"); await run.dark(true); await run.real("01-new-book-dark"); await run.dark(false)
        type("\r")
        await opened("Summer")
        run.expect("the photo from the form is on its cover, and the printer is still open", model.year.cover.front != nil && model.year.cover.leavesPrinterOpen)
        fits("the new book"); run.shot("02-summer-empty")
        await fillAll(within: 25)
        run.expect("the pages have the album's name and days", model.year.pages[0].title == short.name && model.year.pages.contains { $0.title.hasSuffix("July") })
        await views("03-summer")
        // The whole book once more, with a number of pages.
        let usual = model.year, wish = stage.wish
        wish.ask(.book); await run.until("it is counted") { wish.likely != nil }; await run.wait(0.4)  // it still comes in
        run.expect("it asks before all pages go", wish.isOpen && wish.isAgain && stage.bookWaits)
        run.shot("03a-whole-book"); wish.length = 40; await run.wait(0.3); await run.until("it is counted again") { wish.likely.map { $0 != wish.usual } ?? false }
        let said = wish.likely?.pages ?? 0
        run.shot("03b-whole-book-40"); await run.dark(true); run.shot("03b-whole-book-40-dark"); await run.dark(false)
        wish.make(); await run.until("all pages are made again", within: 40) { model.fills.isEmpty }; await run.settle()
        run.expect("as many as were said: \(said), now \(model.year.pages.count)", abs(model.year.pages.count - said) <= 4 && model.year.cover.length == 40)
        run.shot("03c-longer"); model.undo(); await run.settle()
        run.expect("one step back", model.year.isLike(usual))
        stage.fly(to: .month(2)); await run.settle(); run.shot("04-chapter")
        print("the title: \(stage.whereabouts), the whole book in the window: \(stage.isHome)")
        run.expect("the title says the chapter", stage.whereabouts.title == long.name); stage.fly(to: .all); await run.settle()

        // All books, at the left.
        shelf.toggle(); await run.until("the covers are there") { shelf.glances.count == 3 }; await run.wait(1.2)
        run.expect("the new book has its pages, the year waits", shelf.glances[model.year.year]?.book.pages.isEmpty == false && shelf.glances[2024]?.photos.count == 9 && shelf.started.isDisjoint(with: model.years ?? []))
        await run.real("05-shelf"); await run.dark(true); await run.real("05-shelf-dark"); await run.dark(false)
        run.window?.setContentSize(CGSize(width: 820, height: 560)); await run.wait(0.6); await run.real("05-shelf-small"); run.window?.setContentSize(CGSize(width: 1440, height: 900)); await run.wait(0.4)
        run.press("\u{1b}", code: 53); run.expect("Escape folds it away", !shelf.isOpen); await run.settle()

        // Back to the year and here again, changed on both sides.
        model.edit { $0.cover.subtitle = "Two tours"; return [] }
        let summer = model.year
        stage.changeYear(2025); await opened("2025")
        run.expect("the year is as it was", model.year.isLike(year) && !model.canUndo); fits("the year")
        stage.changeYear(summer.year); await opened("Summer")
        run.expect("so is the book, with its undo steps", model.year.isLike(summer) && model.canUndo)
        shelf.newName = "Alps"; shelf.rename(); await run.settle()
        run.expect("renamed with its cover", model.books.map(\.name) == ["Alps"] && stage.whereabouts.title == "Alps" && model.year.cover.title == "Alps")
        let alps = model.year

        // Deleted and brought back.
        shelf.delete(); await opened("2025")
        run.expect("the book is gone", !model.books.contains { $0.number == alps.year } && model.canBringBack?.name == "Alps"); run.shot("12-deleted")
        shelf.bringBack(); await opened("Alps")
        run.expect("and back as it was", model.year.isLike(alps) && model.canUndo && model.books.count == 1); run.shot("13-back")

        // A version, and back to it.
        let menus = NSApp.mainMenu?.items.compactMap(\.submenu) ?? []
        menus.forEach { $0.update() }  // SwiftUI fills them in only when somebody looks
        let file = menus.flatMap(\.items).first { $0.title == "Keep a Version" }
        run.expect("Command-S keeps a version", file?.keyEquivalent == "s" && file?.keyEquivalentModifierMask == .command)
        shelf.keepVersion(); await run.wait(0.8)
        run.expect("the version is in the list", shelf.isOpen && shelf.showsVersions && shelf.versions.first?.pages == alps.pages.count)
        await run.real("17-versions"); await run.dark(true); await run.real("17-versions-dark"); await run.dark(false)
        let kept = shelf.versions[0]
        shelf.close(); model.edit { $0.cover.subtitle = "Something bold"; return [] }; await run.settle()
        shelf.goBack(to: kept); await run.until("the book is as it was") { model.year.isLike(alps) }; await run.settle()
        run.expect("what was there is kept too", model.versions.count >= 2 && model.canUndo)

        // Its chapters: another name, and one more.
        let four = model.year
        shelf.showChapters(); await run.wait(0.8); await run.real("19-chapters"); await run.dark(true); await run.real("19-chapters-dark"); await run.dark(false)
        shelf.ask(toRenameChapter: 1); await run.wait(0.4); shelf.isRenamingChapter = false; await run.wait(0.4); shelf.newName = "First Days"; shelf.renameChapter(); await run.settle()
        run.expect("the chapter has its new name, also on its first page", model.year.name(1) == "First Days" && model.year.month(1)?.pages.first?.title == "First Days")
        shelf.addChapters(); await run.wait(0.5)
        if let third = trips.first { shelf.pick(third) }
        await run.until("the photos are counted") { shelf.canMake }; await run.wait(0.3); await run.real("20-more-chapters")
        shelf.usePhotos(); await run.until("it has its photos") { model.canFill(3) }; await run.settle()
        run.expect("a chapter more, and the others as they were", model.year.numbers == 1...3 && model.year.month(2) == four.month(2)); await run.real("21-three-chapters")
        shelf.close(); await run.settle(); fits("three chapters"); run.shot("22-three-chapters-canvas")
        while !model.year.isLike(four), model.canUndo { model.undo() }
        await run.settle(); run.expect("undone, the chapter is gone", model.year.numbers == 1...2 && model.loose[3] == nil)
    }
    if part == "Dates" {
        // What the first window made is there when the app starts again.
        if ProcessInfo.processInfo.environment["PART"] == nil { run.expect("the book is known after a new start", model.books.map(\.name) == ["Alps"]) }
        // By dates.
        shelf.open(); await run.wait(0.4); shelf.kind = .dates; shelf.from = day(7, 1); shelf.to = day(7, 24); await run.wait(0.1)
        await run.until("the days are counted") { shelf.canMake }; await run.wait(0.3)
        print("chapters:", shelf.plan?.chapters.map(\.name) ?? [])
        run.expect("a chapter for each of 14 days", shelf.plan?.chapters.count == 14 && shelf.plan?.name == "1–24 July 2025"); await run.real("06-dates")
        shelf.make(); await opened("1–24 July 2025")
        run.shot("07-days-empty")
        NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))  // so that SwiftUI names its controls
        await run.expectSoon("all pages are one click away") { run.control("Make All Pages") != nil }
        await fillAll(within: 25)
        await views("08-days")
        shelf.open(); shelf.from = day(7, 18); shelf.to = day(7, 18); await run.wait(0.1)
        await run.until("the day is counted") { shelf.canMake }
        shelf.make(); await opened("18 July 2025"); run.shot("09-one-chapter-empty")
        run.expect("“Make pages” has its words beside a short chapter", stage.view.pins.contains { $0.pin.id == "make 1" && $0.form == .whole && !$0.host.isHidden }); await fillAll(within: 15); await views("10-one-chapter")
    }
    if part == "Others" {
        // Another copy of the app with the same year, one more year and a book.
        let books = URL(filePath: ProcessInfo.processInfo.environment["PB_BOOKS"]!), other = BookStore(folder: books.appending(path: "Other/PhotoBook"))
        var theirs = year; theirs.cover.title = "From the Other App"
        var parts: Set<YearPart> = [.cover]; try? other.save(theirs, &parts)
        let own = OwnBook(number: 23_456, name: "Lake Days", chapters: [OwnBook.Chapter(name: "July", album: nil, from: day(7, 1), to: day(7, 24))])
        try? other.save(own); try? other.save(Cover(year: 2019, months: []))
        model.edit { $0.cover.title = "Made Here"; return [] }; await run.settle()

        shelf.folder = books.appending(path: "Nothing"); shelf.bringIn()
        run.expect("an empty folder is explained", model.problem?.contains("no books") == true); model.problem = nil; await run.wait(0.5)
        shelf.toggle(); await run.wait(0.5); await run.real("14b-shelf-before")
        shelf.folder = books.appending(path: "Other"); shelf.bringIn(); await run.wait(0.8)
        run.expect("it asks about the year only", shelf.isReplacing && shelf.differing == "“2025”")
        shelf.isReplacing = false; await run.wait(0.4); shelf.bringIn(replacing: false); await opened("2019")
        run.expect("the new ones are here, and the shelf has folded away", model.years == [2025, 2024, 2019] && model.books.contains(own) && !shelf.isOpen)
        stage.changeYear(2025); await opened("2025")
        run.expect("mine was kept", model.year.cover.title == "Made Here" && model.canUndo)
        shelf.bringIn(); await run.wait(0.8); shelf.isReplacing = false; await run.wait(0.4); shelf.bringIn(replacing: true)
        await run.until("theirs is on the stage") { model.year.cover.title == "From the Other App" }; await run.settle(); fits("theirs"); run.shot("15-brought-in")
        run.expect("undo knows nothing of the old one", !model.canUndo)
        shelf.bringIn(); run.expect("a second time there is nothing to do", model.problem?.contains("already") == true); model.problem = nil; await run.wait(0.5)
        stage.changeYear(own.number); await opened("Lake Days"); run.expect("the book has its photos", !model.loose.isEmpty); run.shot("16-lake-days")
        run.expect("what was replaced is a version", BookStore(folder: books).versions(of: 2025).contains { $0.name != nil })

        // The disk does not take a change: a folder lies where the cover's file belongs.
        let file = books.appending(path: "Book \(own.number)/\(own.number) cover.json")
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        model.edit { $0.cover.subtitle = "Not on the disk"; return [] }
        run.expect("it says so", model.problem != nil && model.isUnsaved); model.problem = nil; await run.wait(0.6)
        run.shot("18-not-saved"); await run.dark(true); run.shot("18-not-saved-dark"); await run.dark(false)
        run.window?.setContentSize(CGSize(width: 820, height: 560)); await run.wait(0.6); run.shot("18-not-saved-small"); run.window?.setContentSize(CGSize(width: 1440, height: 900)); await run.wait(0.4)
        try? FileManager.default.removeItem(at: file)
        run.expect("and saves once it works again", model.saveAll() && !model.isUnsaved)
    }
    if part == "Year" {
        // A year without folders.
        stage.changeYear(2024); await opened("2024")
        run.expect("a month's photos come by date", model.loose.count > 10 && model.canFill(3)); run.shot("11-year-by-date")
        await run.frames("flying over a year of 2,400 photos") { stage.fly(to: .month(6)); await run.wait(1.2); stage.fly(to: .all); await run.settle() }
        // In flight only the layers of the buttons move.
        await run.wait(0.3)  // a covered window lays its buttons out a moment later
        let astray = model.loose.keys.sorted().filter { month in
            guard let button = stage.view.frame(ofPin: "make \(month)"), let room = stage.rect(of: .own("month \(month)")) else { return true }
            // At the right end of its place, or, wider than that, from its beginning into the gap to the next month.
            let isInside = abs(button.maxX - room.maxX) <= 1, isOver = button.maxX > room.maxX && abs(button.minX - room.minX + 8) <= 1
            return !((isInside || isOver) && abs(button.midY - room.midY) <= 1)
        }
        for month in astray { print("month \(month): the button at", stage.view.frame(ofPin: "make \(month)") as Any, "its place", stage.rect(of: .own("month \(month)")) as Any) }
        run.expect("the buttons stand at their months after a flight", astray.isEmpty)
        stage.fly(to: .month(6)); await run.wait(0.25); run.shot("11a-flying"); stage.fly(to: .all); await run.settle()
        model.fill(3); await run.until("March is filled", within: 25) { model.fills.isEmpty }; await run.settle(); run.shot("12-march-by-date")
        // Started over, and back.
        let filled = model.year
        shelf.ask(toStartOver: 2024); run.expect("it asks before a year is started over", shelf.isStartingOver); await run.wait(0.4); shelf.isStartingOver = false; await run.wait(0.4)
        shelf.startOver(); await run.until("the year is empty") { model.year.pages.isEmpty }; await run.settle(); run.shot("12b-started-over")
        shelf.toggle(); await run.wait(1); run.expect("it waits with the other years, and its versions are there", !shelf.started.contains(2024) && shelf.kept.contains(2024)); await run.real("12c-shelf"); shelf.close()
        model.undo(); await run.settle(); run.expect("one undo brings all of it back", model.year.isLike(filled))
        stage.show(.live); await run.settle(); run.shot("13-year-by-date-live")
        stage.show(.flow); await run.settle(); (stage.placement(for: .flow) as! FlowPlacement).morph(to: -1, stage: stage); await run.settle(); await run.wait(1); run.shot("14-year-by-date-flow")
        await tripByDate(run)
    }
}

/// June of the year without folders, with an album of five days in it and three photos that count as receipts; then with another number of pages.
@MainActor private func tripByDate(_ run: CheckRun) async {
    let model = run.model, stage = run.stage, wish = stage.wish
    guard let library = model.library as? FolderLibrary, let tools = stage.tools as? Tools, let june = model.offered[6], june.count > 100 else { return run.expect("June has photos", false) }
    func day(_ day: Int) -> Date { bookCalendar.date(from: DateComponents(year: model.year.year, month: 6, day: day))! }
    stage.show(.canvas); stage.fly(to: .all); await run.settle()
    library.trips = [("Rome", day(5), day(10))]
    // A look at the photos soon after another one is left out when they take long to read.
    for _ in 0..<40 where !model.folders.contains(where: { $0.name == "Rome" }) { _ = await model.refresh(); await run.wait(0.5) }
    let papers = Set(june.filter { $0.date > day(12) }.prefix(3).map(\.id))
    model.isUseful = { id, _ in papers.contains(id) }
    model.fill(6); await run.until("June is filled", within: 60) { model.fills.isEmpty }
    run.expect("it says what is in the tray", stage.notice?.contains("3 receipts and documents") == true)
    stage.fly(to: .month(6)); await run.settle(); run.shot("15-june-with-a-trip"); await run.dark(true); run.shot("15-june-with-a-trip-dark"); await run.dark(false)
    let pages = model.year.month(6)?.pages ?? []
    run.expect("the album has pages and a title of its own: \(pages.map(\.title).filter { !$0.isEmpty })", pages.contains { $0.title.hasPrefix("Rome · 5–9 June") })
    run.expect("the receipts wait in the tray", Set(model.year.month(6)?.leftOut?.useful ?? []) == papers && papers.allSatisfy { model.year.page(of: $0) == nil })
    // The tray opens at the photo nearest to the open pages: that has to be a receipt, or close to one.
    let tray = model.loose[6] ?? [], bills = tray.filter { papers.contains($0.id) }.map(\.date)
    func far(_ spread: Spread) -> Double {
        guard let near = spread.nearest(1, of: tray).first, let photo = tray.first(where: { $0.id == near }) else { return .infinity }
        return bills.map { abs($0.timeIntervalSince(photo.date)) }.min() ?? .infinity
    }
    if let spread = model.year.spreads.filter({ $0.month == 6 }).min(by: { far($0) < far($1) }) {
        // On the controls, or they leave together with the tray while the pointer rests.
        let aside = CGPoint(x: 330, y: 884)
        stage.show(.book); stage.fly(to: .spread(spread.id)); await run.settle()
        stage.view.point(to: aside); tools.isTrayOpen = true; await run.wait(0.8)
        run.expect("the tray is there to be seen", !stage.isQuiet); run.shot("16-receipts-in-the-tray")
        await run.dark(true); stage.view.point(to: aside); await run.wait(0.3); run.shot("16-receipts-in-the-tray-dark"); await run.dark(false)
        stage.view.point(to: nil)
        tools.isTrayOpen = false; tools.show(.photos); tools.browser.onlyNew = true; await run.wait(1.2); run.shot("17-receipts-in-the-side-bar")
        tools.browser.onlyNew = false; tools.show(nil); stage.show(.canvas); await run.settle()
    }

    wish.ask(.month(6)); await run.until("the month is counted") { wish.likely != nil }; await run.wait(0.4); run.shot("18-pages-again")
    wish.length = 8; await run.wait(0.3); await run.until("the wish is counted") { wish.likely?.pages == 8 }
    run.expect("some photos will have no room", wish.likely?.left ?? 0 > 0)
    run.shot("18-pages-again-8"); await run.dark(true); run.shot("18-pages-again-8-dark"); await run.dark(false)
    run.window?.setContentSize(CGSize(width: 820, height: 560)); await run.wait(0.6); run.shot("18-pages-again-small"); run.window?.setContentSize(CGSize(width: 1440, height: 900)); await run.wait(0.4)
    let lay = model.loose[6]?.count ?? 0, said = wish.waiting
    run.expect("it says how many more", said?.isMore == true)
    wish.make(); await run.until("June is made again", within: 60) { model.fills.isEmpty }
    let come = (model.loose[6]?.count ?? 0) - lay
    run.expect("about so many came to the tray: \(said?.count ?? 0), now \(come)", abs(come - (said?.count ?? 0)) <= 10)
    run.expect("eight pages", model.year.month(6)?.pages.count == 8 && model.year.month(6)?.leftOut?.weaker?.isEmpty == false)
    stage.fly(to: .month(6)); await run.settle(); run.shot("19-june-in-8-pages")
    library.trips = []; model.isUseful = { _, _ in false }
}
#endif
