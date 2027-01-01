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
    static var cardWidth: Double { 350 * Reading.shared.scale }
    /// Where the card, so wide, may stand: beside the bar at the bottom, or above it. Without room beside the bar that place is not offered at all: pushed back into the window the
    /// card would lie over the first views. Over the middle of the bar it would hide the very month that is to be clicked in Canvas, so there it may also stand at the window's edge.
    static func places(for step: Step?, bar: CGRect, inside: CGRect, gap: Double, card width: Double) -> [Beside] {
        let isNarrow = Double(bar.minX) - gap - width < Double(inside.minX)
        guard isNarrow else { return [.leading, .above] }
        return step == .canvas ? [.above, .aboveAtEdge] : [.above]
    }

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
    /// Where the card stood last.
    var card = CGRect.zero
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
        if !UserDefaults.standard.bool(forKey: Self.offered), stage.model.hasSavedPages { UserDefaults.standard.set(true, forKey: Self.offered) }
    }

    var isOn: Bool { step != nil }
    /// A panel needs the window for itself.
    var isCovered: Bool { stage.desk.panel != nil || stage.shelf.isOpen || stage.shop.isOpen || stage.wish.isOpen || stage.intro.scene != nil }
    /// The card is there to be seen, so Escape is meant for it. The offer waits until the whole Canvas is open.
    var isInSight: Bool { !isCovered && (isOn || isOffering && stage.kind == .canvas && !stage.focused.isClose) }
    /// How far the card reaches up from the lower edge of the window, while it stands over the bar with the views; else 0. What the app says there for a moment goes above it.
    var overTheBar: Double {
        guard isInSight else { return 0 }
        return Self.reach(of: card, over: stage.barWidth, window: stage.windowSize, inset: stage.inset)
    }
    /// What the app says for a moment (`Stage.notice`), when the card says it itself. That goes for the finished card over the bar: between it and the bar of the photo that was just
    /// changed is no room for more words. Everywhere else they stand over the bar or over the card, see `BottomBar`.
    var notice: String? { isDone && overTheBar > 0 ? stage.notice : nil }
    static func reach(of card: CGRect, over width: Double, window: CGSize, inset: Double) -> Double {
        let middle: Double = (Double(window.width) - inset) / 2, isBeside = Double(card.maxX) < middle - width / 2 || Double(card.minX) > middle + width / 2
        // At the top of the window it is in nobody's way.
        let isHigh = Double(window.height - card.maxY) > ui(46) + 20 + 40
        return card.isEmpty || isBeside || isHigh ? 0 : Double(window.height - card.minY)
    }
    /// The pages are being made, or still fly to their places.
    var isWaiting: Bool { step == .pages && !isDone && (!model.fills.isEmpty || !model.year.pages.isEmpty) }
    private var isStillFlying: Bool { (stage.placement(for: .canvas) as? CanvasPlacement)?.fills.isEmpty == false }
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
            while isStillFlying { try? await Task.sleep(for: .seconds(0.2)) }  // the month still fills itself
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
    /// The month and the double page to show things on: where the person was, or the first with enough on it, in the month they have gone to.
    private func choosePlace() {
        let all = model.year.spreads.filter { $0.month != nil }
        if all.contains(where: { $0.id == spread }) { return }
        let here = all.filter { $0.month == month }, spreads = here.isEmpty ? all : here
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
                if stage.kind == .canvas, stage.focused.isClose, let spread, spread.month != nil { follow(to: .photo, spread.month, spread) }
                else if step == .canvas, stage.kind == .canvas, !stage.isHome, let here = stage.month, model.year.month(here)?.pages.isEmpty == false {
                    // Which pages lie in the middle of the window is chance: often the last ones, with an empty side.
                    follow(to: .chapter, here, nil)
                }
            case .flow, .live, .book: if stage.kind != step.kind, let new = Step.allCases.first(where: { $0.kind == stage.kind && $0.kind != .canvas }) { self.step = new }
            default: break
            }
        }
        if !isDone, stage.drag == nil, Self.isDone(step, before, model.year), model.fills.isEmpty, tools?.typing == nil, tools?.cropping == nil {
            if step == .pages { praiseOnceSeen() } else { praise() }
        }
        if !isDone, goal != nil || !moves { thing = isAway ? nil : place() }
    }
    private func follow(to new: Step, _ month: Int?, _ spread: Spread?) {
        step = new; before = model.year
        self.month = month; self.spread = spread?.id
        choosePlace()
    }
    @ObservationIgnored private var isWatching = false
    /// The pages are in the book, but the stage still plays how the photos fly there. "These are your first pages" waits until they can be seen.
    /// In another view nothing plays, and whoever went there is not kept waiting.
    private func praiseOnceSeen() {
        if isWatching { return }
        isWatching = true
        Task { [stage] in  // it may be another one before this is over, see `Workbench`
            repeat { try? await Task.sleep(for: .seconds(0.2)) } while stage.kind == .canvas && isStillFlying
            isWatching = false
            if step == .pages, !isDone, !model.year.pages.isEmpty, model.fills.isEmpty { praise() }
        }
    }
    private func praise() {
        isDone = true
        // Nobody is interrupted in the middle of a sentence that is read aloud, or on the way to a button: "Next" goes on.
        if NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.isSwitchControlEnabled { return }
        let step = step
        Task { [stage] in
            try? await Task.sleep(for: .seconds(5))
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
            // The month needs the room while it fills itself, and the card goes to its usual place.
            if isWaiting { return nil }
            // The button lies at the right end of the row over the photos.
            guard let month = emptyMonth, let row = stage.rect(of: stage.placement.makePages(month).at) else { return nil }
            // It is as wide as its words, which are fewer in a small window. Before it is there, about its usual place.
            if let button = stage.view.pins.first(where: { $0.pin.id == "make \(month)" && !$0.host.isHidden })?.host.frame {
                // Only as high as the row: the button is higher than its words, and the light would reach over the photos.
                return CGRect(x: button.minX, y: row.minY, width: button.width, height: row.height).insetBy(dx: -8, dy: -7)
            }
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
    /// The same with larger text, where the usual bar would leave no room for the card in any window.
    static func bar(_ window: CGSize, inset: Double, width: Double, isLarge: Bool = false) -> CGRect {
        let usual = PlacedBeside.bottomBar(window)
        if inset == 0 && !isLarge || width == 0 { return usual }
        return CGRect(x: (window.width - inset - width) / 2, y: usual.minY, width: width, height: usual.height)
    }
    /// The three other views are what the step is about, so nothing steps back; their button has a ring.
    var isAboutView: Bool { step.map { $0.kind != .canvas } ?? false }
    private var openPages: CGRect? {
        let open = goal == nil ? stage.focused.spread : spread
        return onScreen(union(stage.scene.pages.filter { $0.spread == open && $0.place.opacity > 0.5 }.map(\.place.rect)))?.insetBy(dx: -8, dy: -8)
    }
    /// What the card should rather not cover.
    var avoiding: [CGRect] {
        _ = stage.sceneNumber
        guard step == .canvas || step == .pages else { return [openPages, frames[.sideBar]].compactMap { $0 } }
        // The name that is to be clicked counts like the pages.
        let name = month.flatMap { stage.rect(of: .label("month \($0)")) }
        // So does the month that fills itself: nobody should miss that.
        let filling = model.fills.keys.compactMap { stage.rect(of: .loose($0)) }
        let pages = stage.scene.pages.map { stage.camera.toScreen($0.place.rect, stage.size) }
        let others: [CGRect] = [name, frames[.sideBar]].compactMap { $0 }
        return pages + filling + others
    }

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
        if isOffering { return String(localized: "Shall we show you how to change them? It takes two minutes, and you can stop at any time. You’ll also find it in the Help menu.") }
        switch step {
        case .pages:
            if isDone { return hasLeftOut ? String(localized: "These are your first pages. Photos that look almost the same were left out and wait in the tray under the pages.") : String(localized: "These are your first pages.") }
            if isWaiting { return String(localized: "Your photos are being looked at and arranged. This takes a moment.") }
            guard let emptyMonth else { return "" }
            return [String(localized: "Click the sparkles beside \(model.year.name(emptyMonth)), and its photos are arranged for you."), size].joined(separator: "\n\n")
        case .canvas:
            var words = [String(localized: "Move with two fingers, pinch to zoom. With a mouse, drag the empty ground and turn the wheel.")]
            // A month without pages would lead out of the guide, so the card names one that has some.
            if let month { words.insert(String(localized: "Canvas shows everything at once. Click “\(model.year.name(month))” to go closer."), at: 0) }
            // Whoever has a book of their own has found the bookshelf.
            if model.year.own == nil { words.append(String(localized: "Another year, or a trip? Click “\(model.year.title)” at the top left.")) }
            return words.joined(separator: "\n\n")
        case .chapter: return String(localized: "Click a double page to open it. “Back”, at the top left, takes you out again.")
        case .photo:
            if isDone { return String(localized: "“Undo”, at the top right, takes it back.") }
            if tools?.cropping != nil { return String(localized: "Drag the photo in its frame. Press Return when it looks right.") }
            if tools?.open == .photos { return String(localized: "Click the photo you would rather have.") }
            if stage.focused.photo != nil { return String(localized: "Click “Replace”, or drag the photo onto another one.") }
            return String(localized: "Click any photo on these two pages.")
        case .title:
            if isDone { return stage.shop.extras.allowsCaptions(in: model.year) ? String(localized: "Pages can have a title, a text, and words under each photo.") : String(localized: "Pages can have a title and a text. Words under your photos are an extra.") }
            if let field = tools?.typing { return field.isShort ? String(localized: "Type a few words, then press Return.") : String(localized: "Type what you like, then click beside the pages.") }
            if tools?.open == .text {
                if case .title = tools?.field, let field = tools?.field, tools?.string(field).isEmpty == true { return String(localized: "Click “Add Title” in the side bar, then type.") }
                return String(localized: "Click the words in the side bar, then type.")
            }
            return String(localized: "Click “Text” at the right.")
        case .flow: return String(localized: "One row after the other, from beginning to end. Scroll to move through it.")
        case .live: return String(localized: "All your photos stand beside the open book. Click one without a sign, and it is on the page. A small book means it is already in: a click shows where.")
        case .book: return String(localized: "Turn the pages as in the printed book: drag a corner, or press the arrow keys.")
        case .print:
            let isYear = model.year.own == nil, rest = model.empty.count
            // As long as nobody chose a printer, the book is made for one only in the meantime, and the first click on Print asks for it.
            let files: String = stage.desk.lacksPrinter ? String(localized: "Click the number of pages at the top right to choose a printer and a size, and to see what is missing. “Print”, beside it, then makes the files.")
                : String(localized: "“Print” makes the files for the printer: \(stage.desk.product.printer). Click the number of pages beside it to see what is missing, or to choose another printer or size.")
            var words: [String] = [files, String(localized: "You’ll find this guide in the Help menu.")]
            if rest > 1 { words.insert(isYear ? String(localized: "“All Pages”, at the top, makes the pages of all other months at once.") : String(localized: "“All Pages”, at the top, makes the pages of all other chapters at once."), at: 0) }
            else if rest == 1 { words.insert(isYear ? String(localized: "Make the pages of the other months the same way.") : String(localized: "Make the pages of the other chapters the same way."), at: 0) }
            return words.joined(separator: "\n\n")
        case nil: return ""
        }
    }
    /// What the book is made for. Before the first page is the best moment to change it: "Size" stands in the bar only until then.
    private var size: String {
        let product = stage.desk.product
        if stage.desk.lacksPrinter {
            return switch product.shape {
            case .square: String(localized: "Your book is square. “Size”, at the top right, chooses another shape or a printer.")
            case .landscape: String(localized: "Your book is landscape. “Size”, at the top right, chooses another shape or a printer.")
            case .portrait: String(localized: "Your book is portrait. “Size”, at the top right, chooses another shape or a printer.")
            }
        }
        return switch product.shape {
        case .square: String(localized: "Your book is square, for \(product.printer). “Size”, at the top right, chooses another shape or printer.")
        case .landscape: String(localized: "Your book is landscape, for \(product.printer). “Size”, at the top right, chooses another shape or printer.")
        case .portrait: String(localized: "Your book is portrait, for \(product.printer). “Size”, at the top right, chooses another shape or printer.")
        }
    }
    private var hasLeftOut: Bool { model.lastFill?.events.contains { if case .leftOut = $0 { true } else { false } } ?? false }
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
                let bar = Guide.bar(stage.window, inset: stage.inset, width: stage.barWidth, isLarge: Reading.shared.isLarge), inside = Guide.inside(stage.window), gap: Double = stage.inset > 0 ? 9 : 16
                PlacedBeside(thing: guide.isBesideThing ? guide.thing! : bar, sides: guide.isBesideThing ? Guide.sides : Guide.places(for: guide.step, bar: bar, inside: inside, gap: gap, card: Guide.cardWidth), window: stage.window,
                             gap: gap, avoiding: guide.avoiding, inside: inside, bar: bar) {
                    GuideCard(guide: guide).accessibilityFocused($isRead)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { guide.card = $0 }
                }
                .id(guide.title + guide.text).transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.3), value: guide.title + guide.text)
        .animation(.smooth(duration: 0.3), value: guide.thing)
        .animation(.smooth(duration: 0.3), value: guide.notice)
        .animation(.smooth(duration: 0.3), value: stage.isMoving)
        .animation(.smooth(duration: 0.3), value: isShown || offers)
        .onChange(of: guide.now) { guide.look() }
        .onChange(of: stage.model.fills.isEmpty) { if stage.model.fills.isEmpty { guide.offer() } }
        .onChange(of: guide.title + guide.text) {
            if isShown || offers { AccessibilityNotification.Announcement(guide.title + " " + guide.text).post() }
            // New words are a new card: whoever was reading the old one goes on in this one.
            if isRead { isRead = false; Task { isRead = guide.isOn } }
        }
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
            if let notice = guide.notice { Text(verbatim: notice).font(.ui(size: 13)).foregroundStyle(.secondary).padding(.top, 6).transition(.opacity) }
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
        .frame(width: Guide.cardWidth)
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
