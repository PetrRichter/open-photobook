import AppKit
import BookCore
import SwiftUI

/// The tools' part in the stage: they lay over the scene what is not in the book yet, and get clicks and keys first.
@MainActor protocol StageTools: AnyObject {
    /// The scene with whatever is being tried on. Called for every scene, so it must be quick when there is nothing.
    func laid(over scene: StageScene) -> StageScene
    /// True when the click or key was theirs.
    func click(_ hit: Hit?, at point: CGPoint, count: Int) -> Bool
    func key(_ event: NSEvent) -> Bool
    /// One step back was theirs.
    func back() -> Bool
    /// Something else comes now: what is typed or cropped is kept, and ends.
    func finish()
    /// The page they work on, where it has to be told from the one beside it.
    var markedPage: UUID? { get }
}

/// The one place where the year is shown. It holds the camera and what the user looks at, asks the current `Placement` where things
/// are, and lets `StageView` move them there. Book changes go through the model, never through here.
@MainActor @Observable final class Stage {
    let model: BookModel
    @ObservationIgnored let view: StageView
    @ObservationIgnored let pictures: Pictures

    private(set) var kind = ViewKind.canvas
    /// The spread under the eye and what is selected; the same in every view.
    private(set) var focused = Focused()
    /// Flow's way from photos (0) to pages (1) or to the wall (-1), for its control.
    private(set) var morph = 1.0
    /// Where the user is, in words.
    /// `short` is the detail without the trip's name, for where that has no room: three letters of it say nothing.
    private(set) var whereabouts = (title: "", detail: "", short: "")
    /// Everything is in view, so there is nothing to go back to.
    private(set) var isHome = true
    /// The top bar offers the way back. The whole year has none, and there the title opens the bookshelf; the top of a scrolled view is not the whole year.
    private(set) var hasBack = false
    /// The pointer rests and nothing is selected: only the book shows.
    var isQuiet = false
    /// The pointer rests on this view's button, which then says what the view is for.
    var pointedView: ViewKind?
    /// How wide the view switch is, with the view's own controls beside it: the tray ends before it.
    var barWidth = 0.0
    /// The photo that is being dragged.
    @ObservationIgnored var drag: Drag? { didSet { carry() } }
    /// A photo out of the side bar, while the pointer is still over it: the glass would hide the one on the stage, so the tools show it above.
    private(set) var carried: Carried?
    struct Carried: Equatable { let photo: Photo, point: CGPoint, size: CGSize }
    /// The print check.
    @ObservationIgnored private(set) lazy var desk = PrintDesk(self)
    /// The book menu's sheet.
    @ObservationIgnored private(set) lazy var shelf = BookShelf(self)
    /// The extras of the App Store version.
    @ObservationIgnored let shop: Shop
    /// The question how many pages.
    @ObservationIgnored private(set) lazy var wish = PageWish(self)
    /// What a person sees who opens the app for the first time, or has no photos to show.
    @ObservationIgnored private(set) lazy var intro = Intro(self)
    /// The tour that explains the app.
    @ObservationIgnored private(set) lazy var guide = Guide(self)
    /// Set once by the tools.
    var tools: StageTools?
    /// The intro, the bookshelf, a question about a book or its pages, or the offer lies over the book: no key and no command reaches it meanwhile. The
    /// print panel is none of them, it stands beside a book that can be worked on.
    var bookWaits: Bool { intro.scene != nil || shelf.isOpen || shelf.isAsking || shop.isOpen || wish.isOpen || asksForPage }
    /// View > Go to Page asks for a number.
    var asksForPage = false
    /// What was typed there.
    var wantedPage = ""
    func askForPage() { tools?.finish(); wantedPage = ""; asksForPage = true }
    /// One line for a moment, over the bar at the bottom: why nothing has changed just now, what has and cannot be seen here, or what else is worth knowing.
    private(set) var notice: String?
    @ObservationIgnored private var notices = 0
    private func tell(_ words: String, for seconds: Double) {
        notice = words; notices += 1
        say(words)
        let mine = notices
        Task { try? await Task.sleep(for: .seconds(seconds)); if mine == notices { notice = nil } }
    }
    /// What the book has to say, longer, for it comes when nobody waits for it.
    func inform(_ words: String) { tell(words, for: 8) }
    /// The pages of a month that is being made take nothing: they are about to be replaced.
    func refuse() {
        NSSound.beep()
        tell(String(localized: "These pages are being made. A moment, please."), for: 2.5)
    }
    /// The cover does not change with the pages, so a photo that has just left them may still be on it. True when that was so and has been said.
    @discardableResult func tellOfCover(since before: YearBook) -> Bool {
        guard model.year.keepsOnCover(since: before) else { return false }
        tell(String(localized: "The photo from the cover is in the tray, and still on the cover."), for: 4)
        return true
    }
    func closePanels() { shop.close(); wish.close(); shelf.close(); desk.close() }
    /// A panel is gone: the book has the keys again, unless another panel or a text has taken them by then.
    /// Not at once: without animation this is asked for in the middle of SwiftUI's update, and the window would stay as it is.
    func takeKeysBack() {
        Task {
            if desk.panel != nil || shop.isOpen || wish.isOpen || shelf.hasForm || (tools as? Tools)?.typing != nil { return }
            view.window?.makeFirstResponder(view)
        }
    }
    /// The camera moves, or everything glides to another view: controls at the things themselves wait until it is over.
    private(set) var isMoving = false
    /// Counts scenes that differ by more than the camera, so that controls can follow.
    private(set) var sceneNumber = 0

    @ObservationIgnored var camera = Camera() { didSet { if camera != oldValue { cameraMoved = true; wake() } } }
    @ObservationIgnored private(set) var scene = StageScene()
    @ObservationIgnored private var placements: [ViewKind: Placement] = [:]
    var placement: Placement { placement(for: kind) }
    func placement(for kind: ViewKind) -> Placement { placements[kind]! }
    /// The part of the window the book has to itself, from its top left corner.
    var size: CGSize { CGSize(width: window.width - inset, height: window.height) }
    var window: CGSize { view.bounds.size }
    /// `window` for SwiftUI, which does not notice when the size of a view changes: whatever takes another form in a small window asks this one.
    private(set) var windowSize = CGSize.zero
    /// How wide `size` is, for SwiftUI.
    var roomWidth: Double { Double(windowSize.width) - inset }
    /// What the open side bar takes at the right edge.
    private(set) var inset = 0.0
    @ObservationIgnored private var wantedInset = 0.0

    // How the camera moves by itself.
    @ObservationIgnored private var flight: (path: Flight, time: Double, level: Bool)?
    @ObservationIgnored private var flightGoal = Goal.all
    @ObservationIgnored private var zooming: (goal: Double, point: CGPoint, rate: Double)?
    @ObservationIgnored private var speed = CGSize.zero
    @ObservationIgnored private var gliding = CGSize.zero
    /// Seconds since the last touch; the camera only settles once the hand is off.
    @ObservationIgnored var idle = 1.0
    @ObservationIgnored var isHeld = false
    @ObservationIgnored private var cameraMoved = true
    @ObservationIgnored private var sceneIsOld = true
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var looseSpots: [Int: CGRect] = [:]
    @ObservationIgnored private var hovering = false

    /// `settings` keep the double page every book was left at; a test has its own, or none.
    init(model: BookModel, cashier: Cashier? = nil, settings: UserDefaults? = nil) {
        shop = Shop(cashier)
        self.model = model
        self.settings = settings
        pictures = Pictures(library: model.library)
        view = StageView(pictures: pictures)
        pictures.missed = { [weak model] in model?.missedPicture() }
        taken = (model.year, model.loose)
        for kind in ViewKind.allCases { placements[kind] = kind.makePlacement() }
        view.stage = self
        for placement in placements.values { placement.join(self) }
        model.refuses = { [weak self] in self?.refuse() }
        model.informs = { [weak self] in self?.inform($0) }
        model.wentBack = { [weak self] in self?.notice = nil; self?.showChange(since: $0) }
        watch()
    }

    /// The year as it shows: while a photo is dragged, the book before the drag; its preview is laid over the scene.
    var year: YearBook { drag?.base ?? taken.year }
    var loose: [Int: [Photo]] { taken.loose }
    /// The model's book as of the last `refresh`, so that the camera and the scene never look at different books.
    @ObservationIgnored private var taken: (year: YearBook, loose: [Int: [Photo]])
    /// `year.spreads`, which is worked out anew at every call.
    private var spreads: [Spread] {
        if let known = knownSpreads, known.year == year { return known.spreads }
        knownSpreads = (year, year.spreads)
        return knownSpreads!.spreads
    }
    @ObservationIgnored private var knownSpreads: (year: YearBook, spreads: [Spread])?
    var reduceMotion: Bool { isCalm ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Set by a check or a test to try what people see who asked macOS for less motion, or who did not; nil asks macOS.
    @ObservationIgnored var isCalm: Bool?
    func wake() { view.wake() }
    /// A view changed something of its own: what it moves springs there, or, with `again`, goes straight there and is asked again in the next frame.
    func changed() { sceneIsOld = true; wake() }
    func again() { cameraMoved = true; goesOn = true; wake() }
    @ObservationIgnored private var goesOn = false
    /// What is to be done where the camera is on its way to, asked in every frame until it is done; see `arrive`. Any other way taken meanwhile forgets it.
    @ObservationIgnored var arrival: (time: Double, act: (Double) -> Bool)?
    func fade() { view.fade() }
    /// The view shows something else now: with springs, or at once for what follows a hand.
    func redraw(springing: Bool) { if springing { sceneIsOld = true } else { cameraMoved = true }; wake() }
    var isFlying: Bool { flight != nil }
    /// How often the camera was sent somewhere.
    @ObservationIgnored private(set) var goes = 0
    /// Where the pointer rests, unless something moves under it or a hand is at work.
    var pointsAt: CGPoint? { hovering && drag == nil && !isHeld && zooming == nil && flight == nil ? view.pointer : nil }

    private func watch() {
        withObservationTracking { _ = model.years; _ = model.year; _ = model.loose; _ = model.late; _ = model.arrivals; _ = model.fills.count } onChange: { [weak self] in
            Task { @MainActor in self?.watch(); self?.refresh() }
        }
    }

    /// What the tools lay over the scene is different now. What follows a hand goes straight there, the rest springs.
    func toolsChanged(followingHand: Bool = false) { followsHand = followingHand && (followsHand || !sceneIsOld); sceneIsOld = true; wake() }
    @ObservationIgnored private var followsHand = false
    @ObservationIgnored private var changesView = false
    /// Nothing moves any more.
    func rested() { changesView = false; if isMoving { isMoving = false }; remember() }

    /// Somebody comes back to the app, perhaps from Apple Photos or the Finder, with other photos and albums than before.
    func lookAgain() async {
        guard intro.scene == nil else { return }
        let before = model.arrivals, edited = await model.refresh()
        if model.arrivals != before { shelf.lookAgain(edited) }
        if edited.isEmpty { return }
        pictures.forget(edited)
        (tools as? Tools)?.forget(edited)
        for turner in view.turners { (turner as? BookTurner)?.small?.forget(edited) }
        view.picturesChanged = true
        wake()
    }

    // MARK: The book changed

    /// Takes over the book as it is now. What is in the middle of the window stays there, everything else moves to its new place.
    func refresh() {
        guard hasStarted else { return resized() }
        guard size.width > 1 else { return }
        if taken.year.year != model.year.year { lastSpread = remembered }
        let before = taken
        taken = (model.year, model.loose); hasTurned = false
        if let old = drag?.base, old != model.year {
            drag?.base = model.year
            // When only a photo's subject was found, a hand that holds still must not lose its goal.
            if model.year.isLike(old), let now = drag, let goal = now.goal { drag?.preview = now.previewed(dropping: goal) } else { drag?.preview = nil; drag?.goal = nil }
        }
        placement.bookChanged(on: self)
        _ = placement.play(0, stage: self)
        sceneIsOld = false
        let old = scene, wasHome = flight == nil ? isHome : flightGoal == .all
        var held = middle(of: old)
        // The tray of a month that changed is laid anew: a photo in it is nothing to hold on to, the month's name stays where it is.
        if kind == .canvas, case .photo(let id)? = held?.anchor, case .loose(let month)? = old.photos.first(where: { $0.id == id })?.home {
            let pages: [UUID] = before.year.month(month)?.pages.map(\.id) ?? [], newPages: [UUID] = year.month(month)?.pages.map(\.id) ?? []
            let tray: [String] = before.loose[month]?.map(\.id) ?? [], newTray: [String] = loose[month]?.map(\.id) ?? []
            if pages != newPages || tray != newTray {
                let name = Anchor.label("month \(month)")
                held = position(name, in: old).map { (anchor: name, at: $0) }
            }
        }
        scene = makeScene()
        var moved = camera
        if !wasHome || kind == .flow, kind != .live, !showsYear, let held, let now = position(held.anchor, in: scene) { moved.x += now.x - held.at.x; moved.y += now.y - held.at.y }
        if moved != camera {
            if kind == .flow { moved.x = camera.x }
            view.rebase(from: camera, to: moved, size)
            if let flight { self.flight = (Flight(from: moved, to: flight.path.to, size: size), 0, flight.level) }
            camera = moved
        }
        view.show(scene, moving: .arriving)
        if wasHome, kind == .canvas, placement.camera(for: .all, year, loose: loose, size: size, from: camera) != flight?.path.to ?? camera { fly(to: .all) }
        sceneChanged()
        updateWhereabouts()
        if flight != nil {
            // An undo may take away the pages the camera is still on its way to.
            if case .spread(let id) = flightGoal, !spreads.contains(where: { $0.id == id }) { leaveEmptyPlace(of: old.pages.first { $0.spread == id }?.month) }
        } else if !wasHome, case .page(let id)? = held?.anchor {
            let was = old.pages.first { $0.id == id }
            if let now = page(id) {
                // Left became right, or the other way round: the camera went along with the page, and stands on the outer edge of its double page.
                if kind == .canvas, focused.isClose, drag == nil, now.side != was?.side { hasTurned = true; fly(to: .spread(now.spread)) }
            } else { leaveEmptyPlace(of: was?.month) }
        }
    }
    /// The last `refresh` moved the camera only to put the open pages back into the middle.
    @ObservationIgnored private var hasTurned = false

    /// The pages in the middle of the window, or where the camera is going, are gone, for example with an undo. Where nothing took their place the camera goes to
    /// what is left of their month.
    private func leaveEmptyPlace(of month: Int?) {
        guard kind == .canvas, drag == nil, let month else { return }
        let isClose = flight != nil || focused.isClose, there = flight?.path.to ?? camera
        let middle = there.visible(size).scaled(1 / 3), last = spreads.last { $0.month == month }
        let hasPages = scene.pages.contains { $0.place.rect.intersects(middle) }, hasPhotos = scene.photos.contains { $0.home.isLoose && $0.place.rect.intersects(middle) }
        // Close up only pages will do: a few loose photos, large and blurred, are no place to be.
        if hasPages || hasPhotos && (last == nil || !isClose) { return }
        select(nil, page: nil)
        fly(to: isClose ? last.map { .spread($0.id) } ?? .month(month) : .month(month))
    }

    /// After a step back or forward. Whoever has pages open and would see nothing of it is taken to where it is; far out it is in sight anyway.
    private func showChange(since old: YearBook) {
        guard hasStarted, drag == nil, !showsYear else { return }
        var going: UUID? = if flight != nil, case .spread(let id) = flightGoal { id } else { nil }
        guard kind != .canvas || focused.isClose || going != nil else { return }
        let before = goes
        refresh()
        if goes != before, !hasTurned { return }  // the pages that were open are gone, and it is on its way already
        if hasTurned, flight != nil, case .spread(let id) = flightGoal { going = id }
        look()
        let changed = year.changedPlaces(since: old), all = spreads
        let open = focused.isAtBack ? all[0].id : going ?? focused.spread, month = all.first { $0.id == open }?.month
        if changed.spreads.contains(where: { $0 == open || kind == .flow && isInSight($0) }) { return }
        if let month, changed.months.contains(month) { return }
        if let spread = changed.spreads.first { fly(to: .spread(spread)) } else if let month = changed.months.first { fly(to: .month(month)) }
    }

    /// The page or loose photo nearest to the middle of the window.
    private func middle(of scene: StageScene) -> (anchor: Anchor, at: CGPoint)? {
        let eye = CGPoint(x: camera.x, y: camera.y)
        func far(_ r: CGRect) -> Double { hypot(r.midX - eye.x, r.midY - eye.y) }
        let page = scene.pages.filter { $0.place.opacity > 0.5 || kind == .flow }.min { far($0.place.rect) < far($1.place.rect) }
        // The open pages, not a photo of the tray that lies nearer: it may be the one that has just joined them.
        if focused.isClose, let page, page.spread == focused.spread { return (.page(page.id), page.place.rect.middle) }
        let photo = scene.photos.filter(\.home.isLoose).min { far($0.place.rect) < far($1.place.rect) }
        if let page, photo.map({ far(page.place.rect) <= far($0.place.rect) }) ?? true { return (.page(page.id), page.place.rect.middle) }
        return photo.map { (.photo($0.id), $0.place.rect.middle) }
    }
    private func position(_ anchor: Anchor, in scene: StageScene) -> CGPoint? {
        switch anchor {
        case .page(let id): scene.pages.first { $0.id == id }?.place.rect.middle
        case .photo(let id): scene.photos.first { $0.id == id }?.place.rect.middle
        // Its lower edge: a name may get larger or smaller when its month has pages.
        case .label(let id): scene.labels.first { $0.id == id }.map { CGPoint(x: $0.place.rect.minX, y: $0.place.rect.maxY) }
        default: nil
        }
    }

    private func makeScene() -> StageScene {
        var base = placement.staged(placement.scene(year, loose: loose, camera: camera, size: size, focus: focused), stage: self)
        if let tools { base = tools.laid(over: base) }
        // A photo from the side bar that is nowhere on the stage yet.
        if let drag, !base.photos.contains(where: { $0.id == drag.id }) { base.photos.append(drag.start.photos.first { $0.id == drag.id } ?? drag.new) }
        return drag.map { $0.laid(over: base, leavesUnseen: kind == .flow) } ?? base
    }

    /// The window has a size, or another one.
    func resized() {
        if windowSize != window { windowSize = window }
        _ = fitInset()
        guard size.width > 1, size.height > 1, model.years != nil, !model.isEmpty else { return }
        if !hasStarted {
            hasStarted = true
            taken = (model.year, model.loose)
            lastSpread = remembered
            camera = placement.camera(for: .all, year, loose: loose, size: size, from: camera)
            scene = makeScene()
            view.show(scene, moving: .none)
            fade()
            view.open()
            updateWhereabouts()
        } else {
            // A window that grows to the full screen has many sizes in a row: a flight ends where it was going, and the next size starts from there.
            let isGoing = flight != nil, goal: Goal = isGoing ? flightGoal : isHome ? .all : focused.isClose ? focused.spread.map { .spread($0) } ?? .all : focused.spread.map { .around($0) } ?? .all
            if isGoing || kind != .canvas || isHome || focused.isClose { camera = placement.camera(for: goal, year, loose: loose, size: size, from: camera) }
            flight = nil
            look()
            scene = makeScene()
            view.show(scene, moving: .none)
        }
        sceneChanged()
        wake()
    }

    /// The side bar opens or closes: everything glides to its place in the room that is left.
    func makeRoom(_ new: Double) {
        wantedInset = new
        let old = size
        guard hasStarted, fitInset() else { return }
        let isGoing = flight != nil, goal: Goal = isGoing ? flightGoal : isHome ? .all : focused.isClose ? focused.spread.map { .spread($0) } ?? .all : focused.spread.map { .around($0) } ?? .all
        stop()
        // The same picture, counted from the middle of the new room.
        var from = camera
        from.x += (size.width - old.width) / 2 / camera.zoom
        camera = isGoing || kind != .canvas || isHome || focused.isClose ? placement.camera(for: goal, year, loose: loose, size: size, from: from) : from
        view.rebase(from: from, to: camera, size)
        look()
        scene = makeScene()
        view.show(scene, moving: .makingRoom)
        changesView = true; isMoving = true
        sceneChanged()
        idle = 1
        wake()
    }
    /// The app's own words and buttons have another size now.
    func grew() { if wantedInset > 0 { wantedInset = Rail.openRoom(in: self) }; resized() }
    /// A narrow window keeps some room for the book. False when nothing changes.
    private func fitInset() -> Bool {
        let new = min(wantedInset, max(window.width - 460, 0))
        if new == inset { return false }
        inset = new
        (placement(for: .canvas) as? CanvasPlacement)?.inset = new
        (placement(for: .flow) as? FlowPlacement)?.hasOpenBar = new > 0
        return true
    }

    // MARK: Going places

    func fly(to goal: Goal) {
        goes += 1; arrival = nil
        view.finishOpening()
        if goal != .all, focused.photo != nil { focused.photo = nil }
        if placement.go(to: goal, stage: self) { return }
        let to = placement.camera(for: goal, year, loose: loose, size: size, from: camera)
        stop()
        if kind == .live, let id = switch goal { case .all: spreads.first?.id; case .month(let month): spreads.first(where: { $0.month == month })?.id; case .spread(let id), .around(let id): id } { open(id) }
        if case .spread(let id) = goal { focused.spread = id }
        if reduceMotion {
            fade(); camera = to
            // It is there already, and whoever asks before the next frame must hear so: the side bar would make its room around the place that was left.
            if hasStarted { look() }
            return
        }
        flight = (Flight(from: camera, to: to, size: size), 0, kind != .canvas)
        flightGoal = goal
        idle = 1
        wake()
    }
    /// The whole book in the window. Only Canvas and Flow's wall can show it.
    func showWhole() {
        switch kind {
        case .canvas: fly(to: .all)
        case .flow: view.finishOpening(); (placement as? FlowPlacement)?.morph(to: -1, stage: self)
        case .live, .book: showCanvas(whole: true)
        }
    }
    func showCanvas(whole: Bool) {
        show(.canvas)
        guard whole, kind == .canvas else { return }
        // At once, not in a flight: fingers that still pinch would stop it halfway.
        let from = camera, to = placement.camera(for: .all, year, loose: loose, size: size, from: from)
        view.rebase(from: from, to: to, size)
        camera = to
        look()
    }
    /// Another spread is under the eye, for views where it does not follow from the camera.
    func open(_ spread: UUID, isAtBack: Bool = false) {
        focused.spread = spread; focused.photo = nil; focused.page = nil; focused.isAtBack = isAtBack
        if !isChanging { lastSpread = spread }
        sceneIsOld = true
        updateWhereabouts(); wake()
    }
    /// The next spread, or one before.
    func step(_ step: Int) {
        if placement.step(step, stage: self) { return }
        let all = year.spreads
        guard let at = all.firstIndex(where: { $0.id == focused.spread }) else { return fly(to: .spread(all[0].id)) }
        let next = kind == .canvas && !focused.isClose ? at : min(max(at + step, 0), all.count - 1)
        focused.photo = nil
        if all[next].id != focused.spread { focused.page = nil }
        if kind == .book || kind == .live { focused.spread = all[next].id; sceneIsOld = true; updateWhereabouts(); wake() } else { fly(to: .spread(all[next].id)) }
    }
    func back() {
        if drag != nil { return cancelDrag() }
        if placement.isCarrying { return placement.putDown(isDropped: false, stage: self) }
        if shop.isOpen { return shop.close() }
        if wish.isOpen { return wish.close() }
        if shelf.isOpen { return shelf.close() }
        if desk.back() { return }
        if intro.closeHint() || tools?.back() == true { return }
        if focused.photo != nil || focused.page != nil && focused.isClose && kind != .canvas { return select(nil, page: nil) }
        placement.back(stage: self)
    }

    /// Another view of the same book: everything glides from where it is on screen to its new place, and the spread under the eye stays there.
    func show(_ new: ViewKind) {
        guard new != kind, hasStarted else { return }
        view.finishOpening()
        if drag != nil { cancelDrag() }
        placement.putDown(isDropped: false, stage: self)
        while placement.skip(nil, stage: self) {}
        let spreads = year.spreads, wasHome = isHome, empty = emptyMonth
        // From the whole year, go to where the user was last, or to the first filled month.
        var spread = focused.spread
        if kind == .canvas, wasHome { spread = lastSpread }
        if !spreads.contains(where: { $0.id == spread }) { spread = nil }
        let goal = spread ?? spreads.first { $0.month != nil }?.id ?? spreads[0].id
        let from = camera
        stop()
        placement.leave(self)
        kind = new
        placement.appear(on: self)
        // What is selected stays so; back and spine lie open only for the tools of the view that is left.
        let kept = goal == focused.spread && focused.page.flatMap { year.page($0) } != nil ? focused : Focused()
        focused = Focused(spread: goal, page: kept.page, photo: kept.photo, isClose: new != .canvas)
        // A month without pages has no spread to go to, so it is found by itself.
        camera = placement.camera(for: empty.map { .month($0) } ?? (new == .canvas ? .around(goal) : .spread(goal)), year, loose: loose, size: size, from: Camera(morph: 1))
        if empty != nil { (placement as? LivePlacement)?.stay(with: goal) }
        view.rebase(from: from, to: camera, size)
        look()
        scene = makeScene()
        view.show(scene, moving: .gliding)
        changesView = true; isMoving = true
        sceneChanged()
        updateWhereabouts()  // `look` compares with what was just set, and finds nothing new
        if reduceMotion { fade() }
        idle = 1
        wake()
    }
    /// Where the user last was, close enough to see it.
    @ObservationIgnored private var lastSpread: UUID?
    @ObservationIgnored private let settings: UserDefaults?
    @ObservationIgnored private var kept: (book: Int, spread: UUID)?
    /// Another book is being opened: what is under the eye meanwhile is not where anybody was.
    @ObservationIgnored private var isChanging = false
    static let places = "lastPages"
    /// Where the open book was left, also before the app was started again. The page may be gone since.
    private var remembered: UUID? { (settings?.dictionary(forKey: Self.places)?[String(model.year.year)] as? String).flatMap { UUID(uuidString: $0) } }
    private func remember() {
        guard let settings, !isChanging, let lastSpread, year.year == model.year.year, kept?.book != year.year || kept?.spread != lastSpread, spreads.contains(where: { $0.id == lastSpread }) else { return }
        kept = (year.year, lastSpread)
        var all = settings.dictionary(forKey: Self.places) ?? [:]
        all[String(year.year)] = lastSpread.uuidString
        settings.set(all, forKey: Self.places)
    }

    func select(_ photo: PhotoID?, page: UUID?) {
        var new = focused
        new.photo = photo; new.page = page
        if new != focused { focused = new; wake() }
    }

    // MARK: Moving the camera by hand

    /// Everything that moves by itself stops as soon as a hand is on it.
    func stop() { flight = nil; zooming = nil; speed = .zero; gliding = .zero; arrival = nil }

    func pan(by d: CGSize) {
        flight = nil; zooming = nil; gliding = .zero; idle = 0
        camera.x -= d.width / camera.zoom; camera.y -= d.height / camera.zoom
    }
    /// For wheels that turn in steps.
    func glide(by d: CGSize) { flight = nil; speed = .zero; gliding.width += d.width; gliding.height += d.height; idle = 0; wake() }
    func throwCamera(_ velocity: CGSize) { speed = CGSize(width: clamp(velocity.width, -4000, 4000), height: clamp(velocity.height, -4000, 4000)); wake() }

    /// Zooms towards the point under the pointer; a little soft, with a rubber band at both ends.
    func zoom(by amount: Double, at point: CGPoint, within limits: ClosedRange<Double>, quickly: Bool) {
        flight = nil; speed = .zero; idle = 0
        var goal = log(zooming?.goal ?? camera.zoom), d = amount
        let low = log(limits.lowerBound), high = log(limits.upperBound)
        if goal < low, d < 0 { d *= exp((goal - low) * 9) * 0.4 }
        if goal > high, d > 0 { d *= 0.15 }
        goal += d
        zooming = (exp(goal), point, quickly ? 0.035 : 0.075)
        self.limits = limits
        wake()
    }
    @ObservationIgnored private var limits = 0.01...100.0

    func zoomStep(_ amount: Double) { if placement.zoomStep(amount, stage: self) { return }; zoom(by: amount, at: CGPoint(x: size.width / 2, y: size.height / 2), within: limits.lowerBound < 0.02 ? camera.zoom...camera.zoom * 8 : limits, quickly: false) }

    // MARK: One frame

    /// Moves everything on by `dt`; false when nothing moves any more.
    func advance(_ dt: Double) -> Bool {
        guard hasStarted else { return false }
        idle += dt; goesOn = false
        let before = camera
        if var now = flight {
            now.time += dt
            var next = now.path.camera(at: now.time)
            if now.level {  // Flow keeps its size: straight there
                let part = now.time >= now.path.duration ? 1 : Flight.velvet(now.time / now.path.duration)
                next.x = mix(now.path.from.x, now.path.to.x, part); next.y = mix(now.path.from.y, now.path.to.y, part); next.zoom = mix(now.path.from.zoom, now.path.to.zoom, part)
            }
            camera = next
            flight = now.time >= now.path.duration ? nil : now
        }
        if var now = zooming {
            if idle > 0.09 { now.goal *= pow(clamp(now.goal, limits.lowerBound, limits.upperBound) / now.goal, approach(0.1, dt)) }
            camera = camera.zoomed(to: camera.zoom * pow(now.goal / camera.zoom, approach(now.rate, dt)), at: now.point, size)
            zooming = abs(log(now.goal / camera.zoom)) < 0.0004 && idle > 0.3 ? nil : now
        }
        if speed != .zero {
            camera.x -= speed.width * dt / camera.zoom; camera.y -= speed.height * dt / camera.zoom
            let left = exp(-dt / 0.32)
            speed.width *= left; speed.height *= left
            if hypot(speed.width, speed.height) < 4 { speed = .zero }
        }
        if gliding != .zero {
            let e = approach(0.07, dt)
            camera.x -= gliding.width * e / camera.zoom; camera.y -= gliding.height * e / camera.zoom
            gliding.width *= 1 - e; gliding.height *= 1 - e
            if hypot(gliding.width, gliding.height) < 0.3 { gliding = .zero }
        }
        if let drag, let push = Drag.push(at: drag.point, size, kind) { camera.x += push.width * dt / camera.zoom; camera.y += push.height * dt / camera.zoom; moveDrag(to: drag.point) }
        camera = placement.settle(camera, content: scene.content, size: size, isFree: flight == nil && !isHeld && drag == nil && idle > 0.12, dt: dt)
        // Seen twice, just after the start, cause unknown: an endless zoom, and drawing with it ends the app.
        if !(camera.x + camera.y + camera.zoom).isFinite {
            #if CHECKS
            print("the camera got lost:", camera, "before:", before, "flight:", flight as Any, "zooming:", zooming as Any, "content:", scene.content, size)
            #endif
            camera = before; flight = nil; zooming = nil; speed = .zero; gliding = .zero
        }

        look()
        goOnArriving(dt)
        let plays = placement.play(dt, stage: self)
        if sceneIsOld || cameraMoved {
            let isNew = sceneIsOld, isHandheld = followsHand
            sceneIsOld = false; cameraMoved = false; followsHand = false
            scene = makeScene()
            view.show(scene, moving: isNew && !isHandheld ? .quickly : .none)
            if isNew, !isHandheld { sceneChanged() }
        }
        if camera.morph != morph { morph = camera.morph }
        let isStill = abs(camera.x - before.x) * camera.zoom < 0.01 && abs(camera.y - before.y) * camera.zoom < 0.01 && abs(camera.zoom / before.zoom - 1) < 1e-5
            && camera.morph == before.morph && camera.rows == before.rows
        let flies = !isStill || flight != nil || zooming != nil || speed != .zero || gliding != .zero || idle < 0.2
        if flies || changesView, !isMoving { isMoving = true } else if !flies, !changesView, isMoving { isMoving = false }
        return flies || plays || drag != nil || goesOn || arrival != nil
    }

    /// Finds out what is under the eye now.
    private func look() {
        var new = focused
        if let eye = placement.underTheEye(year, loose: loose, camera: camera, size: size) {
            new.spread = eye.spread; new.isClose = eye.isClose
            // A page the camera is on its way to is selected already.
            let isAwaited = flight != nil && page(focused.page).map { flightGoal == .spread($0.spread) } ?? false
            if !eye.isClose { if !isAwaited { new.page = nil }; if kind == .canvas { new.photo = nil } }
            if new.spread != focused.spread, focused.isClose, kind == .canvas {
                new.photo = nil
                // The commands work on the selected page, so it is never one that was left behind.
                if !isAwaited, page(new.page)?.spread != new.spread { new.page = nil }
            }
        }
        // A spread that is pressed stays up until it is clear what the hand wants.
        new.hoveredSpread = isHeld && !cameraMoved && !placement.isCarrying ? focused.hoveredSpread : pointsAt.flatMap { placement.spread(at: camera.toSpace($0, size), camera: camera) }
        // While the wall makes room for new pages and the camera follows, the whole year is still what is shown.
        let follows = isHome && flight != nil && flightGoal == .all
        let home = placement.camera(for: .all, year, loose: loose, size: size, from: camera), atHome = follows || (kind == .canvas ? camera.zoom < home.zoom * 1.1 : camera.y < home.y + 40)
        if atHome != isHome { isHome = atHome }
        if hasBack == showsYear { hasBack = !showsYear }
        // On the way out of the pages the camera passes others.
        let isLeaving = kind == .canvas && flight != nil && flightGoal == .all
        if !atHome || kind != .canvas, !isLeaving, !isChanging { lastSpread = new.spread }
        if new != focused {
            let isSame = new.spread == focused.spread && new.isClose == focused.isClose
            if new.isClose != focused.isClose || new.hoveredSpread != focused.hoveredSpread || new.isClose && new.spread != focused.spread { sceneIsOld = true }
            focused = new
            if !isSame { updateWhereabouts() }
        }
        updateMonth()
    }

    func pointerMoved(inside: Bool) { hovering = inside; wake() }

    /// The whole year is in the window, not one place in it.
    private var showsYear: Bool { kind == .flow ? camera.morph < -0.5 || camera.morph > 1.5 : isHome && kind == .canvas }
    /// 0 while the whole year shows.
    @ObservationIgnored private var shownMonth: Int?
    private func updateMonth() {
        let month = showsYear ? 0 : month(at: camera)
        if month != shownMonth { shownMonth = month; updateWhereabouts() }
    }
    /// The month the camera is over.
    private func month(at camera: Camera) -> Int? {
        if focused.isAtBack { return nil }
        if kind == .flow {  // the month whose name was last above the middle
            return scene.labels.last { if case .month = $0.goal { $0.place.rect.minY < camera.y } else { false } }.flatMap { if case .month(let month) = $0.goal { month } else { nil } }
        }
        if focused.isClose || kind != .canvas { return spreads.first { $0.id == focused.spread }?.month }
        let middle = CGPoint(x: camera.x, y: camera.y)
        var best: (Double, Int)?
        for page in scene.pages { if let month = page.month { let d: Double = hypot(page.place.rect.midX - middle.x, page.place.rect.midY - middle.y); if d < best?.0 ?? .infinity { best = (d, month) } } }
        for (month, rect) in looseSpots { let d: Double = hypot(max(rect.minX - middle.x, 0, middle.x - rect.maxX), max(rect.minY - middle.y, 0, middle.y - rect.maxY)); if d < best?.0 ?? .infinity { best = (d, month) } }
        return best?.1
    }
    /// For the menu bar: the month the user looks at.
    var month: Int? { _ = whereabouts; return kind == .flow && showsYear ? nil : month(at: camera) }
    /// The month the user looks at, when it has no pages yet. nil while something is selected, and over the whole year, unless this month is all of it.
    var emptyMonth: Int? {
        _ = whereabouts
        if focused.photo != nil || focused.page != nil || showsYear && (kind == .flow || year.numbers.count > 1) { return nil }
        guard let month = kind == .live ? (placement as? LivePlacement)?.shown.emptyMonth : self.month(at: camera) else { return nil }
        return (year.month(month)?.pages.isEmpty ?? true) && !year.unreadable.contains(.month(month)) ? month : nil
    }

    private func updateWhereabouts() {
        var new = (title: year.title, detail: "", short: "")
        if let month = showsYear ? nil : month(at: camera) {
            new.title = year.name(month)
            let spread = spreads.first { $0.id == focused.spread }
            if focused.isClose || kind != .canvas, let spread, spread.month == month {
                // Bare numbers after a month would be read as its days.
                new.short = String(localized: "Pages \(spread.leftNumber) and \(spread.rightNumber)")
                new.detail = new.short + (spread.trip.map { "  ·  " + $0.components(separatedBy: " · ")[0] } ?? "")
            } else {
                let count = year.month(month).map { yearPages([$0]).count } ?? 0
                let left = loose[month]?.count ?? 0
                new.short = count > 0 ? String(localized: "\(count) pages") : String(localized: "\(left) photos")
                new.detail = new.short
                if count > 0, left > 0 { new.detail += "  ·  " + String(localized: "\(left) in Tray") }
            }
        } else if !showsYear, focused.isClose || kind != .canvas { new.title = focused.isAtBack ? String(localized: "Back of the cover") : String(localized: "Cover") }
        if new != whereabouts { whereabouts = new }
    }

    /// Opens another year, or a book of its own, which takes the place of this one.
    func changeYear(_ number: Int) { change { await self.model.open(number) } }
    func change(_ work: @escaping () async -> Void) {
        // It belongs to the book that closes; later it would go into the one that opens.
        tools?.finish()
        select(nil, page: nil)
        Task {
            fade(); lastSpread = nil; isChanging = true
            let before = model.year.year
            await work()
            tools?.finish()  // begun while the other book was still being read
            if kind != .canvas { refresh() }  // before `isChanging` ends: a view may open some page of the new book by itself
            isChanging = false
            // Canvas and the wall show the whole book; the others open it where it was left.
            if model.year.year != before, kind != .canvas, !showsYear {
                if let lastSpread, spreads.contains(where: { $0.id == lastSpread }) { return fly(to: .spread(lastSpread)) }
            }
            fly(to: .all)
        }
    }

    // MARK: Finding things

    @ObservationIgnored private var pins: [String: [Pin]] = [:]
    /// Controls that travel with something on the stage. Each `owner` replaces only its own.
    func setPins(_ new: [Pin], for owner: String) {
        pins[owner] = new
        view.setPins(pins.sorted { $0.key < $1.key }.flatMap(\.value))
    }
    /// While a photo is dragged, or one spread fills the Canvas, they would only be in the way.
    var showsPins: Bool { drag == nil && (tools as? Tools)?.closer == nil && !(kind == .canvas && focused.isClose) }
    @ObservationIgnored private var pinned: (months: [Int], late: [Int], kind: ViewKind, places: [Anchor])?

    private func sceneChanged() {
        sceneNumber += 1
        view.voice.sceneChanged()
        let model = model, kind = kind
        let months = year.numbers.filter { model.isFilling($0) || (year.month($0)?.pages.isEmpty ?? true) && loose[$0] != nil && model.canFill($0) }
        let late = year.numbers.filter { model.late[$0] != nil && !model.isFilling($0) }
        let places = (months + late).map { placement.makePages($0).at }
        if pinned.map({ $0 != (months, late, kind, places) }) ?? true {
            pinned = (months, late, kind, places)
            let make: [Pin] = months.map { month in
                // While pages are made again, the old ones stay in sight.
                let place = kind == .flow || year.month(month)?.pages.isEmpty ?? true ? placement.makePages(month) : (.label("month \(month)"), .trailing)
                var pin = Pin(id: "make \(month)", anchor: place.at, side: place.side) { AnyView(MakePages(model: model, month: month, isSmall: $0, saysMonth: kind == .live)) }
                pin.room = .own("room \(month)")
                pin.short = { AnyView(MakePages(model: model, month: month, isSmall: false, isShort: true)) }
                return pin
            }
            let news: [Pin] = late.map { month in
                let place = placement.makePages(month)
                var pin = Pin(id: "new \(month)", anchor: place.at, side: place.side) { AnyView(NewPhotos(model: model, month: month, isSmall: $0)) }
                pin.room = .own("room \(month)")
                pin.short = { AnyView(NewPhotos(model: model, month: month, isSmall: false, isShort: true)) }
                return pin
            }
            setPins(make + news, for: "months")
        }
        intro.pointOut()
        looseSpots = [:]
        for photo in scene.photos where photo.place.opacity > 0.05 { if case .loose(let month) = photo.home { looseSpots[month] = looseSpots[month]?.union(photo.place.rect) ?? photo.place.rect } }
    }

    func page(_ id: UUID?) -> PageSpot? { scene.pages.first { $0.id == id } }
    func page(spread id: UUID?) -> PageSpot? { scene.pages.first { $0.spread == id } }

    /// Where something is on screen right now, also while it moves; nil when it is not in this view.
    func rect(of anchor: Anchor) -> CGRect? {
        switch anchor {
        case .photo(let id): view.shown(photo: id).map { camera.toScreen($0, size) }
        case .page(let id): view.shown(page: id).map { camera.toScreen($0, size) }
        case .spread(let id): scene.pages.filter { $0.spread == id }.compactMap { view.shown(page: $0.id) }.reduce(nil) { $0?.union($1) ?? $1 }.map { camera.toScreen($0, size) }
        case .loose(let month): looseSpots[month].map { camera.toScreen($0, size) }
        case .label(let id): scene.labels.first { $0.id == id && $0.place.opacity > 0.3 }.map { camera.toScreen(CGRect(x: $0.place.rect.minX, y: $0.place.rect.minY, width: view.width(of: $0), height: $0.place.rect.height), size) }
        case .own(let name): placement.rect(of: name, size: size)
        }
    }

    /// What lies at this point of the window.
    func hit(_ point: CGPoint) -> Hit? {
        let p = camera.toSpace(point, size)
        func isOn(_ label: LabelSpot) -> Bool {
            let r = label.place.rect
            return label.goal != .nothing && label.place.opacity > 0.1 && CGRect(x: r.minX, y: r.minY, width: view.width(of: label), height: r.height * 1.2).insetBy(dx: -4 / camera.zoom, dy: -4 / camera.zoom).contains(p)
        }
        // Names that stay in the window lie over everything.
        if let label = scene.labels.first(where: { $0.place.isInWindow && isOn($0) }) { return .label(label) }
        var best: PhotoSpot?
        for photo in scene.photos where photo.place.opacity > 0.05 && photo.place.rect.contains(p) && photo.id != drag?.id {
            if photo.place.depth >= best?.place.depth ?? -1 { best = photo }
        }
        let page = scene.pages.filter { $0.place.opacity > 0.05 && $0.place.rect.contains(p) }.max { $0.place.depth < $1.place.depth }
        if let best, best.place.depth >= page?.place.depth ?? 0 { return .photo(best) }
        if let page { return .page(page) }
        return scene.labels.first(where: isOn).map { .label($0) }
    }

    // MARK: Dragging a photo

    func pickUp(_ photo: PhotoSpot, at point: CGPoint, isFromSideBar: Bool = false) {
        guard !model.isFilling(photo.home, in: year) else { return refuse() }
        select(nil, page: nil)
        stop()
        let photo = placement.pickedUp(photo, on: self)
        drag = Drag(photo: photo.photo, id: photo.id, from: photo.home, base: model.year, point: point, start: scene, new: photo, subject: model.subject(of: photo.photo.id), isFromSideBar: isFromSideBar)
        moveDrag(to: point)
    }
    func moveDrag(to point: CGPoint) {
        guard var now = drag else { return }
        now.point = point
        // The side bar hides what lies under it.
        let isOverSideBar = point.x > size.width
        var target = isOverSideBar ? now.besideThePages(in: scene) : now.target(at: camera.toSpace(point, size), in: scene, model)
        let isOff = if case .loose = target { true } else { false }
        if isOff, !placement.takesOff(at: point) { target = nil }
        if !isOverSideBar, isOff || target == nil { target = placement.target(of: now, at: camera.toSpace(point, size), stage: self) ?? target }
        if target != now.goal {
            now.goal = target
            now.preview = target.flatMap { now.previewed(dropping: $0) }
            sceneIsOld = true
        }
        drag = now
        wake()
    }
    private func carry() {
        var new: Carried?
        if let drag, drag.isFromSideBar, drag.point.x > size.width {
            let was = drag.start.photos.first { $0.id == drag.id } ?? drag.new
            new = Carried(photo: drag.photo, point: drag.point, size: Drag.heldSize(was.place.rect, drag.photo.aspect, zoom: camera.zoom))
        }
        if new != carried { carried = new }
    }
    func drop() {
        guard let done = drag else { return }
        let before = model.year
        drag = nil
        view.letGo(done.id)
        if let goal = done.goal { model.drop(done.photo, on: goal) }
        sceneIsOld = false
        refresh()
        // Selected, the back stays in sight: in Book the cover closes as soon as nothing of it is.
        if done.goal == .cover(.back) { select(nil, page: Tools.backID) }
        tellOfCover(since: before)
        wake()
    }
    func cancelDrag() {
        guard let done = drag else { return }
        drag = nil
        view.letGo(done.id)
        sceneIsOld = true
        wake()
    }
    /// Takes the selected photo off its page; it stays with the month's loose photos.
    func removeSelected() {
        guard let id = focused.photo, let spot = scene.photos.first(where: { $0.id == id }), case .page(let page) = spot.home, let month = self.page(page)?.month else { return }
        if model.isFilling(month) { return refuse() }
        let before = model.year
        select(nil, page: page)
        model.drop(spot.photo, on: .loose(month))
        guard model.year.page(of: spot.photo.id) == nil else { return }
        if !tellOfCover(since: before) { say(String(localized: "In the tray")) }
    }
}
