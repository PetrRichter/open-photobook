import AppKit
import BookCore
import SwiftUI

/// What is wrong with the book before it is printed, and the way to the printer. The list opens from the page counter; a problem that is
/// clicked is looked at in the current view, where a small note offers to solve it.
@MainActor @Observable final class PrintDesk {
    enum Panel { case problems, saved }
    private(set) var panel: Panel?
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
    @ObservationIgnored private unowned let stage: Stage
    private var model: BookModel { stage.model }

    init(_ stage: Stage) {
        self.stage = stage
        watch { [unowned self] in _ = (model.year, model.offered) } then: { [unowned self] in check() }
        watch { [unowned stage] in _ = (stage.focused, stage.kind) } then: { [unowned self] in place() }
        watch { [unowned self] in _ = model.saved } then: { [unowned self] in if !model.saved.isEmpty { close(); open(.saved) } }
        check()
    }
    private func watch(_ read: @escaping () -> Void, then changed: @escaping () -> Void) {
        withObservationTracking(read) { Task { @MainActor [weak self] in self?.watch(read, then: changed); if self != nil { changed() } } }
    }

    /// Looks through the book in the background, once more if it has changed by then.
    private func check() {
        isOld = true
        guard checking == nil else { return }
        checking = Task {
            while isOld {
                isOld = false
                let year = model.year, offered = model.offered
                let found = await Task.detached(priority: .utility) {
                    PrintCheck.problems(in: year, known: Dictionary(offered.values.joined().map { ($0.id, $0) }) { a, _ in a })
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
    private func open(_ new: Panel) { going?.cancel(); note = nil; place(); selected = nil; withAnimation(stage.reduceMotion ? nil : .smooth(duration: 0.22)) { panel = new } }
    func close() { withAnimation(stage.reduceMotion ? nil : .smooth(duration: 0.18)) { panel = nil } }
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
        if fix != nil { panel = nil; note = Note(problem: problem, at: places.firstIndex { $0.id == problem.id } ?? 0, fix: fix) }
        (stage.placement as? FlowPlacement)?.openPages(stage)
        stage.fly(to: problem.spread.map { .spread($0) } ?? problem.month.map { .month($0) } ?? .all)
        guard fix != nil else { return }
        going = Task {
            // The camera flies in some views, in others pages turn or photos spring to their places.
            let end = ContinuousClock.now + .seconds(1.6)
            repeat { try? await Task.sleep(for: .milliseconds(30)) } while !Task.isCancelled && ContinuousClock.now < end && (stage.isFlying || stage.kind != .canvas && !stage.view.isResting)
            if Task.isCancelled || note == nil { return }
            note!.isHere = true
            if let photo = photo(of: problem) { stage.select(photo.id, page: photo.home.page ?? problem.spread) }
            place()
            AccessibilityNotification.Announcement("\(problem.title), \(problem.detail(at: product))").post()
        }
    }
    private var places: [PrintProblem] { problems.filter { $0.spread != nil } }

    private func photo(of problem: PrintProblem) -> PhotoSpot? {
        let home: Home
        switch problem.kind { case .softPhoto(_, let page): home = .page(page); case .softCover(let side): home = .cover(side); default: return nil }
        return stage.scene.photos.first { $0.home == home && $0.photo.id == problem.photo?.id }
    }
    private func anchor(_ problem: PrintProblem) -> Anchor? {
        if let photo = photo(of: problem) { return .photo(photo.id) }
        return switch problem.kind {
        case .titleIsCut(let page), .textIsCut(let page), .emptyPage(let page), .softPhoto(_, let page): .page(page)
        default: problem.spread.map { .page($0) }
        }
    }

    /// Puts the note at its place while that is open, and takes it away while it is not.
    private func place() {
        guard let note, note.isHere, stage.focused.isClose, stage.focused.spread == note.problem.spread, let anchor = anchor(note.problem) else {
            if hasPin { hasPin = false; stage.setPins([], for: "print") }
            return
        }
        hasPin = true
        let isSolved = !problems.contains { $0.id == note.problem.id }, others = places.contains { $0.id != note.problem.id }
        let view = PrintNote(problem: note.problem, detail: note.problem.detail(at: product), fix: isSolved ? nil : note.fix, isSolved: isSolved, solve: { [unowned self] in solve() },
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

    var product: PrintProduct { model.year.cover.format.product }
    var canChoose: Bool { model.exporting == nil && !model.year.unreadable.contains(.cover) }
    /// Saal's 28 x 28 is not written down, so books that never had a choice keep their file as it is.
    func choose(_ product: PrintProduct) {
        guard canChoose, product != self.product else { return }
        model.endTyping()
        model.edit { $0.cover.product = product == .saal28 ? nil : product.id; return [] }
    }
    /// Numbers that cannot be right are not kept, so that nothing is printed with old ones.
    func setSizes(_ sizes: TemplateSizes?) {
        let sizes = sizes.flatMap { product.takes($0) ? $0 : nil }
        if canChoose, sizes != model.year.cover.template { model.edit(typing: "sizes") { $0.cover.template = sizes; return [] } }
    }
    /// The printer's shop for the region this Mac is set to.
    var shop: PrintProduct.Shop { product.shop(in: Locale.current.region?.identifier) }

    // MARK: Saving

    /// Whether files can be made: without the sizes there is no telling how large.
    var canSave: Bool { model.canExport && !model.year.cover.format.lacksSizes(pages: model.year.pages.count) }

    /// Asks where to and makes the two files. What must be fixed is shown first; from there it is saved anyway.
    func save(anyway: Bool = false) {
        guard model.canExport else { return }
        Task {
            await checking?.value
            if !canSave || !anyway && !mustFix.isEmpty { return open(.problems) }
            guard let folder = askForFolder() else { return }
            close()
            model.export(to: folder)
        }
    }

    #if CHECKS
    /// A check never opens a dialog, the browser or Finder: it says where to save, and reads here what would have opened.
    @ObservationIgnored var folder: URL?
    @ObservationIgnored private(set) var opened: [URL] = []
    private func askForFolder() -> URL? { folder }
    func open(_ page: URL) { opened.append(page) }
    func showFiles() { opened += model.saved }
    #else
    private func askForFolder() -> URL? {
        let panel = NSSavePanel()
        panel.title = "Save for printing"
        panel.message = "Creates a folder with two files: all pages, and the cover."
        panel.nameFieldStringValue = "\(model.year.fileName) for printing"
        return panel.runModal() == .OK ? panel.url : nil
    }
    func open(_ page: URL) { NSWorkspace.shared.open(page) }
    func showFiles() { NSWorkspace.shared.activateFileViewerSelecting(model.saved) }
    #endif
}

// MARK: In plain words

extension PrintProblem {
    var title: String {
        switch kind {
        case .tooFewPages(let missing): "\(missing) more pages needed"
        case .tooManyPages(let extra): "\(extra) pages too many"
        case .wrongStep(let missing): "\(missing) more pages needed"
        case .sizesNeeded: "Sizes are missing"
        case .smallText: "The text gets small"
        case .unreadable(.cover): "The cover cannot be read"
        case .unreadable: "\(place ?? "Something") cannot be read"
        case .titleIsCut: "The title is too long"
        case .textIsCut: "The text is cut off"
        case .coverTextIsCut: "The cover text is too long"
        case .softPhoto, .softCover: "This photo will look soft"
        case .emptyPage: "This page is empty"
        case .coverWithoutPhoto: "The cover has no photo"
        }
    }
    func detail(at product: PrintProduct) -> String {
        switch kind {
        case .tooFewPages: "\(product.printer) prints books from \(product.ownPages.lowerBound) pages"
        case .tooManyPages: "\(product.printer) prints books up to \(product.ownPages.upperBound) pages"
        case .wrongStep: "This app makes \(product.printer) books in steps of \(product.step) pages"
        case .sizesNeeded: "Fill in the five numbers above"
        case .smallText(let points, let least): "\(points.formatted()) pt here, \(product.printer) advises \(least.formatted())"
        case .unreadable(.cover): "Its file is damaged, a plain one would be printed"
        case .unreadable: "Its file is damaged, it would be missing"
        case .coverTextIsCut(let side), .softCover(let side): side == .front ? "Front of the cover" : side == .spine ? "Spine" : "Back of the cover"
        case .coverWithoutPhoto: "Front of the cover"
        default: "\(place ?? ""), page \(page ?? 0)"
        }
    }
    fileprivate var icon: String {
        switch kind {
        case .tooFewPages, .tooManyPages, .wrongStep: "book.pages"
        case .sizesNeeded: "ruler"
        case .unreadable: "exclamationmark.triangle"
        case .titleIsCut, .textIsCut, .coverTextIsCut: "text.badge.xmark"
        case .smallText: "textformat.size.smaller"
        case .emptyPage: "doc"
        case .softPhoto, .softCover, .coverWithoutPhoto: "photo"
        }
    }
}

extension PrintFix {
    var name: String {
        switch self {
        case .makeSmaller: "Make Smaller"
        case .takeOff: "Take Off"
        case .shorten: "Shorten"
        case .removePage: "Remove Page"
        case .useFirstPhoto: "Use First Photo"
        }
    }
}

// MARK: The counter

/// How many pages there are, and whether the book can be printed; a click shows what is wrong.
struct PrintCheckButton: View {
    let model: BookModel, stage: Stage

    var body: some View {
        let desk = stage.desk, pages = model.year.pages.count, least = desk.product.ownPages.lowerBound
        let must = desk.mustFix.filter { if case .tooFewPages = $0.kind { false } else { true } }.count, look = desk.worthALook.count
        if pages > 0 || !model.year.unreadable.isEmpty {
            Button { desk.toggle() } label: {
                HStack(spacing: 7) {
                    // A book that is still growing is no reason for red.
                    if pages < least { Ring(part: Double(pages) / Double(least)).frame(width: 13, height: 13) }
                    Text(pages < least ? "\(pages) of \(least) pages" : "\(pages) pages").contentTransition(.numericText(value: Double(pages)))
                    if must > 0 { sign(.mustFix, must) }
                    else if look > 0 { sign(.worthALook, look) }
                    else if pages >= least { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary) }
                }
                .monospacedDigit().font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 36).contentShape(.capsule)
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
            if kind != .worthALook { Image(systemName: kind == .fine ? "checkmark" : "exclamationmark").font(.system(size: size * 0.55, weight: .bold)).foregroundStyle(.white) }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Flat, because it lies on glass itself.
struct PanelButton: ButtonStyle {
    let isProminent: Bool; var height = 34.0
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(isProminent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 13).frame(height: height)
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
                    .font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 36).contentShape(.capsule)
            }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule).accessibilityLabel("Stop saving").help("Stop Saving")
        } else {
            GlassButton("Save for Printing", "square.and.arrow.up") { stage.desk.save() }.disabled(!model.canExport)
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
            if let panel = desk.panel {
                Group {
                    switch panel {
                    case .problems: problems(desk, room: window.size.height - 250 - Self.printer)
                    case .saved: saved(desk)
                    }
                }
                .frame(width: 320)
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
                .focusable().focusEffectDisabled().focused($hasKeys)
                .onKeyPress(.upArrow) { desk.select(-1); return .handled }
                .onKeyPress(.downArrow) { desk.select(1); return .handled }
                .onKeyPress(.return) {
                    guard let problem = desk.problems.first(where: { $0.id == desk.selected }) else { return .ignored }
                    desk.show(problem); return .handled
                }
                .onExitCommand { desk.close() }
                .onAppear { hasKeys = true }
                // Not at once: without animation this comes in the middle of SwiftUI's update, and the window would stay as it is.
                .onDisappear { Task { stage.view.window?.makeFirstResponder(stage.view) } }
                .accessibilityElement(children: .contain).accessibilityLabel("Check for Printing")
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 18).padding(.top, 58)
                .transition(stage.reduceMotion ? .opacity : .scale(scale: 0.94, anchor: UnitPoint(x: 0.9, y: 0.08)).combined(with: .opacity))
            }
        }
    }

    static let row = 50.0, heading = 30.0, printer = 48.0

    private func problems(_ desk: PrintDesk, room: Double) -> some View {
        let must = desk.mustFix, look = desk.worthALook, pages = model.year.pages.count, product = desk.product, range = product.ownPages
        // The spine is another one for other pages, so their number has to be right first.
        let asks = product.side == nil && !desk.problems.contains { switch $0.kind { case .tooFewPages, .tooManyPages, .wrongStep: true; default: false } }
        let steps = product.step > 2 ? "\(range.lowerBound), \(range.lowerBound + product.step), \(range.lowerBound + 2 * product.step) … to" : "\(range.lowerBound) to"
        let height = Double(must.count + look.count) * Self.row + Double((must.isEmpty ? 0 : 1) + (look.isEmpty ? 0 : 1)) * Self.heading
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                if desk.problems.isEmpty { Sign(kind: .fine, size: 28) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(desk.problems.isEmpty ? "Ready to Print" : "\(pages) Pages").font(.system(size: 15, weight: .semibold))
                    Text(desk.problems.isEmpty ? "\(pages) pages" : "For \(product.printer): \(steps) \(range.upperBound) pages").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                CloseButton { desk.close() }
            }
            .monospacedDigit().padding(.leading, 18).padding(.trailing, 12).padding(.top, 14).padding(.bottom, 8)
            printer(desk).padding(.horizontal, 14).frame(height: Self.printer, alignment: .top)
            if asks { SizesForm(desk: desk, sizes: model.year.cover.format.sizes, pages: pages).id("\(product.id) \(pages)").padding(.horizontal, 18).padding(.bottom, 8) }
            if !desk.problems.isEmpty {
                ScrollViewReader { list in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) { section("Must Fix", must, desk); section("Worth a Look", look, desk) }
                    }
                    .scrollBounceBehavior(.basedOnSize).scrollEdgeEffectStyle(.soft, for: .all)
                    .frame(height: min(height, max(room - (asks ? SizesForm.height : 0), 120)))
                    .onChange(of: desk.selected) { if let id = desk.selected { list.scrollTo(id) } }
                }
                .padding(.horizontal, 8)
            }
            Button { desk.save(anyway: true) } label: { Text(must.isEmpty ? "Save for Printing…" : "Save Anyway…").frame(maxWidth: .infinity) }
                .buttonStyle(PanelButton(isProminent: must.isEmpty)).disabled(!desk.canSave)
                .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 14)
        }
    }

    /// Which book the files are made for.
    private func printer(_ desk: PrintDesk) -> some View {
        Menu {
            Picker("Print With", selection: Binding(get: { desk.product.id }, set: { id in PrintProduct.all.first { $0.id == id }.map(desk.choose) })) {
                ForEach(PrintProduct.all) { Text("\($0.printer) \($0.name)").tag($0.id) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text("Print With").foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("\(desk.product.printer) \(desk.product.name)").fontWeight(.medium)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            .font(.system(size: 13)).padding(.horizontal, 13).frame(maxWidth: .infinity).frame(height: 36)
            .background { Capsule().fill(.primary.opacity(0.06)) }.contentShape(.capsule)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).disabled(!desk.canChoose)
        .accessibilityLabel("Print With").accessibilityValue("\(desk.product.printer) \(desk.product.name)")
    }

    @ViewBuilder private func section(_ name: String, _ problems: [PrintProblem], _ desk: PrintDesk) -> some View {
        if !problems.isEmpty {
            Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 10).frame(height: Self.heading, alignment: .center).accessibilityAddTraits(.isHeader)
            ForEach(problems) { problem in
                PrintRow(problem: problem, detail: problem.detail(at: desk.product), library: model.library, isSelected: desk.selected == problem.id) { desk.show(problem) }.frame(height: Self.row).id(problem.id)
            }
        }
    }

    private func saved(_ desk: PrintDesk) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Sign(kind: .fine, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Two Files Are Ready").font(.system(size: 15, weight: .semibold))
                    Text(model.saved.first?.deletingLastPathComponent().lastPathComponent ?? "").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                CloseButton { desk.close() }
            }
            Text("Choose at \(desk.product.printer)").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 16)
            Text(desk.product.choice).font(.system(size: 13, weight: .medium)).padding(.top, 3).textSelection(.enabled)
            Text(desk.product.note).font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 5)
            Text("Upload both files there and look at them in \(desk.product.printer)’s preview before you order.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 5)
            HStack(spacing: 8) {
                Button { desk.showFiles() } label: { Text("Show Files").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: false))
                Button { desk.open(desk.shop.upload) } label: { Text("Open \(desk.product.printer)’s Page").fixedSize().frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: true)).help("The page to upload both files to")
            }
            .lineLimit(1).fixedSize(horizontal: false, vertical: true).padding(.top, 16)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 18).padding([.trailing, .vertical], 14)
    }
}

/// What the printer's own template shows and nobody publishes. It is kept as soon as all of it can be right.
private struct SizesForm: View {
    static let height = 252.0
    private static let fields: [(name: String, hint: String)] = [("Page", "width"), ("Cover", "width"), ("Cover", "height"), ("Cover bleed", ""), ("Spine", "width")]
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
        return [text(sizes.side), isSame ? text(sizes.coverWidth) : "", text(sizes.coverHeight), text(sizes.coverBleed), isSame ? text(sizes.spine) : ""]
    }
    private var typed: TemplateSizes? {
        let mm = texts.compactMap { Double($0.trimmingCharacters(in: .whitespaces).replacing(",", with: ".")) }
        return mm.count == Self.fields.count ? TemplateSizes(pages: pages, side: mm[0], coverWidth: mm[1], coverHeight: mm[2], spine: mm[4], coverBleed: mm[3]) : nil
    }

    var body: some View {
        let isWrong = typed.map { !desk.product.takes($0) } ?? false, printer = desk.product.printer
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("From \(printer)’s Template").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                Spacer()
                if let page = desk.shop.template {
                    Button("Get It") { desk.open(page) }.buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(.tint).help("Opens \(printer)’s page about its Template Generator")
                }
            }
            .frame(height: 22)
            ForEach(Self.fields.indices, id: \.self) { i in
                let field = Self.fields[i], name = field.hint.isEmpty ? field.name : "\(field.name) \(field.hint)"
                HStack(spacing: 6) {
                    Text(name)
                    Spacer()
                    TextField("", text: $texts[i]).textFieldStyle(.plain).multilineTextAlignment(.trailing).monospacedDigit().accessibilityLabel("\(name) in millimetres")
                        .padding(.horizontal, 8).frame(width: 74, height: 26).background { RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.07)) }
                    Text("mm").foregroundStyle(.secondary)
                }
                .font(.system(size: 13))
            }
            Text(isWrong ? "These do not fit a book of \(desk.product.name). All in mm, and without bleed?"
                         : "Choose \(pages + desk.product.emptyPages) pages in \(printer)’s Template Generator. InDesign shows the sizes under Document Setup; measure the spine on the cover.")
                .font(.system(size: 11)).foregroundStyle(isWrong ? AnyShapeStyle(Sign.red) : AnyShapeStyle(.secondary)).fixedSize(horizontal: false, vertical: true)
                .frame(height: 44, alignment: .topLeading)
        }
        .frame(height: Self.height - 8)
        .onChange(of: texts) { if typed != sizes { desk.setSizes(typed) } }
        .onChange(of: sizes) { if let sizes, sizes != typed { texts = Self.texts(sizes, pages) } }  // undone
    }
}

struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).frame(width: 28, height: 28).contentShape(.circle) }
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
                    else { Image(systemName: problem.icon).font(.system(size: 15, weight: .medium)).foregroundStyle(problem.isMustFix ? Sign.red : .secondary).frame(maxWidth: .infinity, maxHeight: .infinity).background(.primary.opacity(0.06)) }
                }
                .frame(width: 36, height: 36).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(problem.title).font(.system(size: 13, weight: .medium))
                    Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary).opacity(isHovered || isSelected ? 1 : 0)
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

    var body: some View {
        HStack(spacing: 8) {
            Sign(kind: isSolved ? .fine : problem.isMustFix ? .mustFix : .worthALook)
            Text(isSolved ? "Solved" : problem.title).font(.system(size: 13, weight: .medium))
            if let fix { Button(fix.name, action: solve).buttonStyle(PanelButton(isProminent: true, height: 28)).padding(.leading, 4) }
            if let next { small("Next Problem", "chevron.right", next) }
            small("Close", "xmark", close)
        }
        .padding(.leading, 15).padding(.trailing, 7).frame(height: 44)
        .glassEffect(.regular, in: .capsule).fixedSize().padding(3)
        .accessibilityElement(children: .contain).accessibilityLabel("\(isSolved ? "Solved" : problem.title), \(detail)")
    }
    private func small(_ name: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: 26, height: 30).contentShape(.rect) }
            .buttonStyle(.plain).accessibilityLabel(name).help(name)
    }
}
