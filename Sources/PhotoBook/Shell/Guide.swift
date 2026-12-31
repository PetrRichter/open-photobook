import BookCore
import SwiftUI

/// The tour through the running app, with the person's own book. A card stands beside the thing it is about, and the rest steps back.
/// It never blocks anything: whoever does something else is followed, or can come back.
@MainActor @Observable final class Guide {
    enum Step: Int, CaseIterable { case pages, canvas, chapter, photo, title, flow, live, book, print
        var kind: ViewKind { switch self { case .flow: .flow; case .live: .live; case .book: .book; default: .canvas } }
    }
    /// Controls that say where they are (`View.guideMark`).
    enum Mark: Hashable { case view(ViewKind), sideBar, tab(Tools.Tab), photo, save }
    static let offered = "guideOffered"
    static let sides = [Beside.below, .above, .leading, .trailing]

    @ObservationIgnored private unowned let stage: Stage
    private var model: BookModel { stage.model }
    private var tools: Tools? { stage.tools as? Tools }

    private(set) var step: Step?
    /// After the first pages: whether someone wants to see how it works.
    private(set) var isOffering = false
    /// What the step asked for was done.
    private(set) var isDone = false
    /// What the card is about, in the window; nil when it is about all of it, or not in sight.
    private(set) var thing: CGRect?
    var frames: [Mark: CGRect] = [:]
    /// The first step this time, for "2 of 8".
    private var first = Step.canvas
    /// The book as the step found it.
    @ObservationIgnored private var before: YearBook?
    @ObservationIgnored private var month: Int?
    @ObservationIgnored private var spread: UUID?
    /// Where the guide sent the camera, while it is on its way.
    @ObservationIgnored private var goal: Goal?

    init(_ stage: Stage) {
        self.stage = stage
        // These pages are not somebody's first ones. The guide is still in the Help menu.
        if stage.model.hasSavedBooks { UserDefaults.standard.set(true, forKey: Self.offered) }
    }

    var isOn: Bool { step != nil }
    /// A panel needs the window for itself.
    var isCovered: Bool { stage.desk.panel != nil || stage.shelf.isOpen || stage.shop.isOpen || stage.intro.scene != nil }
    /// The card is there to be seen, so Escape is meant for it. The offer waits until the whole Canvas is open.
    var isInSight: Bool { !isCovered && (isOn || isOffering && stage.kind == .canvas && !stage.focused.isClose) }
    /// The pages are being made.
    var isWaiting: Bool { step == .pages && !isDone && !model.fills.isEmpty }
    var number: Int { (step ?? first).rawValue - first.rawValue + 1 }
    var count: Int { Step.allCases.count - first.rawValue }

    /// The month whose pages would be made: the one with the most photos.
    private var emptyMonth: Int? { model.year.numbers.filter { model.canFill($0) || model.isFilling($0) }.max { stage.loose[$0]?.count ?? 0 < stage.loose[$1]?.count ?? 0 } }
    var canStart: Bool { model.years != nil && stage.intro.scene == nil && (!model.year.pages.isEmpty || emptyMonth != nil) }

    // MARK: Coming and going

    /// The first pages have just been made. Asked once, and never again.
    func offer() {
        guard !isOn, !model.year.pages.isEmpty, !UserDefaults.standard.bool(forKey: Self.offered) else { return }
        Task {
            while (stage.placement(for: .canvas) as? CanvasPlacement)?.fills.isEmpty == false { try? await Task.sleep(for: .seconds(0.2)) }  // the month still fills itself
            guard !isOn, !UserDefaults.standard.bool(forKey: Self.offered) else { return }
            UserDefaults.standard.set(true, forKey: Self.offered)
            isOffering = true
        }
    }
    func start() {
        guard canStart else { return }
        stage.closePanels()
        UserDefaults.standard.set(true, forKey: Self.offered)
        month = nil; spread = nil
        first = model.year.pages.isEmpty ? .pages : .canvas
        go(to: first)
    }
    /// True when there was something to leave.
    @discardableResult func leave() -> Bool {
        guard isOn || isOffering else { return false }
        step = nil; isOffering = false; isDone = false; thing = nil; before = nil
        stage.intro.pointOut()
        return true
    }
    func next() {
        guard let step else { return }
        if step == .pages, model.year.pages.isEmpty { if model.fills.isEmpty, let emptyMonth { model.fill(emptyMonth) }; return }
        if let next = Step(rawValue: step.rawValue + 1) { go(to: next) } else { leave() }
    }
    var canGoBack: Bool { step.map { $0.rawValue > max(first.rawValue, Step.canvas.rawValue) } ?? false }
    func back() { if canGoBack, let step { go(to: Step(rawValue: step.rawValue - 1)!) } }

    private func go(to new: Step) {
        isOffering = false
        step = new; isDone = false; before = model.year
        goThere()
    }
    /// Shows what the step is about, wherever the person is now.
    func goThere() {
        guard let step else { return }
        tools?.endTyping(); tools?.endCrop(keep: true); tools?.show(nil)
        stage.select(nil, page: nil)
        choosePlace()
        stage.show(step.kind)
        goal = switch step {
        case .pages, .canvas, .print: .all
        case .chapter: month.map { .month($0) } ?? .all
        case .photo, .title: spread.map { .spread($0) } ?? .all
        case .flow, .live, .book: nil
        }
        if let goal { stage.fly(to: goal) }
        if step == .title, let page = pages.first(where: { !$0.placed.isEmpty }) { stage.select(nil, page: page.id) }
        look()
    }
    /// The month and the double page to show things on: where the person was, or the first with enough on it.
    private func choosePlace() {
        let spreads = model.year.spreads.filter { $0.month != nil }
        if spreads.contains(where: { $0.id == spread }) { return }
        func photos(_ spread: Spread) -> Int { [spread.left, spread.right].compactMap { $0?.placed.count }.reduce(0, +) }
        let best = spreads.first { $0.left?.placed.isEmpty == false && $0.right?.placed.isEmpty == false } ?? spreads.max { photos($0) < photos($1) }
        spread = best?.id; month = best?.month
    }
    private var pages: [Page] { model.year.spreads.first { $0.id == spread }.map { [$0.left, $0.right].compactMap { $0 } } ?? [] }

    // MARK: What the person does

    /// Everything the card depends on.
    struct Now: Equatable {
        let step: Step?, year: YearBook, scene: Int, kind: ViewKind, focused: Focused, isMoving, isHome: Bool, fills: Int, open: Tools.Tab?, typing: Field?, isCropping: Bool, frames: [Mark: CGRect]
    }
    var now: Now? {
        step.map { Now(step: $0, year: model.year, scene: stage.sceneNumber, kind: stage.kind, focused: stage.focused, isMoving: stage.isMoving, isHome: stage.isHome, fills: model.fills.count,
                       open: tools?.open, typing: tools?.typing, isCropping: tools?.cropping != nil, frames: frames) }
    }

    /// Something changed: has the person done it, or gone on by themselves?
    func look() {
        guard let step, let before else { return }
        // Another book was opened: what the guide was about is gone. It starts again from the Help menu.
        if before.year != model.year.year { leave(); return }
        let moves = stage.isMoving || stage.isFlying
        if !moves { goal = nil }
        if goal == nil, !moves, !isDone {
            let spread = model.year.spreads.first { $0.id == stage.focused.spread }
            switch step {
            case .canvas, .chapter:
                if stage.kind == .canvas, stage.focused.isClose, let spread, spread.month != nil { follow(to: .photo, spread) }
                else if step == .canvas, stage.kind == .canvas, !stage.isHome, let here = stage.month, model.year.month(here)?.pages.isEmpty == false {
                    follow(to: .chapter, spread?.month == here ? spread : model.year.spreads.first { $0.month == here })
                }
            case .flow, .live, .book: if stage.kind != step.kind, let new = Step.allCases.first(where: { $0.kind == stage.kind && $0.kind != .canvas }) { self.step = new }
            default: break
            }
        }
        if !isDone, stage.drag == nil, Self.isDone(step, before, model.year), model.fills.isEmpty, tools?.typing == nil, tools?.cropping == nil { praise() }
        if !isDone, goal != nil || !moves { thing = isAway ? nil : place() }
    }
    private func follow(to new: Step, _ spread: Spread?) {
        step = new; before = model.year
        if let spread { self.spread = spread.id; month = spread.month }
    }
    private func praise() {
        isDone = true
        let step = step
        Task {
            try? await Task.sleep(for: .seconds(3))
            while self.step == step, isDone, stage.drag != nil || tools?.typing != nil || tools?.cropping != nil || isCovered { try? await Task.sleep(for: .seconds(0.5)) }
            if self.step == step, isDone { next() }
        }
    }

    /// What the step asks for has been done, whichever way.
    static func isDone(_ step: Step, _ before: YearBook, _ now: YearBook) -> Bool {
        switch step {
        case .pages: !now.pages.isEmpty
        case .photo: now.pages.map { $0.placed.map { [$0.id, "\($0.focus as Any)"] } } != before.pages.map { $0.placed.map { [$0.id, "\($0.focus as Any)"] } }
        case .title: words(now) != words(before)
        default: false
        }
    }
    private static func words(_ year: YearBook) -> [String] {
        year.pages.flatMap { [$0.title, $0.text] + $0.placed.compactMap(\.caption) + ($0.notes ?? []).map(\.text) }.filter { !$0.isEmpty } + [year.cover.title, year.cover.subtitle, year.cover.spine, year.cover.text]
    }

    /// The person is somewhere else than the step.
    var isAway: Bool {
        if goal != nil { return false }
        return switch step {
        case .pages, .canvas: stage.kind != .canvas || !stage.isHome
        case .chapter: stage.kind != .canvas || stage.isHome
        case .photo, .title: !stage.focused.isClose
        case .flow, .live, .book: stage.kind != step?.kind
        case .print, nil: false
        }
    }

    // MARK: Where the thing is

    /// While the guide's own flight lasts, where it will be.
    private func onScreen(_ rect: CGRect?) -> CGRect? {
        guard let rect else { return nil }
        return (goal.map { stage.placement.camera(for: $0, stage.year, loose: stage.loose, size: stage.size, from: stage.camera) } ?? stage.camera).toScreen(rect, stage.size)
    }
    private func union(_ rects: [CGRect]) -> CGRect? { rects.reduce(nil) { $0?.union($1) ?? $1 } }

    private func place() -> CGRect? {
        switch step {
        case .pages:
            // The button lies at the right end of the row over the photos.
            guard let month = emptyMonth, let row = stage.rect(of: stage.placement.makePages(month).at) else { return nil }
            // Beside a long name it reaches over that end.
            if let button = stage.view.pins.first(where: { $0.pin.id == "make \(month)" && !$0.host.isHidden })?.host.frame, button.maxX > row.maxX + 1 { return button.insetBy(dx: -8, dy: -7) }
            let width = min(row.width, 118 * Reading.shared.scale)
            return CGRect(x: row.maxX - width, y: row.minY, width: width, height: row.height).insetBy(dx: -8, dy: -7)
        case .chapter:
            return onScreen(union(stage.scene.pages.filter { $0.month == month }.map(\.place.rect) + stage.scene.labels.filter { $0.goal == month.map { .month($0) } }.map { CGRect(x: $0.place.rect.minX, y: $0.place.rect.minY, width: 1, height: $0.place.rect.height) }))?.insetBy(dx: -14, dy: -14)
        case .photo:
            if tools?.open == .photos { return frames[.sideBar] }
            if let photo = tools?.selectedPhoto { return onScreen(photo.place.rect).map { $0.union(frames[.photo] ?? $0) }?.insetBy(dx: -10, dy: -10) }
            return openPages
        case .title:
            if let field = tools?.typing { return tools?.box(field)?.insetBy(dx: -16, dy: -12) }
            return tools?.open == .text ? frames[.sideBar] : frames[.tab(.text)]
        case .flow, .live, .book: return frames[.view(step!.kind)]
        case .print: return frames[.save]?.insetBy(dx: -5, dy: -5)
        case .canvas, nil: return nil
        }
    }
    /// Beside a button that is all there is to see. Everywhere else the card keeps one place, left of the bar at the bottom, so that nobody has to look for it.
    var isBesideThing: Bool { (step == .pages || step == .print) && thing != nil }
    /// Like the bars at the top, it ends some way from the window's edge.
    static func inside(_ window: CGSize) -> CGRect { let usual = PlacedBeside.inside(window); return CGRect(x: 10, y: usual.minY, width: max(window.width - 28, 10), height: usual.height) }
    /// The bar at the bottom, wide enough for every view's. An open side bar moves it to the left and leaves little room beside it: then it is as wide as it really is.
    static func bar(_ window: CGSize, inset: Double, width: Double) -> CGRect {
        let usual = PlacedBeside.bottomBar(window)
        if inset == 0 || width == 0 { return usual }
        return CGRect(x: (window.width - inset - width) / 2, y: usual.minY, width: width, height: usual.height)
    }
    /// The three other views are what the step is about, so nothing steps back; their button has a ring.
    var isAboutView: Bool { step.map { $0.kind != .canvas } ?? false }
    private var openPages: CGRect? {
        let open = goal == nil ? stage.focused.spread : spread
        return onScreen(union(stage.scene.pages.filter { $0.spread == open && $0.place.opacity > 0.5 }.map(\.place.rect)))?.insetBy(dx: -8, dy: -8)
    }
    /// What the card should rather not cover.
    var avoiding: [CGRect] { _ = stage.sceneNumber; return (step == .canvas ? stage.scene.pages.map { stage.camera.toScreen($0.place.rect, stage.size) } : [openPages].compactMap { $0 }) + [frames[.sideBar]].compactMap { $0 } }

    // MARK: What it says

    var title: String {
        if isOffering { return String(localized: "Your first pages are ready.") }
        if isDone { return String(localized: "Well done.") }
        return switch step {
        case .pages: String(localized: "First, the pages.")
        case .canvas: String(localized: "This is your whole book.")
        case .chapter: month.map { String(localized: "You are in \(model.year.name($0)).") } ?? ""
        case .photo: String(localized: "Now you: change a photo.")
        case .title: String(localized: "Now write a title.")
        case .flow: String(localized: "Flow tells the story.")
        case .live: String(localized: "Live is for choosing.")
        case .book: String(localized: "Book is for leafing through.")
        case .print: String(localized: "And then print it.")
        case nil: ""
        }
    }
    var text: String {
        if isOffering { return String(localized: "Shall we show you how to change them? It takes two minutes, and you can stop at any time.") }
        switch step {
        case .pages:
            if isDone { return String(localized: "These are your first pages.") }
            if !model.fills.isEmpty { return String(localized: "Your photos are being looked at and arranged. This takes a moment.") }
            return emptyMonth.map { String(localized: "Click “Make pages” beside \(model.year.name($0)), and its photos are arranged for you.") } ?? ""
        case .canvas:
            return model.year.own == nil ? String(localized: "Canvas shows everything at once. Click a month to go closer.") : String(localized: "Canvas shows everything at once. Click a chapter to go closer.")
        case .chapter: return String(localized: "Click two pages to open them. “Back”, at the top left, leads out again.")
        case .photo:
            if isDone { return String(localized: "“Undo”, at the top right, takes it back.") }
            if tools?.cropping != nil { return String(localized: "Drag the photo in its frame. Press Return when it looks right.") }
            if tools?.open == .photos { return String(localized: "Click the photo you would rather have.") }
            if stage.focused.photo != nil { return String(localized: "Click “Replace”, or drag the photo onto another one.") }
            return String(localized: "Click any photo on these two pages.")
        case .title:
            if isDone { return String(localized: "Pages can have a title, a text, and words under each photo.") }
            if let field = tools?.typing { return field.isShort ? String(localized: "Type a few words, then press Return.") : String(localized: "Type what you like, then click beside the pages.") }
            if tools?.open == .text {
                if case .title = tools?.field, let field = tools?.field, tools?.string(field).isEmpty == true { return String(localized: "Click “Add Title” in the side bar, then type.") }
                return String(localized: "Click the words in the side bar, then type.")
            }
            return String(localized: "Click “Text” at the right.")
        case .flow: return String(localized: "One row after the other, from beginning to end. Scroll to move through it.")
        case .live: return String(localized: "All your photos stand beside the open book. Click one, and it is on the page.")
        case .book: return String(localized: "Turn the pages as in the printed book: drag a corner, or press the arrow keys.")
        case .print: return String(localized: "“Save” makes the files for the print shop. The number of pages beside it shows what still needs a look.\n\nYou find this guide again in the Help menu.")
        case nil: return ""
        }
    }
    var nextName: String {
        switch step {
        case .pages where !isDone: String(localized: "Make Pages")
        case .print: String(localized: "Done")
        default: String(localized: "Next")
        }
    }
}

extension View {
    /// The guide can point at this control.
    func guideMark(_ mark: Guide.Mark, _ stage: Stage) -> some View { onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { stage.guide.frames[mark] = $0 } }
}

/// The card, and the shade over everything it is not about. The shade lets all clicks through.
struct GuideLayer: View {
    let stage: Stage
    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        let guide = stage.guide, isShown = guide.isOn && guide.isInSight, offers = !guide.isOn && guide.isInSight
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            if isShown, let thing = guide.thing, !stage.isMoving, !guide.isDone {
                Group { if guide.isAboutView { Capsule(style: .circular).strokeBorder(.tint, lineWidth: 3).frame(width: thing.width + 6, height: thing.height + 6).offset(x: thing.minX - 3, y: thing.minY - 3).allowsHitTesting(false).accessibilityHidden(true) } else { Shade(thing: thing) } }
                    .id(thing.integral).transition(.opacity)
            }
            if isShown || offers {
                let bar = Guide.bar(stage.window, inset: stage.inset, width: stage.barWidth)
                PlacedBeside(thing: guide.isBesideThing ? guide.thing! : bar, sides: guide.isBesideThing ? Guide.sides : [.leading, .above], window: stage.window, gap: stage.inset > 0 ? 9 : 16, avoiding: guide.avoiding,
                             inside: Guide.inside(stage.window), bar: bar) {
                    GuideCard(guide: guide).accessibilityFocused($isRead)
                }
                .id(guide.title + guide.text).transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.3), value: guide.title + guide.text)
        .animation(.smooth(duration: 0.3), value: guide.thing)
        .animation(.smooth(duration: 0.3), value: stage.isMoving)
        .animation(.smooth(duration: 0.3), value: isShown || offers)
        .onChange(of: guide.now) { guide.look() }
        .onChange(of: stage.model.fills.isEmpty) { if stage.model.fills.isEmpty { guide.offer() } }
        .onChange(of: guide.title + guide.text) { if isShown || offers { AccessibilityNotification.Announcement(guide.title + " " + guide.text).post() } }
        .onChange(of: guide.step) { isRead = guide.isOn }
    }
}

private struct Shade: View {
    let thing: CGRect
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let radius = min(18, thing.height / 2)
        Path { path in
            path.addRect(CGRect(x: -10, y: -10, width: 10_000, height: 10_000))
            path.addRoundedRect(in: thing, cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        }
        .fill(.black.opacity(scheme == .dark ? 0.45 : 0.28), style: FillStyle(eoFill: true))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct GuideCard: View {
    let guide: Guide

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if guide.isDone { Image(systemName: "checkmark.circle.fill").font(.ui(size: 20, weight: .semibold)).foregroundStyle(.tint).accessibilityHidden(true) }
                Text(guide.title).font(.ui(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
            }
            Text(guide.text).font(.ui(size: 15)).lineSpacing(2).padding(.top, 6)
            HStack(spacing: 8) {
                if guide.step != .print { Button { guide.leave() } label: { Text(guide.isOffering ? "Not Now" : "Stop") }.buttonStyle(Quiet()) }
                Spacer(minLength: 0)
                if guide.isOffering {
                    Button { guide.start() } label: { Text("Show Me") }.buttonStyle(PanelButton(isProminent: true))
                } else {
                    if guide.isAway { Button { guide.goThere() } label: { Text("Take Me There") }.buttonStyle(PanelButton(isProminent: false)) }
                    else {
                        Text("\(guide.number) of \(guide.count)").font(.ui(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                        if guide.canGoBack { Button { guide.back() } label: { Text("Back") }.buttonStyle(Quiet()) }
                    }
                    Button { guide.next() } label: { Text(guide.nextName) }.buttonStyle(PanelButton(isProminent: true)).disabled(guide.isWaiting)
                }
            }
            .padding(.top, 16)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
        .frame(width: 350 * Reading.shared.scale)
        // Large words need a calm ground, also over photos and the shade. They stand before the glass, not in it, so it cannot change their colour.
        .background { RoundedRectangle(cornerRadius: 24).fill(.background.opacity(0.88)) }
        .background { Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 24)) }
        .accessibilityElement(children: .contain).accessibilityLabel("Guide")
    }

    private struct Quiet: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.ui(size: 13, weight: .medium)).foregroundStyle(.secondary).padding(.vertical, 8).padding(.horizontal, 4)
                .opacity(configuration.isPressed ? 0.5 : 1).contentShape(.rect)
        }
    }
}
