import AppKit
import BookCore
import SwiftUI
import UniformTypeIdentifiers

/// What is wrong with the book before it is printed, and the way to the printer. The list opens from the page counter; a problem that is
/// clicked is looked at in the current view, where a small note offers to solve it.
@MainActor @Observable final class PrintDesk {
    enum Panel { case problems, sizes, saved, proof }
    private(set) var panel: Panel?
    /// What the window shows of it. Only `set` changes the two: one that is opened again waits here until the old one has left the window.
    private(set) var shown: Panel? { didSet { if shown != nil, oldValue == nil { openings += 1 } } }
    /// How often it came into the window. Each time it is a new view.
    private(set) var openings = 0
    /// The opening whose panel is in the window, from the moment it comes until its way out has ended.
    @ObservationIgnored private var inWindow: Int?
    @ObservationIgnored private var coming: Task<Void, Never>?
    private(set) var problems: [PrintProblem] = []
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
                let found = await Task.detached(priority: .utility) { [gone] in
                    // Those of the book first: some came from other albums or months, and are offered nowhere here.
                    let known = current.merging(offered.values.joined().map { ($0.id, $0) }) { a, _ in a }
                    return PrintCheck.problems(in: year, known: known, gone: gone, region: region)
                }.value
                if found != problems { problems = found }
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
    /// One panel at a time: the side bar stands at the same edge, and the bookshelf would lie over this one.
    private func open(_ new: Panel) { stage.tools?.finish(); (stage.tools as? Tools)?.show(nil); stage.shelf.close(); going?.cancel(); note = nil; place(); selected = nil; if new == .problems { checkPhotos() }; set(new, .smooth(duration: 0.22)) }
    func close() { if panel != nil { set(nil, .smooth(duration: 0.18)) } }
    /// SwiftUI now and then leaves out a panel that comes back while the old one is still leaving, also under another id, and it stays out until it is closed and
    /// opened once more. So the new one comes when the old one is gone.
    private func set(_ new: Panel?, _ animation: Animation?) {
        let way = stage.reduceMotion ? nil : animation
        coming?.cancel(); coming = nil
        panel = new
        guard new != nil, shown == nil, inWindow != nil else { return withAnimation(way) { shown = new } }
        coming = Task { [weak self] in
            let end = ContinuousClock.now + .seconds(1)  // better a try than none
            while self?.inWindow != nil, ContinuousClock.now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(15)) }
            guard let self, !Task.isCancelled else { return }
            withAnimation(way) { self.shown = new }
        }
    }
    /// The panel tells of itself. One that leaves late says nothing about the one that came after it.
    func came(_ opening: Int) { inWindow = opening }
    func left(_ opening: Int) { if inWindow == opening { inWindow = nil } }
    /// The files are there. The panel takes the keys, so whoever is in the middle of something hears of it afterwards.
    private func tell(_ new: Panel) {
        guard isThere(new) else { return }
        if !isElsewhere { return open(new) }
        Task { [weak self] in
            while let self, self.isElsewhere, self.isThere(new) { try? await Task.sleep(for: .seconds(0.5)) }
            if let self, self.isThere(new) { self.open(new) }
        }
    }
    private func isThere(_ new: Panel) -> Bool { switch new { case .saved: !model.saved.isEmpty; case .proof: model.proof != nil; case .problems, .sizes: true } }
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
        let fix = model.year.fixing(problem)?.fix
        if fix != nil { set(nil, nil); note = Note(problem: problem, at: places.firstIndex { $0.id == problem.id } ?? 0, fix: fix) }
        (stage.placement as? FlowPlacement)?.openPages(stage)
        stage.fly(to: problem.spread.map { .spread($0) } ?? problem.month.map { .month($0) } ?? .all)
        let side = side(of: problem)
        guard fix != nil || side != nil else { return }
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
        let view = PrintNote(problem: note.problem, detail: note.problem.detail(at: format), fix: isSolved ? nil : note.fix, isSolved: isSolved, solve: { [unowned self] in solve() },
                             next: others ? { [unowned self] in next() } : nil, close: { [unowned self] in _ = back() })
        stage.setPins([Pin(id: "print", anchor: anchor, side: .inside, staysInDrag: true) { _ in AnyView(view) }], for: "print")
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
    private func next() {
        guard let note else { return }
        let all = places, isSolved = !all.contains { $0.id == note.problem.id }
        if !all.isEmpty { show(all[(note.at + (isSolved ? 0 : 1)) % all.count]) }
    }
    /// Return: what the note's first button does. False when there is no note to be seen.
    func press() -> Bool {
        guard hasPin, let note else { return false }
        if problems.contains(where: { $0.id == note.problem.id }) { solve() } else { next() }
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

    /// Asks where to and makes the two files. What must be fixed is shown first, and once that no printer was chosen; from there it is saved anyway.
    func save(anyway: Bool = false) {
        guard model.canExport else { return }
        Task {
            checkPhotos()
            await checking?.value
            if !canSave || !anyway && (!mustFix.isEmpty || lacksPrinter && model.written == nil) { return open(.problems) }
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
        case .smallText: String(localized: "The text gets small")
        case .unreadable(.cover): String(localized: "The cover cannot be read")
        case .unreadable: String(localized: "\(place ?? "") cannot be read")
        case .titleIsCut: String(localized: "The title is too long")
        case .captionIsCut: String(localized: "A caption is too long")
        case .noteIsCut: String(localized: "A note is too long")
        case .textIsCut: String(localized: "The text is cut off")
        case .coverTextIsCut: String(localized: "The cover text is too long")
        case .softPhoto, .softCover: String(localized: "This photo will look soft")
        case .cutFace, .cutCoverFace: String(localized: "A face is cut off")
        case .onFold(_, _, let isFace): isFace ? String(localized: "A face lies in the fold") : String(localized: "The main thing lies in the fold")
        case .emptyPage: String(localized: "This page is empty")
        case .coverWithoutPhoto: String(localized: "The cover has no photo")
        }
    }
    func detail(at format: PrintFormat) -> String {
        let product = format.product
        return switch kind {
        case .tooFewPages: String(localized: "\(product.printer) prints books from \(format.ownPages.lowerBound) pages")
        case .tooManyPages: String(localized: "\(product.printer) prints books up to \(format.ownPages.upperBound) pages")
        case .wrongStep: String(localized: "\(product.printer) books go in steps of \(product.step) pages")
        case .sizesNeeded: product.shape == .square ? String(localized: "Fill in the five numbers above") : String(localized: "Fill in the six numbers above")
        case .manyPagesHere(let most): String(localized: "\(product.printer) may print at most \(most) pages here")
        case .missingPhotos: String(localized: "Do they come from another place?")
        case .smallText(let points, let least): withPages(String(localized: "\(points.formatted()) pt here, \(product.printer) advises \(least.formatted())"))
        case .faintText: withPages(String(localized: "\(place ?? ""), page \(page ?? 0)"))
        case .unreadable(.cover): String(localized: "Its file is damaged, a plain one would be printed")
        case .unreadable: String(localized: "Its file is damaged, it would be missing")
        case .coverTextIsCut(let side), .faintCoverText(let side), .softCover(let side), .cutCoverFace(let side), .missingCover(let side): side == .front ? String(localized: "Front of the cover") : side == .spine ? String(localized: "Spine") : String(localized: "Back of the cover")
        case .coverWithoutPhoto, .faceUnderTitle: String(localized: "Front of the cover")
        default: String(localized: "\(place ?? ""), page \(page ?? 0)")
        }
    }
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
        case .makeSmaller: String(localized: "Make Smaller")
        case .takeOff: String(localized: "Take Off")
        case .shorten: String(localized: "Shorten")
        case .removePage: String(localized: "Remove Page")
        case .useFirstPhoto: String(localized: "Use First Photo")
        case .showFace: String(localized: "Show Whole Face")
        case .moveOffFold: String(localized: "Move off the Fold")
        case .framePhoto: String(localized: "Frame the Photo")
        case .makeLarger: String(localized: "Make Larger")
        case .automaticColour: String(localized: "Automatic Colour")
        }
    }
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
                    if must > 0 { sign(.mustFix, must) }
                    else if look > 0 { sign(.worthALook, look) }
                    else if pages >= least { Image(systemName: "checkmark").font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary) }
                }
                .monospacedDigit().font(.ui(size: 13, weight: .medium)).padding(.horizontal, ui(14)).frame(height: ui(TopBar.height)).contentShape(.capsule)
            }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule).fixedSize()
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
private struct Sign: View {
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
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.ui(size: 13, weight: .semibold)).foregroundStyle(isProminent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, ui(13)).frame(height: ui(height))
            .background { Capsule().fill(isProminent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.09))) }
            .overlay { Capsule().fill(.black.opacity(configuration.isPressed ? 0.12 : 0)) }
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
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel("Stop saving").help(model.photoFolder == nil ? "Stop saving. Large photos may first have to come from iCloud." : "Stop Saving")
        } else {
            GlassButton("Save for Printing", "square.and.arrow.up", word: "Save", hint: model.fills.isEmpty ? nil : TopBar.later) { stage.desk.save() }.disabled(!model.canExport)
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
            if let panel = desk.shown {
                let opening = desk.openings
                Group {
                    switch panel {
                    case .problems: problems(desk, room: window.size.height - ui(312) - Self.printer)
                    case .sizes: sizes(desk, room: window.size.height - max(58, ui(TopBar.height) + 18) - 20)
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
                .onAppear { desk.came(opening); hasKeys = true }
                .onDisappear { desk.left(opening); stage.takeKeysBack() }
                .onChange(of: stage.shop.isOpen) { if !stage.shop.isOpen { hasKeys = true } }
                .accessibilityElement(children: .contain).accessibilityLabel("Check for Printing")
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 18).padding(.top, max(58, ui(TopBar.height) + 18))
                .id(opening).transition(stage.reduceMotion ? .opacity : .scale(scale: 0.94, anchor: UnitPoint(x: 0.9, y: 0.08)).combined(with: .opacity))
            }
        }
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
        let height = Double(must.count + look.count) * Self.row + Double((must.isEmpty ? 0 : 1) + (look.isEmpty ? 0 : 1)) * Self.heading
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
            VStack(spacing: 8) {
                ShapePicker(chosen: product.shape, choose: desk.choose).disabled(!desk.canReshape)
                PrintWith(product: desk.lacksPrinter ? nil : product) { desk.toggleSizes() }.disabled(!desk.canChoose)
            }
            .padding(.horizontal, 14).frame(height: Self.printer, alignment: .top)
            if desk.lacksPrinter {
                Text("Until you choose a printer, the book is counted and saved as for Saal.").font(.ui(size: 11)).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).frame(height: open, alignment: .top)
            }
            if asks || !desk.problems.isEmpty {
                ScrollViewReader { list in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if asks { SizesForm(desk: desk, sizes: model.year.cover.format.sizes, pages: pages).id("\(product.id) \(pages)").padding(.horizontal, 10).padding(.bottom, 8) }
                            LazyVStack(alignment: .leading, spacing: 0) { section("Must Fix", must, desk); section("Worth a Look", look, desk) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize).scrollEdgeEffectStyle(.soft, for: .all)
                    .frame(height: min(height + (asks ? SizesForm.height(product) : 0), max(room - open, 120)))
                    .onChange(of: desk.selected) { if let id = desk.selected { list.scrollTo(id) } }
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
                .frame(maxWidth: .infinity).padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 12)
        }
    }

    /// Another size, or another printer. A book without pages has nothing to check yet, so there the panel is only this.
    private func sizes(_ desk: PrintDesk, room: Double) -> some View {
        let isEmpty = model.year.pages.isEmpty, chosen = desk.lacksPrinter ? nil : desk.product
        let wait: ((PrintProduct.Shape) -> Void)? = isEmpty ? { desk.choose(PrintProduct.saal28.other($0) ?? .saal28, forNow: true) } : nil
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                if !isEmpty {
                    Button { desk.showProblems() } label: { Image(systemName: "chevron.left").font(.ui(size: 13, weight: .semibold)).frame(width: ui(28), height: ui(28)).contentShape(.rect) }
                        .buttonStyle(.plain).accessibilityLabel("Back").help("Back")
                }
                Text("Size and Printer").font(.ui(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                CloseButton { desk.close() }
            }
            .padding(.leading, isEmpty ? 18 : 10).padding(.trailing, 12)
            SizeChooser(chosen: chosen, later: chosen == nil ? desk.product.shape : nil, isCalm: stage.reduceMotion,
                        most: max(room - ui(58), 160), choose: { desk.pick($0) }, wait: wait)
                .disabled(!desk.canReshape).padding(.horizontal, 10)
        }
        .padding(.top, 12).padding(.bottom, 10)
    }

    @ViewBuilder private func section(_ name: LocalizedStringKey, _ problems: [PrintProblem], _ desk: PrintDesk) -> some View {
        if !problems.isEmpty {
            Text(name).font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 10).frame(height: Self.heading, alignment: .center).accessibilityAddTraits(.isHeader)
            ForEach(problems) { problem in
                PrintRow(problem: problem, detail: problem.detail(at: desk.format), library: model.library, isSelected: desk.selected == problem.id) { desk.show(problem) }.frame(height: Self.row).id(problem.id)
            }
        }
    }

    private func saved(_ desk: PrintDesk) -> some View {
        // What the files are made for, also when another size was chosen since.
        let format = (model.written ?? model.year).cover.format, product = format.product
        return VStack(alignment: .leading, spacing: 0) {
            ready("Two Files Are Ready", model.saved.first?.deletingLastPathComponent(), desk)
            if model.isWrittenOld { changed { desk.save() } }
            Text("Choose at \(product.printer)").font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 16)
            Text(format.choice).font(.ui(size: 13, weight: .medium)).padding(.top, 3).textSelection(.enabled)
            // What to know for the upload waits until the files are saved again. So the panel, which stays open beside the work, grows no longer and leaves the side bar free.
            if !model.isWrittenOld {
                Text(product.note).font(.ui(size: 12)).foregroundStyle(.secondary).padding(.top, 5)
                Text("Upload both files there and look at them in \(product.printer)’s preview before you order.").font(.ui(size: 12)).foregroundStyle(.secondary).padding(.top, 5)
            }
            HStack(spacing: 8) {
                Button { desk.show(model.saved) } label: { Text("Show Files").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: false))
                Button { desk.open(product.shop(in: Locale.current.region?.identifier).upload) } label: { Text("Open \(product.printer)’s Page").fixedSize().frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: !model.isWrittenOld)).help("The page to upload both files to")
            }
            .lineLimit(1).fixedSize(horizontal: false, vertical: true).padding(.top, 16)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 18).padding([.trailing, .vertical], 14)
    }
    private func proof(_ desk: PrintDesk) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ready("The Proof Is Ready", model.proof, desk)
            if model.isWrittenOld { changed { desk.saveProof() } }
            Text("Send it to your family and let them leaf through it before you order. It is only for the screen, not for printing.").font(.ui(size: 12)).foregroundStyle(.secondary).padding(.top, 12)
            Button { desk.show([model.proof].compactMap { $0 }) } label: { Text("Show File").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: !model.isWrittenOld)).padding(.top, 16)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 18).padding([.trailing, .vertical], 14)
    }
    /// The files are not the book any more: that has to be seen before they are uploaded, so saving again is the next step then.
    private func changed(_ save: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Sign(kind: .worthALook)
                Text("You have changed the book since. What was saved does not have these changes.").font(.ui(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            }
            Button(action: save) { Text("Save Again…").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: true, height: 28))
        }
        .padding(.top, 14)
    }
    /// What was saved, and the name it has there.
    private func ready(_ title: LocalizedStringKey, _ place: URL?, _ desk: PrintDesk) -> some View {
        HStack(spacing: 10) {
            Sign(kind: .fine, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.ui(size: 15, weight: .semibold))
                Text(place?.lastPathComponent ?? "").font(.ui(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            CloseButton { desk.close() }
        }
    }
}

/// What the printer's own template shows, for a product whose sizes nobody publishes and for books from before the app knew them. It is kept as soon as all of
/// it can be right.
private struct SizesForm: View {
    static func height(_ product: PrintProduct) -> Double { ui((product.shape == .square ? 252 : 283) + (product.page == nil ? 0 : 38)) }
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
            HStack {
                Text("From \(printer)’s Template").font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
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
                    Text("mm").foregroundStyle(.secondary)
                }
                .font(.ui(size: 13))
            }
            Text(isWrong ? "These do not fit a book of \(desk.product.name). All in mm, and without bleed?"
                         : "Choose \(pages + desk.product.emptyPages) pages in \(printer)’s Template Generator. InDesign shows the sizes under Document Setup; measure the spine on the cover.")
                .font(.ui(size: 11)).foregroundStyle(isWrong ? AnyShapeStyle(Sign.red) : AnyShapeStyle(.secondary)).fixedSize(horizontal: false, vertical: true)
                .frame(height: ui(44), alignment: .topLeading)
            if desk.product.page != nil {
                Button { desk.choose(desk.product) } label: { Text("Use the Sizes the App Knows").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: false, height: 28)).disabled(!desk.canReshape)
                    .help("The app knows \(printer)’s sizes for standard paper by now. Your pages follow them, and nothing has to be typed.")
            }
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
            .background { if isOn { Ground(RoundedRectangle(cornerRadius: 12), 0.09) } }
        }
        .buttonStyle(.plain).help(shape.hint).accessibilityLabel(shape.name).accessibilityAddTraits(isOn ? .isSelected : [])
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
            .buttonStyle(.plain).accessibilityLabel("Close").help("Close")
    }
}

private struct PrintRow: View {
    let problem: PrintProblem, detail: String, library: PhotoLibrary, isSelected: Bool, action: () -> Void
    @State private var isHovered = false
    @State private var picture: CGImage?

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Group {
                    if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFill() }
                    else { Image(systemName: problem.icon).font(.ui(size: 15, weight: .medium)).foregroundStyle(problem.isMustFix ? Sign.red : .secondary).frame(maxWidth: .infinity, maxHeight: .infinity).background(.primary.opacity(0.06)) }
                }
                .frame(width: ui(36), height: ui(36)).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(problem.title).font(.ui(size: 13, weight: .medium))
                    Text(detail).font(.ui(size: 12)).foregroundStyle(.secondary).minimumScaleFactor(0.85)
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
        .accessibilityElement(children: .combine).accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: problem.photo?.id) { if let photo = problem.photo { picture = await library.quick(photo.id, pixels: 120) } }
    }
}

/// At the place itself: what is wrong, the button that solves it, and the way to the next one.
private struct PrintNote: View {
    let problem: PrintProblem, detail: String, fix: PrintFix?, isSolved: Bool, solve: () -> Void, next: (() -> Void)?, close: () -> Void
    private var title: String { isSolved ? String(localized: "Solved") : problem.title }

    var body: some View {
        HStack(spacing: 8) {
            Sign(kind: isSolved ? .fine : problem.isMustFix ? .mustFix : .worthALook)
            Text(title).font(.ui(size: 13, weight: .medium))
            if let fix { Button(fix.name, action: solve).buttonStyle(PanelButton(isProminent: true, height: 28)).padding(.leading, 4) }
            if let next { Button("Next", action: next).buttonStyle(PanelButton(isProminent: false, height: 28)).accessibilityLabel("Next Problem").help("Next Problem") }
            small("Close", "xmark", close)
        }
        .padding(.leading, 15).padding(.trailing, 7).frame(height: ui(44))
        .glassEffect(.regular, in: .capsule).fixedSize().padding(3)
        .accessibilityElement(children: .contain).accessibilityLabel("\(title), \(detail)")
    }
    private func small(_ name: LocalizedStringKey, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.ui(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: ui(26), height: ui(30)).contentShape(.rect) }
            .buttonStyle(.plain).accessibilityLabel(name).help(name)
    }
}
