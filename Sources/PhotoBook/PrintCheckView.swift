import AppKit
import BookCore
import SwiftUI
import UniformTypeIdentifiers

/// What is wrong with the book before it is printed, and the way to the printer. The list opens from the page counter; a problem that is
/// clicked is looked at in the current view, where a small note offers to solve it.
@MainActor @Observable final class PrintDesk {
    enum Panel { case problems, sizes, ordering, saved, proof }
    private(set) var panel: Panel?
    /// What the window shows of it. Only `set` changes the two.
    let door = Doorway<Panel>()
    /// Without those that somebody said are fine; `accepted` counts them.
    private(set) var problems: [PrintProblem] = []
    private(set) var accepted = 0
    var mustFix: [PrintProblem] { problems.filter(\.isMustFix) }
    var worthALook: [PrintProblem] { problems.filter { !$0.isMustFix } }
    /// Chosen with the arrow keys.
    fileprivate(set) var selected: PrintProblem.ID?

    /// The note at a problem's place. It stays there, solved or not, until another one is looked at or Escape is pressed.
    private struct Note { var problem: PrintProblem, at: Int, fix: PrintFix?, isHere = false }
    @ObservationIgnored private var note: Note?
    @ObservationIgnored private var hasPin = false
    @ObservationIgnored private var going: Task<Void, Never>?
    @ObservationIgnored private var checking: Task<Void, Never>?
    @ObservationIgnored private var isOld = false
    /// The photos of the book that are no longer there, and those that were asked for. The library is asked again when somebody opens the list, saves, or comes back
    /// to the app: perhaps from Apple Photos, where a photo was deleted.
    @ObservationIgnored private var gone: Set<String> = []
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private unowned let stage: Stage
    /// What the open list has shown of each book, and the books whose months without pages it has named. Whatever is new since is shown once more before saving.
    @ObservationIgnored private var seen: [Int: Set<PrintProblem.ID>] = [:]
    @ObservationIgnored private var seenBooks: Set<Int> = []
    private var model: BookModel { stage.model }

    init(_ stage: Stage) {
        self.stage = stage
        watch { [unowned self] in _ = (model.year, model.offered, model.current) } then: { [unowned self] in check() }
        watch { [unowned stage] in _ = (stage.focused, stage.kind) } then: { [unowned self] in place() }
        watch { [unowned self] in _ = model.saved } then: { [unowned self] in tell(.saved) }
        watch { [unowned self] in _ = model.proof } then: { [unowned self] in tell(.proof) }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPhotos() }
        }
        check()
    }
    private func watch(_ read: @escaping () -> Void, then changed: @escaping () -> Void) {
        withObservationTracking(read) { Task { @MainActor [weak self] in self?.watch(read, then: changed); if self != nil { changed() } } }
    }

    private func checkPhotos() { asked = []; check() }
    /// Looks through the book in the background, once more if it has changed by then.
    private func check() {
        isOld = true
        guard checking == nil else { return }
        checking = Task { [stage] in
            defer { withExtendedLifetime(stage) {} }  // it may be replaced meanwhile, see `Workbench`
            while isOld {
                isOld = false
                let year = model.year, offered = model.offered, current = model.current, ids = year.photoIDs, region = Locale.current.region?.identifier
                if !ids.isSubset(of: asked) { asked = ids; gone = await model.library.missing(ids) }
                let all = await Task.detached(priority: .utility) { [gone] in
                    // Those of the book first: some came from other albums or months, and are offered nowhere here.
                    let known = current.merging(offered.values.joined().map { ($0.id, $0) }) { a, _ in a }
                    return PrintCheck.problems(in: year, known: known, gone: gone, region: region)
                }.value
                let found = all.filter { !$0.isAccepted }
                if found != problems { problems = found }
                if all.count - found.count != accepted { accepted = all.count - found.count }
                if panel == .problems { markSeen() }
                if let id = note?.problem.id {
                    if let now = found.first(where: { $0.id == id }) { note!.problem = now; note!.fix = year.fixing(now)?.fix }
                    place()
                }
            }
            checking = nil
        }
    }

    // MARK: The list

    func toggle() { if panel == nil { open(.problems) } else { close() } }
    /// All printers and sizes. For a book without pages it is reached from the bar at the top.
    func toggleSizes() { if panel == .sizes { close() } else { open(.sizes) } }
    func showProblems() { open(.problems) }
    /// What to choose at the printer, and its page: also long after the files were saved, or before, to see what a book costs.
    func showOrdering() { if canOrder { open(.ordering) } }
    var canOrder: Bool { !lacksPrinter && !model.year.pages.isEmpty }
    private func markSeen() {
        let book = model.year.year
        seen[book, default: []].formUnion(problems.map(\.id))
        if !model.empty.isEmpty { seenBooks.insert(book) }
    }
    /// Something is worth a look that the list has not shown yet.
    var hasNews: Bool {
        let book = model.year.year, known = seen[book] ?? []
        return worthALook.contains { !known.contains($0.id) } || !model.empty.isEmpty && !seenBooks.contains(book)
    }
    /// One panel at a time: the side bar stands at the same edge, and the bookshelf would lie over this one.
    private func open(_ new: Panel) { stage.tools?.finish(); (stage.tools as? Tools)?.show(nil); stage.shelf.close(); going?.cancel(); note = nil; place(); selected = nil; if new == .problems { checkPhotos() }; set(new, .smooth(duration: 0.22)); if new == .problems { markSeen() } }
    func close() { if panel != nil { set(nil, .smooth(duration: 0.18)) } }
    private func set(_ new: Panel?, _ animation: Animation?) { panel = new; door.set(new, stage.reduceMotion ? nil : animation) }
    /// The files are there. The panel takes the keys, so whoever is in the middle of something hears of it afterwards.
    private func tell(_ new: Panel) {
        guard isThere(new) else { return }
        if !isElsewhere { return open(new) }
        Task { [weak self] in
            while let self, self.isElsewhere, self.isThere(new) { try? await Task.sleep(for: .seconds(0.5)) }
            if let self, self.isThere(new) { self.open(new) }
        }
    }
    private func isThere(_ new: Panel) -> Bool { switch new { case .saved: !model.saved.isEmpty; case .proof: model.proof != nil; case .problems, .sizes, .ordering: true } }
    private var isElsewhere: Bool {
        if stage.bookWaits || stage.drag != nil { return true }
        guard let tools = stage.tools as? Tools else { return false }
        return tools.typing != nil || tools.cropping != nil || tools.grasp != nil
    }
    /// Escape: closes the list, or takes the note away. False when there was neither.
    func back() -> Bool {
        if panel != nil { close(); return true }
        guard note != nil else { return false }
        let wasSeen = hasPin
        going?.cancel(); note = nil; place()
        if wasSeen { stage.select(nil, page: nil) }
        return wasSeen
    }
    func select(_ step: Int) {
        guard !problems.isEmpty else { return }
        let at = problems.firstIndex { $0.id == selected }
        selected = problems[min(max((at ?? (step > 0 ? -1 : problems.count)) + step, 0), problems.count - 1)].id
    }

    // MARK: At the place

    /// Goes there in the view that is open. The list makes room for a place that has a fix, and stays where only the user can help.
    func show(_ problem: PrintProblem) {
        going?.cancel()
        note = nil; place()
        // A number of pages lies nowhere to be looked at: it is solved for the whole book.
        stage.wish.close()
        // While months have no pages yet, the missing ones are made there: a number for the whole book would put new pages in the place of those that are done.
        let needsMonths = if case .tooFewPages = problem.kind { !model.empty.isEmpty } else { false }
        if !needsMonths, let length = wanted(by: problem), stage.wish.can(.book) { return stage.wish.ask(.book, length: length) }
        let fix = model.year.fixing(problem)?.fix
        // Only the user can help here, but can also say that it is fine. What is about the whole book has no place for a note.
        let hasNote = problem.spread != nil && (fix != nil || canAccept(problem))
        // The buttons that make pages stand on the stage, and some of them under the list.
        if needsMonths { close() }
        if hasNote { set(nil, nil); note = Note(problem: problem, at: places.firstIndex { $0.id == problem.id } ?? 0, fix: fix) }
        (stage.placement as? FlowPlacement)?.openPages(stage)
        stage.fly(to: problem.spread.map { .spread($0) } ?? problem.month.map { .month($0) } ?? .all)
        let side = side(of: problem)
        guard hasNote || side != nil else { return }
        going = Task { [weak onStage = self.stage] in
            // The camera flies in some views, in others pages turn or photos spring to their places. A flight is waited for until it has landed, however long it takes:
            // it counts frames and not seconds, so a slow Mac needs longer, and Canvas takes back whatever is selected before the pages are open.
            let end = ContinuousClock.now + .seconds(1.6)
            try? await Task.sleep(for: .milliseconds(30))
            while !Task.isCancelled, let now = onStage, now.isFlying || ContinuousClock.now < end && now.kind != .canvas && !now.view.isResting { try? await Task.sleep(for: .milliseconds(30)) }
            // The stage may be another one before this is over, see `Workbench`.
            guard !Task.isCancelled, let stage = onStage else { return }
            // Spine and back lie beside the front only while the cover is open.
            if let side, let tools = stage.tools as? Tools, stage.focused.isClose, stage.focused.spread == problem.spread {
                if !tools.isCoverOpen {
                    tools.openCover(true); tools.select(side)  // in Book a cover with nothing selected is closed again
                    let end = ContinuousClock.now + .seconds(1.2)
                    repeat { try? await Task.sleep(for: .milliseconds(30)) } while !Task.isCancelled && ContinuousClock.now < end && (stage.page(tools.id(of: side)) == nil || !stage.view.isResting)
                    if Task.isCancelled { return }
                }
                tools.select(side)
            }
            if note == nil { return }
            note!.isHere = true
            if let photo = photo(of: problem) { stage.select(photo.id, page: side == .back ? Tools.backID : photo.home.page ?? problem.spread) }
            place()
            AccessibilityNotification.Announcement("\(problem.title), \(problem.detail(at: format))").post()
        }
    }
    /// The fewest or the most pages the printer takes, when there are not enough or too many.
    private func wanted(by problem: PrintProblem) -> Int? {
        switch problem.kind { case .tooFewPages: format.ownPages.lowerBound; case .tooManyPages: format.ownPages.upperBound; default: nil }
    }
    private var places: [PrintProblem] { problems.filter { $0.spread != nil } }

    /// The spine or the back, when it is about them.
    private func side(of problem: PrintProblem) -> Cover.Side? {
        switch problem.kind {
        case .coverTextIsCut(let side), .faintCoverText(let side), .softCover(let side), .cutCoverFace(let side), .missingCover(let side): side == .front ? nil : side
        default: nil
        }
    }
    private func photo(of problem: PrintProblem) -> PhotoSpot? {
        let home: Home
        switch problem.kind {
        case .softPhoto(_, let page), .cutFace(_, let page), .onFold(_, let page, _), .missingPhoto(_, let page): home = .page(page)
        case .softCover(let side), .cutCoverFace(let side), .missingCover(let side): home = .cover(side)
        case .faceUnderTitle: home = .cover(.front)
        default: return nil
        }
        return stage.scene.photos.first { $0.home == home && $0.photo.id == problem.photo?.id }
    }
    private func anchor(_ problem: PrintProblem) -> Anchor? {
        if let photo = photo(of: problem) { return .photo(photo.id) }
        if let side = side(of: problem) { return .page(side == .back ? Tools.backID : Tools.spineID) }
        return switch problem.kind {
        case .titleIsCut(let page), .textIsCut(let page), .captionIsCut(_, let page), .noteIsCut(_, let page), .emptyPage(let page), .softPhoto(_, let page), .cutFace(_, let page), .onFold(_, let page, _), .missingPhoto(_, let page): .page(page)
        default: problem.spread.map { .page($0) }
        }
    }

    /// Puts the note at its place while that is open, and takes it away while it is not.
    private func place() {
        guard let note, note.isHere, stage.focused.isClose, !stage.focused.isAtBack, stage.focused.spread == note.problem.spread, let anchor = anchor(note.problem) else {
            if hasPin { hasPin = false; stage.setPins([], for: "print") }
            return
        }
        hasPin = true
        let isSolved = !problems.contains { $0.id == note.problem.id }, others = places.contains { $0.id != note.problem.id }
        let accept: (() -> Void)? = !isSolved && canAccept(note.problem) ? { [unowned self] in self.accept(note.problem) } : nil
        let view = PrintNote(problem: note.problem, detail: note.problem.detail(at: format), fix: isSolved ? nil : note.fix, isSolved: isSolved, solve: { [unowned self] in solve() }, accept: accept,
                             next: others ? { [unowned self] in next() } : nil, close: { [unowned self] in _ = back() })
        // Where the end of a text is missing, the end has to be seen; and a face under the title is low on the photo, for the title is.
        let edge: Pin.Side = switch note.problem.kind {
        case .textIsCut, .faceUnderTitle, .coverTextIsCut(.front), .coverTextIsCut(.back): .top
        default: .inside
        }
        stage.setPins([Pin(id: "print", anchor: anchor, side: edge, staysInDrag: true) { _ in AnyView(view) }], for: "print")
    }

    func solve() {
        guard let problem = note?.problem else { return }
        var isRemoved = false
        model.endTyping()
        model.edit { year in
            guard let done = year.fixing(problem) else { return [] }
            isRemoved = done.fix == .removePage
            year = done.year
            return done.pages
        }
        // There is no place left to stand at.
        if isRemoved { note = nil; place(); if places.contains(where: { $0.id != problem.id }) { open(.problems) } }
    }
    /// Without going there: what is about the whole book is solved from the list.
    func mend(_ problem: PrintProblem) {
        guard canMend else { return }
        model.endTyping()
        model.edit { year in
            guard let done = year.fixing(problem) else { return [] }
            year = done.year
            return done.pages
        }
    }
    /// Pages that are just being made would take the place of those that are added.
    var canMend: Bool { model.exporting == nil && model.fills.isEmpty }
    func canAccept(_ problem: PrintProblem) -> Bool { !problem.isMustFix && !model.year.unreadable.contains(.cover) }
    /// It is no mistake: it leaves the list and the counter, and stays with the book. From its note on to the next one.
    func accept(_ problem: PrintProblem) {
        guard canAccept(problem) else { return }
        model.endTyping()
        model.edit { $0.accept(problem); return [] }
        // At once, or the way on would count it.
        problems.removeAll { $0.id == problem.id }; accepted += 1
        guard let note else { return }
        let rest = places.filter { $0.id != problem.id }
        if rest.isEmpty { self.note = nil; place() } else { show(rest[note.at % rest.count]) }
    }
    func showAccepted() { model.edit { $0.forgetAccepted(); return [] } }
    private func next() {
        guard let note else { return }
        let all = places, isSolved = !all.contains { $0.id == note.problem.id }
        if !all.isEmpty { show(all[(note.at + (isSolved ? 0 : 1)) % all.count]) }
    }
    /// Return: what the note's first button does. False when there is no note to be seen.
    func press() -> Bool {
        guard hasPin, let note else { return false }
        if note.fix != nil, problems.contains(where: { $0.id == note.problem.id }) { solve() } else { next() }
        return true
    }

    // MARK: The printer

    var format: PrintFormat { model.year.cover.format }
    var product: PrintProduct { format.product }
    var canChoose: Bool { model.exporting == nil && !model.year.unreadable.contains(.cover) }
    /// All pages follow the shape of the new one. A book with typed sizes gets the printer's own when its product is chosen again.
    /// `forNow`: only the shape is meant, and the printer stays open.
    func choose(_ product: PrintProduct, forNow: Bool = false) {
        guard canChoose, product != self.product || lacksPrinter != forNow || format.isTyped && product.page != nil else { return }
        model.endTyping()
        left[model.year.year, default: [:]][self.product.shape] = self.product
        model.edit { $0.choose(product, forNow: forNow) }
    }
    /// Nobody has chosen a printer yet.
    var lacksPrinter: Bool { model.year.cover.leavesPrinterOpen }
    /// From the list of all sizes, and back to what is checked.
    func pick(_ product: PrintProduct) {
        choose(product)
        if !model.year.pages.isEmpty { showProblems() }
    }
    /// The same printer's book of another shape. Pages that are just being made would come in the old one.
    var canReshape: Bool { canChoose && model.fills.isEmpty }
    func choose(_ shape: PrintProduct.Shape) {
        guard canReshape, shape != product.shape else { return }
        let known = left[model.year.year]?[shape].flatMap { $0.printer == product.printer ? $0 : nil }
        if let new = known ?? product.other(shape) { choose(new, forNow: lacksPrinter) }
    }
    /// What a book was in another shape, so that going back gives the same size.
    @ObservationIgnored private var left: [Int: [PrintProduct.Shape: PrintProduct]] = [:]
    /// Numbers that cannot be right are not kept. The old ones stay for the shape of the pages, but nothing is printed with them.
    func setSizes(_ sizes: TemplateSizes?) {
        var old = format.sizes
        old?.pages = 0
        let sizes = sizes.flatMap { product.takes($0) ? $0 : nil } ?? old
        if canChoose, sizes != model.year.cover.template { model.edit(typing: "sizes") { $0.setSizes(sizes) } }
    }
    /// The printer's shop for the region this Mac is set to.
    var shop: PrintProduct.Shop { product.shop(in: Locale.current.region?.identifier) }

    // MARK: Saving

    /// Without a photo that is gone neither the files nor a proof can be made.
    private var lacksPhotos: Bool { problems.contains { switch $0.kind { case .missingPhoto, .missingCover, .missingPhotos: true; default: false } } }
    /// Whether files can be made: without the sizes there is no telling how large.
    var canSave: Bool { model.canExport && !lacksPhotos && !model.year.cover.format.lacksSizes(pages: model.year.pages.count) }

    /// A proof needs no sizes, but every photo.
    var canSaveProof: Bool { model.canExport && !lacksPhotos }

    /// Asks where to and makes the two files. What must be fixed is shown first, and once what is worth a look or that no printer was chosen; from there it is saved anyway.
    func save(anyway: Bool = false) {
        guard model.canExport else { return }
        Task {
            checkPhotos()
            await checking?.value
            if !canSave || !anyway && (!mustFix.isEmpty || lacksPrinter && model.written == nil || hasNews) { return open(.problems) }
            guard let folder = askForFolder(), model.canExport else { return }
            close()
            model.export(to: folder)
        }
    }

    /// One small file to look at and to send. Whatever the printer still needs, the book can already be shown around.
    func saveProof() {
        guard model.canExport else { return }
        Task {
            checkPhotos()
            await checking?.value
            if lacksPhotos { return open(.problems) }
            guard model.canExport, let url = askForProof() else { return }
            close()
            model.exportProof(to: url)
        }
    }
    private var proofName: String { String(localized: "\(model.year.fileName) proof") }

    #if CHECKS
    /// A check never opens a dialog, the browser or Finder: it says where to save, and reads here what would have opened.
    @ObservationIgnored var folder: URL?
    @ObservationIgnored private(set) var opened: [URL] = []
    private func askForFolder() -> URL? { folder }
    private func askForProof() -> URL? { folder?.appending(path: "\(proofName).pdf") }
    func open(_ page: URL) { opened.append(page) }
    func show(_ files: [URL]) { opened += files }
    #else
    private func askForFolder() -> URL? {
        let panel = NSSavePanel()
        panel.title = String(localized: "Save for printing")
        panel.message = String(localized: "Creates a folder with two files for \(product.printer), \(product.name): all pages, and the cover.")
        panel.nameFieldStringValue = String(localized: "\(model.year.fileName) for printing")
        return panel.runModal() == .OK ? panel.url : nil
    }
    private func askForProof() -> URL? {
        let panel = NSSavePanel()
        panel.title = String(localized: "Save a proof")
        panel.message = String(localized: "One small PDF of the whole book, to look at on a screen and to send. It is not for printing.")
        panel.nameFieldStringValue = proofName
        panel.allowedContentTypes = [.pdf]
        return panel.runModal() == .OK ? panel.url : nil
    }
    func open(_ page: URL) { NSWorkspace.shared.open(page) }
    func show(_ files: [URL]) { NSWorkspace.shared.activateFileViewerSelecting(files) }
    #endif
}

// MARK: In plain words

extension PrintProblem {
    var title: String {
        switch kind {
        case .tooFewPages(let missing): String(localized: "\(missing) more pages needed")
        case .tooManyPages(let extra): String(localized: "\(extra) pages too many")
        case .wrongStep(let missing): String(localized: "\(missing) more pages needed")
        case .sizesNeeded: String(localized: "Sizes are missing")
        case .manyPagesHere: String(localized: "Maybe too many pages")
        case .missingPhoto, .missingCover: String(localized: "This photo is missing")
        case .missingPhotos(let count): String(localized: "\(count) photos are missing")
        case .faintText, .faintCoverText: String(localized: "Words are hard to see")
        case .wordsWait: String(localized: "Title and text are left out")
        case .faceUnderTitle: String(localized: "A face is under the title")
        case .smallText:
            switch words {
            case .title: String(localized: "The title gets small")
            case .captions: String(localized: "Captions get small")
            case .notes: String(localized: "Notes get small")
            case .text, nil: String(localized: "The text gets small")
            }
        case .unreadable(.cover): String(localized: "The cover cannot be read")
        case .unreadable: String(localized: "\(place ?? "") cannot be read")
        case .titleIsCut: String(localized: "The title is too long")
        case .captionIsCut: String(localized: "A caption is too long")
        case .noteIsCut: String(localized: "A note is too long")
        case .textIsCut: String(localized: "The text is cut off")
        case .coverTextIsCut: String(localized: "The cover text is too long")
        case .softPhoto, .softCover: String(localized: "This photo will not be sharp")
        case .cutFace, .cutCoverFace: String(localized: "A face is cut off")
        case .onFold(_, _, let isFace): isFace ? String(localized: "A face lies in the fold") : String(localized: "The main thing lies in the fold")
        case .emptyPage: String(localized: "This page is empty")
        case .coverWithoutPhoto: String(localized: "The cover has no photo")
        }
    }
    func detail(at format: PrintFormat) -> String {
        let product = format.product
        return switch kind {
        case .tooFewPages: String(localized: "Make pages for more photos, or put fewer photos on a page")
        case .tooManyPages: String(localized: "Take pages out, or choose another size or printer")
        case .wrongStep(let missing): String(localized: "Or take out \(product.step - missing): \(product.printer) books go in steps of \(product.step) pages")
        case .sizesNeeded: product.page != nil ? String(localized: "Use the app’s sizes, or type them in") : product.shape == .square ? String(localized: "Fill in the five numbers above") : String(localized: "Fill in the six numbers above")
        case .manyPagesHere(let most): String(localized: "\(product.printer) may print at most \(most) pages here")
        case .missingPhotos: String(localized: "Do they come from another place?")
        case .smallText(let points, let least):
            if let pages, pages > 1 { withPages(String(localized: "\(points.formatted()) pt, \(product.printer) advises \(least.formatted())")) }
            else { String(localized: "\(place ?? ""), page \(page ?? 0): \(points.formatted()) pt, \(product.printer) advises \(least.formatted())") }
        case .faintText: withPages(String(localized: "\(place ?? ""), page \(page ?? 0)"))
        case .unreadable(.cover): String(localized: "Its file is damaged, a plain one would be printed")
        case .unreadable: String(localized: "Its file is damaged, it would be missing")
        case .coverTextIsCut(let side), .faintCoverText(let side), .softCover(let side), .cutCoverFace(let side), .missingCover(let side): side == .front ? String(localized: "Front of the cover") : side == .spine ? String(localized: "Spine") : String(localized: "Back of the cover")
        case .coverWithoutPhoto, .faceUnderTitle: String(localized: "Front of the cover")
        default: String(localized: "\(place ?? ""), page \(page ?? 0)")
        }
    }
    /// It is about the whole book, so there is no place to go to.
    fileprivate var isLong: Bool { switch kind { case .tooFewPages, .tooManyPages, .wrongStep, .manyPagesHere: true; default: false } }
    /// When it is on several pages, on how many.
    private func withPages(_ detail: String) -> String { if let pages, pages > 1 { "\(detail) · \(String(localized: "\(pages) pages"))" } else { detail } }
    fileprivate var icon: String {
        switch kind {
        case .tooFewPages, .tooManyPages, .wrongStep, .manyPagesHere: "book.pages"
        case .sizesNeeded: "ruler"
        case .unreadable: "exclamationmark.triangle"
        case .titleIsCut, .textIsCut, .captionIsCut, .noteIsCut, .coverTextIsCut: "text.badge.xmark"
        case .missingPhoto, .missingCover, .missingPhotos: "questionmark.square.dashed"
        case .faintText, .faintCoverText: "textformat"
        case .wordsWait: "text.badge.minus"
        case .smallText: "textformat.size.smaller"
        case .emptyPage: "doc"
        case .softPhoto, .softCover, .coverWithoutPhoto: "photo"
        case .cutFace, .cutCoverFace, .faceUnderTitle: "person.crop.rectangle"
        case .onFold: "rectangle.split.2x1"
        }
    }
}

extension PrintFix {
    var name: String {
        switch self {
        case .addPages(let count): String(localized: "Add \(count) Empty Pages")
        case .makeSmaller: String(localized: "Make Smaller")
        case .takeOff: String(localized: "Take Off")
        case .shorten: String(localized: "Cut the End Off")
        case .removePage: String(localized: "Remove Page")
        case .useFirstPhoto: String(localized: "Use First Photo")
        case .showFace: String(localized: "Show Whole Face")
        case .moveOffFold: String(localized: "Move off the Fold")
        case .framePhoto: String(localized: "Frame the Photo")
        case .makeLarger: String(localized: "Make Larger")
        case .automaticColour: String(localized: "Automatic Colour")
        }
    }
    /// What it does to the book, where its name does not say it all.
    fileprivate var help: String { self == .shorten ? String(localized: "Keeps what fits and deletes the rest. Undo brings it back.") : name }
}

// MARK: The counter

/// How many pages there are, and whether the book can be printed; a click shows what is wrong.
struct PrintCheckButton: View {
    let model: BookModel, stage: Stage

    var body: some View {
        let desk = stage.desk, pages = model.year.pages.count, least = desk.format.ownPages.lowerBound
        let must = desk.mustFix.filter { if case .tooFewPages = $0.kind { false } else { true } }.count, look = desk.worthALook.count
        if pages > 0 || !model.year.unreadable.isEmpty {
            Button { desk.toggle() } label: {
                HStack(spacing: 7) {
                    // A book that is still growing is no reason for red.
                    if pages < least { Ring(part: Double(pages) / Double(least)).frame(width: ui(13), height: ui(13)) }
                    Text(pages < least ? "\(pages) of \(least) pages" : "\(pages) pages").contentTransition(.numericText(value: Double(pages)))
                    // All that is in the list, or the number would go up when the last red one is solved.
                    if must + look > 0 { sign(must > 0 ? .mustFix : .worthALook, must + look) }
                    else if pages >= least { Image(systemName: "checkmark").font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary) }
                }
                .monospacedDigit().font(.ui(size: 13, weight: .medium)).padding(.horizontal, ui(14)).frame(height: ui(TopBar.height)).contentShape(.capsule)
            }
            .buttonStyle(.plain).pointed(Capsule()).glassEffect(.regular.interactive(), in: .capsule).fixedSize()
            .accessibilityElement().accessibilityLabel("\(pages) pages").accessibilityAddTraits(.isButton).accessibilityAction { desk.toggle() }
            .accessibilityValue(desk.problems.isEmpty ? "Ready to print" : "\(desk.mustFix.count) to fix, \(look) worth a look")
            .help("Check for Printing")
        }
    }
    private func sign(_ kind: Sign.Kind, _ count: Int) -> some View {
        HStack(spacing: 4) { Sign(kind: kind); Text("\(count)").foregroundStyle(.secondary) }
    }
}

/// Colours of its own: glass turns the system's into plain ink.
struct Sign: View {
    enum Kind { case mustFix, worthALook, fine }
    static let red = Color(red: 0.93, green: 0.23, blue: 0.2)
    let kind: Kind; var size = 14.0
    var body: some View {
        ZStack {
            Circle().fill(kind == .mustFix ? Self.red : kind == .fine ? Color(red: 0.2, green: 0.72, blue: 0.35) : Color(red: 0.97, green: 0.58, blue: 0.1)).padding(kind == .worthALook ? size * 0.23 : 0)
            if kind != .worthALook { Image(systemName: kind == .fine ? "checkmark" : "exclamationmark").font(.ui(size: size * 0.55, weight: .bold)).foregroundStyle(.white) }
        }
        .frame(width: ui(size), height: ui(size)).accessibilityHidden(true)
    }
}

/// Flat, because it lies on glass itself.
struct PanelButton: ButtonStyle {
    let isProminent: Bool; var height = 34.0
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.ui(size: 13, weight: .semibold)).foregroundStyle(isProminent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, ui(13)).frame(height: ui(height))
            .background { Capsule().fill(isProminent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(scheme == .dark ? 0.2 : 0.09))) }  // dark glass leaves little of a faint ground
            .overlay { Capsule().fill(.black.opacity(configuration.isPressed ? 0.12 : 0)) }.pointed(Capsule())
            .opacity(isEnabled ? 1 : 0.4).contentShape(.capsule)
    }
}

/// The way to the printer. While the files are written it shows how far they are.
struct PrintButton: View {
    let model: BookModel, stage: Stage

    var body: some View {
        if let part = model.exporting {
            Button { model.cancelExport() } label: {
                HStack(spacing: 8) { Ring(part: part).frame(width: 15, height: 15); Text("Cancel") }
                    .font(.ui(size: 13, weight: .medium)).padding(.horizontal, ui(14)).frame(height: ui(TopBar.height)).contentShape(.capsule)
            }
            .buttonStyle(.plain).pointed(Capsule()).glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel("Stop saving").help(model.photoFolder == nil ? "Stop saving. Large photos may first have to come from iCloud." : "Stop Saving")
        } else {
            GlassButton("Print", "printer", hint: model.fills.isEmpty ? Text("Save for Printing") : TopBar.later) { stage.desk.save() }.disabled(!model.canExport)
        }
    }
}

// MARK: The panel

/// The list of problems, or what to do with the files, under the counter.
struct PrintPanel: View {
    let model: BookModel, stage: Stage
    @FocusState private var hasKeys: Bool

    var body: some View {
        let desk = stage.desk
        GeometryReader { window in
            if let panel = desk.door.shown {
                Group {
                    switch panel {
                    case .problems: problems(desk, room: window.size.height - ui(312) - Self.printer)
                    case .sizes: sizes(desk, room: window.size.height - max(58, ui(TopBar.height) + 18) - (ui(46) + 34))  // the bar with the four views is below
                    case .ordering: ordering(desk)
                    case .saved: saved(desk)
                    case .proof: proof(desk)
                    }
                }
                .frame(width: ui(320))
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
                .focusable().focusEffectDisabled().focused($hasKeys)
                .onKeyPress(.upArrow) { if panel != .problems { return .ignored }; desk.select(-1); return .handled }
                .onKeyPress(.downArrow) { if panel != .problems { return .ignored }; desk.select(1); return .handled }
                .onKeyPress(.return) {
                    guard panel == .problems, let problem = desk.problems.first(where: { $0.id == desk.selected }) else { return .ignored }
                    desk.show(problem); return .handled
                }
                .onExitCommand { desk.close() }
                .through(desk.door).onAppear { hasKeys = true }
                .onDisappear { stage.takeKeysBack() }
                .onChange(of: stage.shop.isOpen) { if !stage.shop.isOpen { hasKeys = true } }
                .accessibilityElement(children: .contain).accessibilityLabel("Check for Printing")
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 18).padding(.top, max(58, ui(TopBar.height) + 18))
                .id(desk.door.openings).transition(stage.reduceMotion ? .opacity : .scale(scale: 0.94, anchor: UnitPoint(x: 0.9, y: 0.08)).combined(with: .opacity))
            }
        }
    }

    /// What is about the whole book says in two lines what to do, and where one click helps it has a button.
    static func height(of problem: PrintProblem, hasButton: Bool) -> Double { ui((problem.isLong ? 66 : 50) + (hasButton ? 38 : 0)) }
    /// A list that is higher than its room ends in the middle of a row, so that everybody sees that it goes on. `isRow` is false for a heading.
    static func cut(_ parts: [(height: Double, isRow: Bool)], room: Double) -> Double {
        let all = parts.reduce(0) { $0 + $1.height }
        if all <= room + 8 { return all }  // so much is always free under the panel, and better than half a row with nothing behind it
        var top = 0.0, best = room
        for part in parts {
            if part.isRow {
                if room > top + 0.3 * part.height, room < top + 0.75 * part.height { return room }
                if top + 0.75 * part.height <= room { best = top + 0.75 * part.height }
            }
            top += part.height
        }
        return best
    }
    /// How high the list is, and whether it is tight: in the smallest window the remarks about the book and the way to the order would push the panel over the bar
    /// with the four views, so there they are part of the list. They come after the problems, which are what the panel is for.
    static func list(_ parts: [(height: Double, isRow: Bool)], remarks: [Double], order: Double, room: Double) -> (isTight: Bool, height: Double) {
        let all: Double = parts.reduce(0) { $0 + $1.height }, left: Double = room - remarks.reduce(0, +) - order
        let isTight = !parts.isEmpty && left < min(ui(150), all)
        if !isTight { return (false, cut(parts, room: max(left, 96))) }
        var whole = parts
        for remark in remarks where remark > 0 { whole.append((remark, true)) }
        if order > 0 { whole.append((order, false)) }
        return (true, cut(whole, room: max(room, 96)))
    }
    static var row: Double { ui(50) }
    static var heading: Double { ui(30) }
    static var printer: Double { ui(48) + ShapePicker.height + 8 }

    private func problems(_ desk: PrintDesk, room: Double) -> some View {
        let must = desk.mustFix, look = desk.worthALook, pages = model.year.pages.count, product = desk.product, range = desk.format.ownPages
        // The spine is another one for other pages, so their number has to be right first.
        let asks = desk.format.isTyped && !desk.problems.contains { switch $0.kind { case .tooFewPages, .tooManyPages, .wrongStep: true; default: false } }
        let least = range.lowerBound, most = range.upperBound, step = product.step
        let counts: LocalizedStringKey = step > 2 ? "For \(product.printer): \(least), \(least + step), \(least + 2 * step) … to \(most) pages" : "For \(product.printer): \(least) to \(most) pages"
        // One line more when the printer is still open.
        let open = desk.lacksPrinter ? ui(36) : 0
        // Months or chapters whose photos nobody has made pages of.
        let bare = model.empty.count, bareHeight = bare > 0 ? ui(38) : 0
        let order = must.isEmpty && desk.canOrder ? ui(30) : 0
        var parts: [(height: Double, isRow: Bool)] = asks ? SizesForm.parts(product) : []
        for group in [must, look] where !group.isEmpty {
            parts.append((Self.heading, false))
            for problem in group { parts.append((Self.height(of: problem, hasButton: button(for: problem, desk) != nil), true)) }
        }
        if desk.accepted > 0 { parts.append((ui(34), false)) }
        // With the form the room counts as if the way to the order were there already: it comes with the last field, and the fields may not move while someone types.
        let (isTight, list) = Self.list(parts, remarks: [bareHeight, open], order: asks && desk.canOrder ? ui(30) : order, room: room)
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                if desk.problems.isEmpty { Sign(kind: .fine, size: 28) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(desk.problems.isEmpty ? "Ready to Print" : "\(pages) Pages").font(.ui(size: 15, weight: .semibold))
                    Text(desk.problems.isEmpty ? "\(pages) pages" : counts).font(.ui(size: 12)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                CloseButton { desk.close() }
            }
            .monospacedDigit().padding(.leading, 18).padding(.trailing, 12).padding(.top, 14).padding(.bottom, 8)
            if bare > 0, !isTight { bareLine(bare, height: bareHeight).padding(.horizontal, 18) }
            VStack(spacing: 8) {
                ShapePicker(chosen: product.shape, choose: desk.choose, remakes: pages > 0).disabled(!desk.canReshape)
                PrintWith(product: desk.lacksPrinter ? nil : product, isTyped: desk.format.isTyped) { desk.toggleSizes() }.disabled(!desk.canChoose)
            }
            .padding(.horizontal, 14).frame(height: Self.printer, alignment: .top)
            if desk.lacksPrinter, !isTight { openLine(height: open).padding(.horizontal, 18) }
            if !parts.isEmpty {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if asks { SizesForm(desk: desk, sizes: model.year.cover.format.sizes, pages: pages).id("\(product.id) \(pages)").padding(.horizontal, 10).padding(.bottom, 8) }
                            LazyVStack(alignment: .leading, spacing: 0) { section("Must Fix", must, desk); section("Worth a Look", look, desk) }
                            if desk.accepted > 0 {
                                HStack(spacing: 6) {
                                    Text("Marked as fine: \(desk.accepted)").foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Show Again") { desk.showAccepted() }.buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(.tint)
                                }
                                .font(.ui(size: 12)).padding(.horizontal, 10).frame(height: ui(34))
                            }
                            if bare > 0, isTight { bareLine(bare, height: bareHeight).padding(.horizontal, 10) }
                            if desk.lacksPrinter, isTight { openLine(height: open).padding(.horizontal, 10) }
                            if order > 0, isTight { orderLink(desk, height: order) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize).scrollEdgeEffectStyle(.soft, for: .all).scrollIndicatorsFlash(onAppear: true)
                    .frame(height: list)
                    .onChange(of: desk.selected) { if let id = desk.selected { reader.scrollTo(id) } }
                }
                .padding(.horizontal, 8)
            }
            Button { desk.save(anyway: true) } label: { Text(must.isEmpty ? "Save for Printing…" : "Save for Printing Anyway…").frame(maxWidth: .infinity) }
                .buttonStyle(PanelButton(isProminent: must.isEmpty)).disabled(!desk.canSave)
                .padding(.horizontal, 14).padding(.top, 10)
            Button { desk.saveProof() } label: { Text("Save a Proof…").frame(maxWidth: .infinity) }
                .buttonStyle(PanelButton(isProminent: false)).disabled(!desk.canSaveProof)
                .help("One small PDF of the whole book, to look at on a screen and to send. It is not for printing.")
                .padding(.horizontal, 14).padding(.top, 8)
            Text("To look at on a screen, not for printing").font(.ui(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).padding(.horizontal, 14).padding(.top, 6).padding(.bottom, order > 0 && !isTight ? 4 : 12)
            if order > 0, !isTight { orderLink(desk, height: order).padding(.horizontal, 14) }
        }
    }
    /// How many months or chapters will be missing in the printed book.
    static func missing(_ count: Int, ofOwnBook isOwn: Bool) -> String {
        isOwn ? String(localized: "\(count) chapters have no pages and will not be printed") : String(localized: "\(count) months have no pages and will not be printed")
    }
    private func bareLine(_ count: Int, height: Double) -> some View {
        let words = Self.missing(count, ofOwnBook: model.year.own != nil)
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: "calendar.badge.exclamationmark").font(.ui(size: 11, weight: .medium)).foregroundStyle(.secondary)
            Text(words).font(.ui(size: 12)).lineLimit(2).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading).frame(height: height, alignment: .top)
        .accessibilityElement(children: .ignore).accessibilityLabel(words)
    }
    private func openLine(height: Double) -> some View {
        Text("Until you choose a printer, the pages are counted and the files made the way Saal needs them.").font(.ui(size: 11)).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading).frame(height: height, alignment: .top)
    }
    private func orderLink(_ desk: PrintDesk, height: Double) -> some View {
        let printer = desk.product.printer
        return Button { desk.showOrdering() } label: {
            Text("How to Order at \(printer)…").font(.ui(size: 12, weight: .semibold)).lineLimit(1).frame(maxWidth: .infinity).frame(height: height - 8).contentShape(.rect)
        }
        .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 10)).foregroundStyle(.tint).help("What to choose at \(printer), and the page to upload both files to").padding(.bottom, 8)
    }

    /// Another size, or another printer. A book without pages has nothing to check yet, so there the panel is only this.
    private func sizes(_ desk: PrintDesk, room: Double) -> some View {
        let isEmpty = model.year.pages.isEmpty, chosen = desk.lacksPrinter ? nil : desk.product
        let wait: ((PrintProduct.Shape) -> Void)? = isEmpty ? { desk.choose(PrintProduct.saal28.other($0) ?? .saal28, forNow: true) } : nil
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                if !isEmpty {
                    Button { desk.showProblems() } label: { Image(systemName: "chevron.left").font(.ui(size: 13, weight: .semibold)).frame(width: ui(28), height: ui(28)).contentShape(.rect) }
                        .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 8)).accessibilityLabel("Back").help("Back")
                }
                Text("Size and Printer").font(.ui(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                CloseButton { desk.close() }
            }
            .padding(.leading, isEmpty ? 18 : 10).padding(.trailing, 12)
            SizeChooser(chosen: chosen, later: chosen == nil ? desk.product.shape : nil, isCalm: stage.reduceMotion,
                        most: max(room - ui(58), 160), pages: model.year.pages.count, choose: { desk.pick($0) }, wait: wait)
                .disabled(!desk.canReshape).padding(.horizontal, 10)
        }
        .padding(.top, 12).padding(.bottom, 10)
    }

    /// What helps without going anywhere, for what is about the whole book.
    private func button(for problem: PrintProblem, _ desk: PrintDesk) -> PrintRow.Extra? {
        guard problem.isLong else { return nil }
        if let fix = model.year.fixing(problem)?.fix { return desk.canMend ? PrintRow.Extra(name: fix.name) { desk.mend(problem) } : nil }
        return desk.canAccept(problem) ? PrintRow.Extra(name: String(localized: "It’s Fine")) { desk.accept(problem) } : nil
    }

    @ViewBuilder private func section(_ name: LocalizedStringKey, _ problems: [PrintProblem], _ desk: PrintDesk) -> some View {
        if !problems.isEmpty {
            Text(name).font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 10).frame(height: Self.heading, alignment: .center).accessibilityAddTraits(.isHeader)
            ForEach(problems) { problem in
                PrintRow(problem: problem, detail: problem.detail(at: desk.format), library: model.library, isSelected: desk.selected == problem.id, button: button(for: problem, desk)) { desk.show(problem) }
                    .frame(height: Self.height(of: problem, hasButton: button(for: problem, desk) != nil)).id(problem.id)
            }
        }
    }

    private func saved(_ desk: PrintDesk) -> some View {
        // What the files are made for, also when another size was chosen since.
        let book = model.written ?? model.year, isRefused = !book.cover.format.takes(pages: book.pages.count)
        return VStack(alignment: .leading, spacing: 0) {
            ready("Two Files Are Ready", model.saved.first?.deletingLastPathComponent(), desk, model.isWrittenOld ? .worthALook : isRefused ? .mustFix : .fine)
            if model.isWrittenOld { changed(hasSign: false) { desk.save() } } else if isRefused { refused(book.cover.format.product, desk) }
            // What to know for the upload waits until the files are saved again. So the panel, which stays open beside the work, grows no longer.
            ordering(book, desk, hasNotes: !model.isWrittenOld, isProminent: !model.isWrittenOld && !isRefused)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 18).padding([.trailing, .vertical], 14)
    }
    /// The same words without the files: ordering takes a while in the browser, and somebody may only want to look what a book costs.
    private func ordering(_ desk: PrintDesk) -> some View {
        let state = OrderState(model)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button { desk.showProblems() } label: { Image(systemName: "chevron.left").font(.ui(size: 13, weight: .semibold)).frame(width: ui(28), height: ui(28)).contentShape(.rect) }
                    .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 8)).accessibilityLabel("Back").help("Back")
                Text("How to Order").font(.ui(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                CloseButton { desk.close() }
            }
            .padding(.leading, -8)
            if state.isOld { changed(state.savesAgain ? { desk.save() } : nil) }
            if state.isRefused { refused(model.year.cover.format.product, desk) }
            ordering(model.year, desk, hasNotes: true, hasFiles: state.hasFiles, isProminent: state.isReady)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 18).padding(.trailing, 14).padding(.top, 12).padding(.bottom, 14)
    }
    /// The number to choose there. A book of single pages has an empty one at each end in the file.
    static func count(_ product: PrintProduct, pages: Int) -> String {
        let empty = product.emptyPages
        return empty > 0 ? String(localized: "Number of pages: \(pages + empty) (your \(pages) and an empty one at each end)") : String(localized: "Number of pages: \(pages)")
    }
    /// What to choose at the printer for this book, how many pages it has there, and the ways on. A number of pages nobody prints cannot be chosen there,
    /// and files that are older than the book are not to be uploaded: neither is asked for.
    @ViewBuilder private func ordering(_ book: YearBook, _ desk: PrintDesk, hasNotes: Bool, hasFiles: Bool = true, isProminent: Bool) -> some View {
        let format = book.cover.format, product = format.product, pages = book.pages.count, region = Locale.current.region?.identifier
        Text("Choose at \(product.printer)").font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 16)
        Text(format.choice).font(.ui(size: 13, weight: .medium)).padding(.top, 3).textSelection(.enabled)
        if format.takes(pages: pages) { Text(Self.count(product, pages: pages)).font(.ui(size: 13, weight: .medium)).monospacedDigit().padding(.top, 5).textSelection(.enabled) }
        if hasNotes { Text(product.notes(in: region)).font(.ui(size: 12)).foregroundStyle(.secondary).padding(.top, 5) }
        if !model.isWrittenOld {
            Text("Upload both files there and look at them in \(product.printer)’s preview before you order.").font(.ui(size: 12)).foregroundStyle(.secondary).padding(.top, 5)
        }
        HStack(spacing: 8) {
            if hasFiles, !model.saved.isEmpty, model.written?.year == book.year { Button { desk.show(model.saved) } label: { Text("Show Files").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: false)) }
            Button { desk.open(product.shop(in: region).upload) } label: { Text("Open \(product.printer)’s Page").fixedSize().frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: isProminent)).help("The page to upload both files to")
        }
        .lineLimit(1).fixedSize(horizontal: false, vertical: true).padding(.top, 16)
    }
    /// Saved anyway, with a number of pages nobody prints.
    private func refused(_ product: PrintProduct, _ desk: PrintDesk) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(product.printer) has no book with this number of pages and will not print it.").font(.ui(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            Button { desk.showProblems() } label: { Text("See What to Do").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: true, height: 28))
        }
        .padding(.top, 14)
    }
    private func proof(_ desk: PrintDesk) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ready("The Proof Is Ready", model.proof, desk)
            if model.isWrittenOld { changed { desk.saveProof() } }
            Text("Send it to your family and let them leaf through it before you order. It is only for the screen, not for printing.").font(.ui(size: 12)).foregroundStyle(.secondary).padding(.top, 12)
            HStack(spacing: 8) {
                Button { desk.show([model.proof].compactMap { $0 }) } label: { Text("Show File").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: false))
                if let proof = model.proof { ShareLink(item: proof) { Text("Send…").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: !model.isWrittenOld)) }
            }
            .lineLimit(1).padding(.top, 16)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 18).padding([.trailing, .vertical], 14)
    }
    /// The files are not the book any more: that has to be seen before they are uploaded, so saving again is the next step then.
    /// Without `save` where something else has to be done first.
    /// Without its sign where the heading right above already has the same.
    private func changed(hasSign: Bool = true, _ save: (() -> Void)?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if hasSign { Sign(kind: .worthALook) }
                Text("You have changed the book since. What was saved does not have these changes.").font(.ui(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            }
            if let save { Button(action: save) { Text("Save Again…").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: true, height: 28)) }
        }
        .padding(.top, 14)
    }
    /// What was saved, and the name it has there.
    private func ready(_ title: LocalizedStringKey, _ place: URL?, _ desk: PrintDesk, _ sign: Sign.Kind = .fine) -> some View {
        HStack(spacing: 10) {
            Sign(kind: sign, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.ui(size: 15, weight: .semibold))
                Text(place?.lastPathComponent ?? "").font(.ui(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            CloseButton { desk.close() }
        }
    }
}

/// How far the book is for "How to Order", which can be read at any time: before anything was saved, and long after.
struct OrderState {
    /// The printer has no book with this number of pages.
    let isRefused: Bool
    /// There are files, and the book was changed since.
    let isOld: Bool
    @MainActor init(_ model: BookModel) {
        isRefused = !model.year.cover.format.takes(pages: model.year.pages.count)
        isOld = model.isWrittenOld
    }
    /// With a wrong number of pages, saving would only lead to the list of what to do.
    var savesAgain: Bool { isOld && !isRefused }
    var hasFiles: Bool { !isOld }
    /// Nothing comes before the printer's page.
    var isReady: Bool { !isOld && !isRefused }
}

/// What the printer's own template shows, for a product whose sizes nobody publishes and for books from before the app knew them. It is kept as soon as all of
/// it can be right.
private struct SizesForm: View {
    static func height(_ product: PrintProduct) -> Double { ui((product.shape == .square ? 266 : 297) + (product.page == nil ? 0 : 88)) }
    /// The same for `PrintPanel.cut`: a list that is too long ends inside a field, not between two of them.
    static func parts(_ product: PrintProduct) -> [(height: Double, isRow: Bool)] {
        let count = product.shape == .square ? 5 : 6, field: Double = ui(26), hasButton = product.page != nil
        let head: Double = ui(22) + 5 + (hasButton ? ui(28 + 45) + 10 : 0), foot: Double = ui(58)
        let rest: Double = height(product) - head - Double(count) * (field + 5) - foot, above: Double = max((rest - 8) / 2, 0)  // it lies in the middle of its height
        var parts: [(height: Double, isRow: Bool)] = [(above + head, false)]
        for _ in 0..<count { parts.append((field, true)); parts.append((5, false)) }
        parts.append((foot + rest - above, false))
        return parts
    }
    private static let fields = [String(localized: "Page width"), String(localized: "Cover width"), String(localized: "Cover height"), String(localized: "Cover bleed"), String(localized: "Spine width"), String(localized: "Page height")]
    /// In the order of `fields`, as they are shown: a square page has no height of its own.
    private var shown: [Int] { desk.product.shape == .square ? [0, 1, 2, 3, 4] : [0, 5, 1, 2, 3, 4] }
    let desk: PrintDesk, sizes: TemplateSizes?, pages: Int
    @State private var texts: [String]

    /// With other pages than last time the spine is another one, and the cover's width with it.
    init(desk: PrintDesk, sizes: TemplateSizes?, pages: Int) {
        self.desk = desk; self.sizes = sizes; self.pages = pages
        _texts = State(initialValue: Self.texts(sizes, pages))
    }
    private static func texts(_ sizes: TemplateSizes?, _ pages: Int) -> [String] {
        guard let sizes else { return Array(repeating: "", count: fields.count) }
        let isSame = sizes.pages == pages
        func text(_ mm: Double) -> String { mm.formatted(.number.grouping(.never).precision(.fractionLength(0...2))) }
        return [text(sizes.side), isSame ? text(sizes.coverWidth) : "", text(sizes.coverHeight), text(sizes.coverBleed), isSame ? text(sizes.spine) : "", sizes.height.map(text) ?? ""]
    }
    private var typed: TemplateSizes? {
        let mm = texts.map { Double($0.trimmingCharacters(in: .whitespaces).replacing(",", with: ".")) }
        guard let side = mm[0], let width = mm[1], let height = mm[2], let bleed = mm[3], let spine = mm[4], desk.product.shape == .square || mm[5] != nil else { return nil }
        return TemplateSizes(pages: pages, side: side, height: desk.product.shape == .square ? nil : mm[5], coverWidth: width, coverHeight: height, spine: spine, coverBleed: bleed)
    }

    var body: some View {
        let isWrong = typed.map { !desk.product.takes($0) } ?? false, printer = desk.product.printer
        VStack(alignment: .leading, spacing: 5) {
            // One click for nearly everybody, so it comes before the six fields. Once they are filled in it is only another way.
            if desk.product.page != nil {
                Button { desk.choose(desk.product) } label: { Text("Use the Sizes the App Knows").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: desk.format.lacksSizes(pages: pages), height: 28)).disabled(!desk.canReshape)
                Text("The app knows \(printer)’s sizes for standard paper by now. Your pages follow them, and nothing has to be typed.")
                    .font(.ui(size: 11)).foregroundStyle(.secondary).minimumScaleFactor(0.85).frame(maxWidth: .infinity, alignment: .leading).frame(height: ui(45), alignment: .topLeading)
            }
            HStack {
                Text(desk.product.page == nil ? "From \(printer)’s Template" : "Or from Your Own Template").font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                Spacer()
                if let page = desk.shop.template {
                    Button("Get It") { desk.open(page) }.buttonStyle(.plain).font(.ui(size: 11, weight: .semibold)).foregroundStyle(.tint).help("Opens \(printer)’s page about its Template Generator")
                }
            }
            .frame(height: ui(22))
            ForEach(shown, id: \.self) { i in
                let name = Self.fields[i]
                HStack(spacing: 6) {
                    Text(name)
                    Spacer()
                    TextField("", text: $texts[i]).textFieldStyle(.plain).multilineTextAlignment(.trailing).monospacedDigit().accessibilityLabel("\(name) in millimetres")
                        .padding(.horizontal, 8).frame(width: ui(74), height: ui(26)).background { Ground(RoundedRectangle(cornerRadius: 8), 0.07) }
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.25)) }
                    Text("mm").foregroundStyle(.secondary)
                }
                .font(.ui(size: 13))
            }
            Text(isWrong ? "These do not fit a book of \(desk.product.name.withTimes). All in mm, and without bleed?"
                         : "Choose \(pages + desk.product.emptyPages) pages in \(printer)’s Template Generator: yours and an empty one at each end. InDesign shows the sizes under Document Setup; measure the spine on the cover.")
                .font(.ui(size: 11)).foregroundStyle(isWrong ? AnyShapeStyle(Sign.red) : AnyShapeStyle(.secondary)).fixedSize(horizontal: false, vertical: true)
                .frame(height: ui(58), alignment: .topLeading)
        }
        .frame(height: Self.height(desk.product) - 8)
        .onChange(of: texts) { if typed != sizes { desk.setSizes(typed) } }
        .onChange(of: sizes) { if let sizes, sizes.pages != 0, sizes != typed { texts = Self.texts(sizes, pages) } }  // undone
    }
}

/// Three little pages to click: square, landscape, portrait.
struct ShapePicker: View {
    static var height: Double { ui(56) }
    let chosen: PrintProduct.Shape?, choose: (PrintProduct.Shape) -> Void
    /// There are pages, which another shape changes.
    var remakes = false

    var body: some View {
        HStack(spacing: 2) { ForEach(PrintProduct.Shape.allCases, id: \.self) { button($0) } }
            .padding(3).background { RoundedRectangle(cornerRadius: 15).fill(.primary.opacity(0.05)) }
            .frame(height: Self.height).accessibilityElement(children: .contain).accessibilityLabel("Shape of the Pages")
    }
    private func button(_ shape: PrintProduct.Shape) -> some View {
        let isOn = shape == chosen, size = shape.small
        return Button { choose(shape) } label: {
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 2).fill(.primary.opacity(isOn ? 0.14 : 0.05)).strokeBorder(.primary.opacity(isOn ? 0.85 : 0.4), lineWidth: 1.5)
                    .frame(width: size.width, height: size.height).frame(height: 24)
                Text(shape.name).font(.ui(size: 11, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? .primary : .secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
            .background { if isOn { Ground(RoundedRectangle(cornerRadius: 12), 0.09, dark: 0.2) } }
        }
        .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 12), unless: isOn).help(remakes && !isOn ? String(localized: "All pages are laid out anew in this shape. Undo brings them back.") : shape.hint).accessibilityLabel(shape.name).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension PrintProduct.Shape {
    var name: String {
        switch self { case .square: String(localized: "Square"); case .landscape: String(localized: "Landscape"); case .portrait: String(localized: "Portrait") }
    }
    fileprivate var hint: String {
        switch self {
        case .square: String(localized: "Pages as wide as they are high")
        case .landscape: String(localized: "Pages wider than high")
        case .portrait: String(localized: "Pages higher than wide")
        }
    }
    fileprivate var small: CGSize {
        switch self { case .square: CGSize(width: 20, height: 20); case .landscape: CGSize(width: 27, height: 18); case .portrait: CGSize(width: 18, height: 24) }
    }
}

struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "xmark").font(.ui(size: 11, weight: .bold)).foregroundStyle(.secondary).frame(width: ui(28), height: ui(28)).contentShape(.circle) }
            .buttonStyle(.plain).pointed(Circle()).accessibilityLabel("Close").help("Close")
    }
}

private struct PrintRow: View {
    struct Extra { let name: String, action: () -> Void }
    let problem: PrintProblem, detail: String, library: PhotoLibrary, isSelected: Bool, button: Extra?, action: () -> Void
    @State private var isHovered = false
    @State private var picture: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row
            if let button {
                Button(button.name, action: button.action).buttonStyle(PanelButton(isProminent: false, height: 28)).lineLimit(1).padding(.leading, 10 + ui(36) + 11).frame(height: ui(38), alignment: .top)
            }
        }
    }
    private var row: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Group {
                    if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFill() }
                    else { Image(systemName: problem.icon).font(.ui(size: 15, weight: .medium)).foregroundStyle(problem.isMustFix ? Sign.red : .secondary).frame(maxWidth: .infinity, maxHeight: .infinity).background(.primary.opacity(0.06)) }
                }
                .frame(width: ui(36), height: ui(36)).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(problem.title).font(.ui(size: 13, weight: .medium))
                    Text(detail).font(.ui(size: 12)).foregroundStyle(.secondary).minimumScaleFactor(0.85).lineLimit(problem.isLong ? 2 : 1)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.ui(size: 11, weight: .semibold)).foregroundStyle(.tertiary).opacity(isHovered || isSelected ? 1 : 0)
            }
            .padding(.horizontal, 10).frame(maxHeight: .infinity)
            .background { RoundedRectangle(cornerRadius: 14).fill(.primary.opacity(isSelected ? 0.11 : isHovered ? 0.07 : 0)) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }
        .accessibilityElement(children: .combine).accessibilityLabel("\(problem.title), \(detail)").accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: problem.photo?.id) { if let photo = problem.photo { picture = await library.quick(photo.id, pixels: 120) } }
    }
}

/// At the place itself: what is wrong, the button that solves it, and the way to the next one.
private struct PrintNote: View {
    let problem: PrintProblem, detail: String, fix: PrintFix?, isSolved: Bool, solve: () -> Void, accept: (() -> Void)?, next: (() -> Void)?, close: () -> Void
    private var title: String { isSolved ? String(localized: "Solved") : problem.title }

    var body: some View {
        HStack(spacing: 8) {
            Sign(kind: isSolved ? .fine : problem.isMustFix ? .mustFix : .worthALook)
            Text(title).font(.ui(size: 13, weight: .medium))
            if let fix { Button(fix.name, action: solve).buttonStyle(PanelButton(isProminent: true, height: 28)).help(fix.help).padding(.leading, 4) }
            if let accept { Button("It’s Fine", action: accept).buttonStyle(PanelButton(isProminent: false, height: 28)).help("Leaves it as it is and does not count it any more") }
            if let next { Button("Next", action: next).buttonStyle(PanelButton(isProminent: false, height: 28)).accessibilityLabel("Next Problem").help("Next Problem") }
            small("Close", "xmark", close)
        }
        .padding(.leading, 15).padding(.trailing, 7).frame(height: ui(44))
        .glassEffect(.regular, in: .capsule).fixedSize().padding(3)
        .accessibilityElement(children: .contain).accessibilityLabel("\(title), \(detail)")
    }
    private func small(_ name: LocalizedStringKey, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.ui(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: ui(26), height: ui(30)).contentShape(.rect) }
            .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 8)).accessibilityLabel(name).help(name)
    }
}
