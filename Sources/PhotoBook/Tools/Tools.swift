import AppKit
import BookCore
import SwiftUI

/// Something that can be tried on with the pointer and kept with a click.
enum Choice: Hashable { case layout(LayoutTemplate?), across(Bool), count(Int), border(Page.Border), look(Look), text(Field, TextChange), words(Field, String), noteKind(Field, Note.Kind), titlePlace(Page.TitlePlace), design(Cover.Design), photo(Photo) }

/// What the tools work on and what they hold. Nothing here is in the book until it is kept: what is tried on, the crop under the
/// hand and the opened cover are laid over the scene (`laid`).
@MainActor @Observable final class Tools: StageTools {
    enum Scope: String, CaseIterable { case page, month, book }
    /// What the side bar shows when it is open.
    enum Tab: CaseIterable { case photos, layouts, text, colours }

    @ObservationIgnored let model: BookModel
    @ObservationIgnored let stage: Stage
    @ObservationIgnored private(set) var hands: Hands!

    /// The open part of the side bar; nil while it is only a row of symbols.
    private(set) var open: Tab?
    /// Photos from everywhere in Apple Photos, for the side bar.
    @ObservationIgnored private(set) lazy var browser = Browser(self)
    /// Proposes words when asked.
    @ObservationIgnored private(set) lazy var suggester = Suggester(self)
    /// The page the open side bar works on when nothing is selected.
    @ObservationIgnored private var lastPage: UUID?
    /// The text the side bar sets while none is typed.
    var part = Field.Part.title
    var scope = Scope.page { didSet { stopTrying() } }
    private(set) var tried: Choice?
    @ObservationIgnored private(set) var trial: (result: Outcome, of: YearBook)?
    private(set) var cropping: Cropping?
    private(set) var typing: Field?
    @ObservationIgnored private var typingNumber = 0
    /// The selected note, also while it is typed.
    var note: Field?
    /// The note in the hand, or one that waits for its first letter: laid over the scene, not in the book.
    var held: (page: UUID, note: Note)?
    var grasp: Grasp?
    /// New words at the foot of a photo: while they are typed their last line stays where it is, or they would leave the photo.
    @ObservationIgnored var growsUp: UUID?
    /// The next one is made like the last one.
    @ObservationIgnored private(set) var newKind = Note.Kind.paper
    /// Back and spine lie beside the front.
    private(set) var isCoverOpen = false
    var isTrayOpen = false
    /// The photo that is looked at closely, as large as the window.
    private(set) var closer: PhotoID?
    func look(at photo: PhotoID) { closer = photo; stage.toolsChanged() }
    func endCloser() { if closer != nil { closer = nil; stage.toolsChanged() } }

    init(model: BookModel, stage: Stage) { self.model = model; self.stage = stage }

    func start() {
        guard stage.tools == nil else { return }
        stage.tools = self
        hands = Hands(self)
        hands.frame = stage.view.bounds; hands.autoresizingMask = [.width, .height]
        stage.view.addSubview(hands)
        model.takesBack = { [weak self] in
            guard let self else { return false }
            if cropping != nil { endCrop(keep: false); return true }
            // A new note without a letter is not in the book yet, but it is what somebody sees and wants gone.
            if held != nil, let typing, typing == note, string(typing).isEmpty { endTyping(); return true }
            return false
        }
        model.says = { [weak stage] in stage?.say($0) }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.endCrop(keep: true) }
        }
    }

    // MARK: What they work on

    static let backID = UUID(), spineID = UUID()

    enum Subject { case note(Field, PageSpot), text(Field, PageSpot), photo(PhotoSpot), page(PageSpot) }
    /// nil while the camera flies, from far away, and when nothing is selected.
    var subject: Subject? {
        _ = stage.sceneNumber
        guard !stage.isMoving, closer == nil, stage.focused.isClose, stage.drag == nil else { return nil }
        if let note, let spot = spot(of: note) { return grasp == nil ? .note(note, spot) : nil }
        if let typing, let spot = spot(of: typing) { return .text(typing, spot) }
        if let id = stage.focused.photo {
            return stage.scene.photos.first { $0.id == id && $0.place.opacity > 0.3 && isInSight($0.place.rect) }.map { .photo($0) }
        }
        return stage.page(stage.focused.page).flatMap { isOpen($0) && isInSight($0.place.rect) ? .page($0) : nil }
    }
    func onScreen(_ rect: CGRect) -> CGRect { stage.camera.toScreen(rect, stage.size) }
    /// More than an edge of it. A wide photo in the tray is less than 40 points high.
    private func isInSight(_ rect: CGRect) -> Bool { let r = onScreen(rect); return r.insetBy(dx: min(20, r.width / 3), dy: min(20, r.height / 3)).intersects(CGRect(origin: .zero, size: stage.size).insetBy(dx: 0, dy: 60)) }
    /// Flow shows several spreads at once, the other views one.
    func isOpen(_ page: PageSpot) -> Bool { page.place.opacity > 0.5 && (stage.kind == .flow || page.spread == stage.focused.spread) }

    /// The selected page, or the page of the selected photo.
    var page: Page? { stage.focused.page.flatMap { model.year.page($0) } }
    var side: Cover.Side? {
        switch stage.focused.page {
        case nil: nil
        case Self.backID: .back
        case Self.spineID: .spine
        case let id: id == coverID ? .front : nil
        }
    }
    var coverID: UUID? { stage.scene.pages.first { $0.month == nil }?.id }
    func id(of side: Cover.Side) -> UUID? { side == .back ? Self.backID : side == .spine ? Self.spineID : coverID }
    var month: Int? { stage.page(stage.focused.page)?.month }
    var sheet: CoverSheet { model.year.sheet }
    /// Not the empty page that fills up a month: that one is worked out.
    var canRemovePage: Bool { page.map { page in model.year.months.contains { $0.pages.contains { $0.id == page.id } } } ?? false }

    // MARK: The side bar

    /// Beside the open pages, and as long as it is unfolded.
    var hasRail: Bool { _ = stage.sceneNumber; return open != nil || stage.focused.isClose && (stage.focused.page != nil || stage.focused.photo != nil || stage.kind != .flow || !stage.isHome) }

    /// Unfolds this part of the side bar; nil folds it, and so does the part that is open already.
    func show(_ tab: Tab?) {
        let new = tab == open ? nil : tab
        guard new != open else { return }
        stopTrying(); endCrop(keep: true)
        if new != .text { endTyping() } else if typing == nil, stage.focused.photo != nil, side == nil, page != nil { part = .captions }
        open = new
        if new != nil { selectSomething() }
        stage.makeRoom(new == nil ? 0 : Rail.openRoom(in: stage))
    }
    /// While the side bar is open there is always a page it works on.
    private func selectSomething() {
        guard open != nil, stage.focused.isClose, stage.focused.page == nil, stage.focused.photo == nil, stage.drag == nil else { return }
        let pages = stage.scene.pages.filter { $0.spread == stage.focused.spread && $0.place.opacity > 0.5 }
        // An empty page beside a full one is rarely meant.
        let page = pages.first { $0.id == lastPage } ?? pages.first { !(model.year.page($0.id)?.placed.isEmpty ?? true) } ?? pages.first
        if let page { stage.select(nil, page: page.id) }
    }
    /// Escape and the Back button fold the side bar before anything else.
    func back() -> Bool {
        if open == nil { return false }
        endTyping(); endCrop(keep: false)
        if browser.isChoosing { withAnimation(Rail.spring) { browser.isChoosing = false } } else { show(nil) }
        return true
    }

    /// From the top of the window: the looks, tried on right where they are chosen. From far away they are for the whole book.
    func showLooks() {
        endTyping(); endCrop(keep: true)
        if open == .colours { return show(nil) }
        let spreads = model.year.spreads, isFar = !stage.focused.isClose, chosen = stage.focused.page
        guard let spread = spreads.first(where: { $0.id == stage.focused.spread }) ?? spreads.first(where: { $0.month != nil }) else { return }
        if (stage.placement as? FlowPlacement)?.openPages(stage) == true || isFar { stage.fly(to: .spread(spread.id)) }
        scope = isFar || stage.kind == .flow && stage.isHome ? .book : .page  // the top of Flow is the cover, with the whole year under it
        let isOnIt = chosen != nil && (chosen == spread.left?.id || chosen == spread.right?.id || side != nil)
        stage.select(nil, page: isOnIt ? chosen : spread.month == nil ? coverID : spread.left?.id ?? spread.right?.id)
        show(.colours)
    }

    /// Called when the scene, the selection or the book changed: whatever has lost its place ends, the rest follows.
    func follow() {
        guard hands != nil else { return }
        if closer != nil, closer != stage.focused.photo { closer = nil; stage.toolsChanged() }
        if stage.isMoving { stopTrying() } else if let tried, let of = trial?.of, of != model.year {
            // Only a photo's subject was found meanwhile: what is tried on stays, now with it.
            if model.year.isLike(of) { trial = (outcome(tried), model.year); stage.toolsChanged() } else { stopTrying() }
        }
        if let cropping, stage.focused.photo != cropping.photo || !stage.focused.isClose { endCrop(keep: true) }
        if isCoverOpen, stage.focused.spread != coverID || !stage.focused.isClose { isCoverOpen = false; stage.toolsChanged() }
        if let now = note, self.note(now) == nil || !stage.focused.isClose || stage.focused.photo != nil || stage.focused.page != now.page {
            if typing == now { endTyping() }
            note = nil; grasp = nil; held = nil
        }
        if let typing { if stage.focused.isClose, spot(of: typing) != nil { hands.take(string(typing)) } else { endTyping() } }
        if let page = stage.focused.page { lastPage = page }
        if open != nil, !stage.isMoving { if stage.focused.isClose { selectSomething() } else { show(nil) } }
        hands.place()
    }

    // MARK: Trying on

    struct Outcome { var pages: [Page] = [], cover: Cover? }

    /// The book's pages as they would be with this choice. `quickly` leaves out asking for an automatic layout.
    func outcome(_ choice: Choice, quickly: Bool = false) -> Outcome {
        let year = model.year
        func all(_ change: (inout Page) -> Void) -> [Page] {
            let pages: [Page] = switch side == nil ? scope : scope == .book ? .book : .page {
            case .page: page.map { [$0] } ?? []
            case .month: month.flatMap { year.month($0) }.map { yearPages([$0]) } ?? []
            case .book: year.pages
            }
            return pages.map { var page = $0; if let held, held.page == page.id { page.lay(held.note) }; change(&page); return settled(page, asking: !quickly && page.id == stage.focused.page) }
        }
        var cover = year.cover
        switch choice {
        case .layout(let template):
            // A photo across both pages is alone on its page then.
            return Outcome(pages: page.map { var page = $0; if isAcross { page.endAcross() }; return [settled(page.arranged(template), asking: !quickly)] } ?? [])
        case .across(let isOn):
            guard let id = page?.id, let open = year.openPages(with: id) else { return Outcome() }
            var new = year
            if !isOn { new.endAcross(id) } else if let one = photoToLay { new.layAcross(one.photo.id, of: one.page) }
            return new == year ? Outcome() : Outcome(pages: [open.left.id, open.right.id].compactMap { new.page($0) })
        case .count(let count):
            guard var page else { return Outcome() }
            if let held, held.page == page.id { page.lay(held.note) }
            var new = year
            if new.page(page.id) != page { new.put(page) }
            new.setCount(count, on: page.id, from: free, favourites: model.favourites)
            return Outcome(pages: new.page(page.id).map { [settled($0, asking: !quickly)] } ?? [])
        case .border(let border): return Outcome(pages: all { $0.border = border })
        case .text(let field, let change):
            if field.page != nil { return Outcome(pages: all { $0.set(field, change) }) }
            cover.set(field, change)
        case .noteKind(let field, let kind):
            guard var note = note(field), var page = field.page.flatMap({ year.page($0) }) else { return Outcome() }
            if note.width == note.kind.width { note.width = kind.width }
            // Its first line stays in the middle of where it was.
            note.x += (self.note(field)!.width - note.width) / 2
            note.kind = kind
            page.lay(note)
            return Outcome(pages: [page])
        case .words(let field, let words):
            if let id = field.page { return Outcome(pages: year.page(id).map { var page = $0; if let held, held.page == id { page.lay(held.note) }; page.write(words, in: field); return [settled(page, asking: !quickly)] } ?? []) }
            cover.write(words, in: field)
        case .titlePlace(let place): return Outcome(pages: all { $0.titlePlace = place == .above ? nil : place })
        case .look(let look):
            cover.look = look
            return Outcome(pages: all { $0.look = look }, cover: side != nil || scope == .book ? cover : nil)
        case .design(let design): cover.design = design
        case .photo(let photo): if let side { cover.setPhoto(photo, on: side) }
        }
        return Outcome(cover: cover)
    }
    func isChosen(_ choice: Choice) -> Bool {
        switch choice {
        case .layout(let template): page?.template == template?.id && !isAcross
        case .across(let isOn): isAcross == isOn
        case .count(let count): page?.placed.count == count
        case .border(let border): page?.border == border
        case .text(let field, let change): isChosen(change, for: field)
        case .noteKind(let field, let kind): note(field)?.kind == kind
        case .words(let field, let words): string(field) == words
        case .titlePlace(let place): (page?.titlePlace ?? .above) == place
        case .look(let look): (side != nil ? model.year.cover.look : page?.appearance) == look
        case .design(let design): model.year.cover.design == design
        case .photo(let photo): (side == .back ? model.year.cover.back : model.year.cover.front)?.photo == photo
        }
    }

    func hover(_ choice: Choice, _ isOver: Bool) {
        if isOver {
            guard !stage.isMoving else { return }
            tried = choice; trial = (outcome(choice), model.year)
        } else if tried == choice { tried = nil; trial = nil } else { return }
        stage.toolsChanged(); if note != nil { hands.place() }
    }
    func stopTrying() { if tried != nil { tried = nil; trial = nil; stage.toolsChanged() } }

    /// A look or a caption that belongs to the extras can be tried on, but not kept.
    func isLocked(_ choice: Choice) -> Bool { switch choice { case .look(let look): !stage.shop.extras.allows(look, in: model.year); case .words(let field, _): isLocked(field); default: false } }

    func keep(_ choice: Choice) {
        if isLocked(choice) {
            let page = stage.focused.page
            stopTrying()
            return stage.shop.offer { if self.stage.focused.page == page { self.keep(choice) } }
        }
        if case .across(let isOn) = choice { tried = nil; trial = nil; return setAcross(isOn) }
        let new = outcome(choice)
        if case .noteKind(_, let kind) = choice { newKind = kind }
        tried = nil; trial = nil
        if case .count(let count) = choice, let id = page?.id {
            let free = free, favourites = model.favourites
            change { $0.setCount(count, on: id, from: free, favourites: favourites); return self.put(new, into: &$0) }
            if let photo = stage.focused.photo, page?.placed.contains(where: { $0.id == photo.photo }) == false { stage.select(nil, page: id) }
            return
        }
        change { self.put(new, into: &$0) }
    }
    /// Photos of the open chapter that are on no page.
    var free: [Photo] {
        guard let month else { return [] }
        var seen: Set<String> = []
        return ((model.loose[month] ?? []) + (model.offered[month] ?? []).filter { model.year.page(of: $0.id) == nil }).filter { seen.insert($0.id).inserted }
    }
    private func put(_ new: Outcome, into year: inout YearBook) -> Set<UUID> {
        // The empty page at the end of a month follows by itself.
        let filler = Set(year.pages.map(\.id)).subtracting(year.months.flatMap(\.pages).map(\.id))
        let pages = new.pages.filter { !filler.contains($0.id) || $0.id == stage.focused.page }.map { page in
            guard let held, held.page == page.id, let note = page.note(held.note.id) else { return page }
            self.held = note.text.isEmpty ? (page.id, note) : nil  // it still waits for its first letter
            var page = page
            page.put(note)
            return page
        }
        for page in pages where year.page(page.id) != page { year.put(page) }
        if let cover = new.cover { year.cover = cover }
        return Set(pages.filter(\.needsLayout).map(\.id))
    }
    /// While the slider moves, all of it one step. The photos only make room, and are arranged anew at the end.
    func resize(_ field: Field, to size: Double) {
        guard size != points(of: field) else { return }
        tried = nil; trial = nil
        let new = outcome(.text(field, .size(size)), quickly: true)
        change(typing: "size of \(field)") { _ = self.put(new, into: &$0); return [] }
    }
    func endResizing() { model.endTyping(); stage.refresh() }
    /// Changes the book and shows it in the same moment, so that nothing goes back for a frame.
    func change(typing field: String? = nil, _ change: (inout YearBook) -> Set<UUID>) {
        model.edit(typing: field, change)
        stage.refresh()
    }

    /// Automatic layouts for pages that are not in the book like this.
    private var laidOut: [Page: Page] = [:]
    @ObservationIgnored private var asked: Set<Page> = []
    /// The page with every photo in its place: at once in a simple way, and as the automatic layout wants it as soon as that is worked out.
    private func settled(_ page: Page, asking: Bool) -> Page {
        guard page.needsLayout else { return page }
        if let known = laidOut[page] { return known }
        if asking, asked.insert(page).inserted {
            Task {
                guard let done = try? await model.laidOut(page) else { return }
                if laidOut.count > 60 { laidOut = [:]; asked = [] }
                laidOut[page] = done
                if let tried { trial = (outcome(tried), model.year); stage.toolsChanged() }
            }
        }
        var quick = page
        quick.fitAtOnce()
        return quick
    }

    // MARK: Laid over the scene

    func laid(over scene: StageScene) -> StageScene {
        let isEmptyText = if case .words = tried { false } else { typing.map { string($0).isEmpty } ?? false }
        guard trial != nil || cropping != nil || isCoverOpen || isEmptyText || held != nil || closer != nil else { return scene }
        var scene = scene, pages = Dictionary(trial?.result.pages.map { ($0.id, $0) } ?? []) { a, _ in a }
        let known = stage.year.cover
        var cover = trial?.result.cover ?? known
        if isEmptyText, let typing {  // room for the first letter
            switch typing {
            case .title(let id): if var page = pages[id] ?? stage.year.page(id) { page.title = " "; page.fitAtOnce(); pages[id] = page }
            case .text(let id): if var page = pages[id] ?? stage.year.page(id) { page.text = " "; page.fitAtOnce(); pages[id] = page }
            case .caption(let id, let photo): if var page = pages[id] ?? stage.year.page(id), let at = page.placed.firstIndex(where: { $0.id == photo }) { page.placed[at].caption = " "; page.fitAtOnce(); pages[id] = page }
            case .note: break  // `held`
            case .coverTitle: cover.title = " "
            case .subtitle: cover.subtitle = " "
            case .spine: cover.spine = " "
            case .back: cover.text = " "
            }
        }
        if let held, pages[held.page]?.note(held.note.id) == nil, var page = pages[held.page] ?? stage.year.page(held.page) { page.lay(held.note); pages[held.page] = page }
        if grasp?.grip == .paper { scene.heldNote = held?.note.id }
        if let cropping {
            switch cropping.home {
            case .page(let id):
                if var page = pages[id] ?? stage.year.page(id), let at = page.placed.firstIndex(where: { $0.id == cropping.photo.photo }) { page.placed[at].focus = cropping.placed.focus; pages[id] = page }
            case .cover(.front): cover.front?.focus = cropping.placed.focus
            case .cover: cover.back?.focus = cropping.placed.focus
            case .loose: break
            }
        }
        if !pages.isEmpty { scene.lay(pages, in: stage.year) }
        if isCoverOpen || cover != known { layCover(cover, over: &scene) }
        if let cropping, let at = scene.photos.firstIndex(where: { $0.id == cropping.photo }) {
            // The hidden part shows faintly around the frame.
            var ghost = scene.photos[at].whole
            ghost.place.opacity = 0.32; ghost.place.depth += 0.2
            scene.photos[at].place.depth += 0.25
            scene.photos.append(ghost)
        }
        layCloser(over: &scene)
        return scene
    }

    /// The cover in another state, and opened out: back, spine and front side by side, as they are printed.
    private func layCover(_ cover: Cover, over scene: inout StageScene) {
        guard let at = scene.pages.firstIndex(where: { $0.month == nil }) else { return }
        var year = stage.year, place = scene.pages[at].place
        let sheet = year.sheet, spread = scene.pages[at].spread
        year.cover = cover
        if isCoverOpen {
            place.rect = Self.openedFront(place.rect, sheet, stage.camera.visible(stage.size), margin: 44 / stage.camera.zoom)
            place.depth = 5
        }
        var new = year.coverSpots(at: place.rect, isFitted: !isCoverOpen)
        new.page.place = place
        let old = scene.photos.first { $0.home == .cover(.front) }
        new.photos = new.photos.map { var photo = $0; photo.place.opacity = old?.place.opacity ?? place.opacity; photo.place.depth = place.depth; return photo }
        scene.pages[at] = new.page
        scene.photos.removeAll { if case .cover = $0.home { true } else { false } }
        scene.photos += new.photos
        guard isCoverOpen else { return }

        let k = place.rect.height / sheet.trimmed.height
        for (id, board) in [(Self.backID, sheet.trimmedBack), (Self.spineID, sheet.trimmedSpine)] {
            let rect = CGRect(x: place.rect.minX + (board.x - sheet.trimmedFront.x) * k, y: place.rect.minY, width: board.width * k, height: place.rect.height)
            let words = cover.items(on: sheet).compactMap { item -> Cover.Item? in
                guard case .text(let string, let font, let size, let s, let turned) = item, s.x >= board.x, s.x < board.x + board.width else { return nil }
                return .text(string, font: font, size: size, Slot(x: s.x - board.x, y: s.y - board.y, width: s.width, height: s.height), turned: turned)
            }
            scene.pages.append(PageSpot(id: id, side: .front, paper: cover.look.paper, ink: cover.look.ink, words: words, width: board.width, month: nil, spread: spread,
                                        place: Place(rect: rect, opacity: place.opacity, depth: place.depth - 1)))  // the front lies on top while it moves
            if id == Self.backID, let placed = cover.placed(.back, on: sheet) {
                let (inner, crop) = placedPhoto(placed, inside: board, rect: rect)
                scene.photos.append(PhotoSpot(id: PhotoNames.cover(.back, placed.id), photo: placed.photo, home: .cover(.back), place: Place(rect: inner, opacity: place.opacity, depth: place.depth - 1), crop: crop))
            }
        }
    }
    /// Where the front lies once the cover is opened: where it was if there is room beside it, otherwise the whole cover is in the middle of the window.
    static func openedFront(_ front: CGRect, _ sheet: CoverSheet, _ window: CGRect, margin: Double) -> CGRect {
        let k = front.height / sheet.trimmed.height, beside = (sheet.trimmedFront.x - sheet.trimmed.x) * k, room = window.insetBy(dx: margin, dy: 0)
        if front.minX - beside >= room.minX, front.maxX <= room.maxX { return front }
        let s = min(1, room.width / (sheet.trimmed.width * k)), whole = sheet.trimmed.width * k * s, h = front.height * s
        return CGRect(x: window.midX - whole / 2 + beside * s, y: front.midY - h / 2, width: front.width * s, height: h)
    }
    func openCover(_ open: Bool) {
        endTyping(); endCrop(keep: true)
        isCoverOpen = open
        stage.select(nil, page: coverID)
        stage.toolsChanged()
    }

    // MARK: Photos

    /// Photos from another album that a choice here has brought into the book. One that is replaced again leaves nothing behind.
    @ObservationIgnored private var brought: Set<String> = []

    /// A click on a photo in the side bar. It takes the place of the selected one, which is loose then, or changes places with it if it is in the
    /// book already. With only a page selected it joins that page.
    func use(_ photo: Photo) {
        endTyping(); endCrop(keep: true)
        if let side { if side != .spine { keep(.photo(photo)) }; return }
        guard let page else { return putOnPage(photo) }
        let isUsed = model.year.page(of: photo.id) != nil
        if !isUsed, !model.loose.values.contains(where: { $0.contains { $0.id == photo.id } }), !model.offered.values.contains(where: { $0.contains { $0.id == photo.id } }) { brought.insert(photo.id) }
        if let old = selectedPhoto, old.home == .page(page.id) {
            if old.photo.id == photo.id { return }
            change { year in
                let pages = year.drop(photo, on: isUsed ? .swap(old.photo.id) : .replace(old.photo.id))
                if !isUsed, self.brought.contains(old.photo.id), let month = self.month { year.edit(month: month) { $0.aside.removeAll { $0.id == old.photo.id } } }
                return pages
            }
        } else if !page.placed.contains(where: { $0.id == photo.id }) { change { $0.drop(photo, on: .add(page.id)) } }
        if let new = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home == .page(page.id) }) { stage.select(new.id, page: page.id) }
    }
    /// Takes a photo out of the side bar onto the stage, where it is dragged like any other.
    func pickUp(_ photo: Photo, at point: CGPoint) {
        endTyping(); endCrop(keep: true)
        let at = stage.camera.toSpace(point, stage.size), side = 78 / stage.camera.zoom
        let known = stage.scene.photos.first { if case .cover = $0.home { false } else { $0.photo.id == photo.id && !$0.id.isInGrid && $0.id.copy == 0 } }
        stage.pickUp(known ?? PhotoSpot(id: PhotoID(photo: photo.id), photo: photo, home: .loose(0), place: Place(rect: CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side))), at: point)
    }

    func startCrop() {
        guard cropping == nil, let id = stage.focused.photo, let spot = stage.scene.photos.first(where: { $0.id == id }), let seat = seat(of: spot) else { return }
        stopTrying(); endTyping()
        cropping = Cropping(photo: id, home: spot.home, placed: seat, start: seat.focus)
        stage.toolsChanged(); hands.place()
    }
    func endCrop(keep: Bool) {
        guard let done = cropping else { return }
        cropping = nil
        if keep, done.placed.focus != done.start, let focus = done.placed.focus {
            change { year in
                switch done.home {
                case .page(let page): year.edit(monthOf: page) { $0.setFocus(done.photo.photo, focus) }
                case .cover(.front): year.cover.front?.focus = focus
                case .cover: year.cover.back?.focus = focus
                case .loose: break
                }
                return []
            }
        }
        stage.toolsChanged(); hands.place()
    }
    /// The photo as the book has it, or as the hand holds it.
    func seat(of spot: PhotoSpot) -> Placed? {
        if let cropping, cropping.photo == spot.id { return cropping.placed }
        switch spot.home {
        case .page(let id): return model.year.shownPage(id)?.placed.first { $0.id == spot.photo.id }
        case .cover(let side): return model.year.cover.placed(side, on: sheet)
        case .loose: return nil
        }
    }
    /// The frame on screen, with the part that is trimmed off, and points per millimetre.
    func frame(of cropping: Cropping) -> (rect: CGRect, scale: Double)? {
        var corner = (x: cropping.placed.slot.x, y: cropping.placed.slot.y), page: UUID?
        switch cropping.home {
        case .page(let id): page = id
        case .cover(let side):
            let board = side == .back ? sheet.trimmedBack : sheet.trimmedFront
            corner.x -= board.x; corner.y -= board.y; page = id(of: side)
        case .loose: break
        }
        guard let spot = stage.page(page) else { return nil }
        let rect = onScreen(spot.place.rect), k = rect.width / spot.width
        return (CGRect(x: rect.minX + corner.x * k, y: rect.minY + corner.y * k, width: cropping.placed.slot.width * k, height: cropping.placed.slot.height * k), k)
    }
    /// Moves the photo inside its frame, in points on screen.
    func moveCrop(by d: CGSize) {
        guard let now = cropping, let k = frame(of: now)?.scale else { return }
        cropping!.placed.focus = now.placed.moved(d.width / k, d.height / k)
        stage.toolsChanged(followingHand: true)
    }
    /// What is under the point stays there; without a point, the middle.
    func zoomCrop(to zoom: Double, at point: CGPoint? = nil) {
        if cropping == nil { startCrop() }
        guard let now = cropping, let (rect, k) = frame(of: now) else { return }
        let p = point ?? rect.middle
        cropping!.placed.focus = now.placed.zoomed(to: zoom, x: clamp(p.x - rect.minX, 0, rect.width) / k, y: clamp(p.y - rect.minY, 0, rect.height) / k)
        stage.toolsChanged(followingHand: true)
    }

    func removePhoto() {
        endCrop(keep: false)
        if let side, stage.focused.photo != nil { stage.select(nil, page: stage.focused.page); change { $0.cover.setPhoto(nil, on: side); return [] }; stage.say(String(localized: "Taken off the cover")) } else { stage.removeSelected(); stage.refresh() }
    }
    /// A loose photo joins the open page with the fewest photos, or the page it is given.
    func putOnPage(_ photo: Photo, _ chosen: UUID? = nil) {
        // In Flow loose photos lie among several spreads, and the one they are nearest to is meant.
        let middle = stage.scene.photos.first { $0.photo.id == photo.id && $0.home.isLoose }?.place.rect.middle
        func far(_ page: PageSpot) -> Double { middle.map { hypot(page.place.rect.midX - $0.x, page.place.rect.midY - $0.y) } ?? 0 }
        let near = stage.kind == .flow ? stage.scene.pages.filter { $0.month != nil && $0.place.opacity > 0.5 }.min { far($0) < far($1) }?.spread : nil
        let open = stage.scene.pages.filter { $0.spread == near ?? stage.focused.spread && $0.month != nil }.compactMap { model.year.page($0.id) }
        guard let page = chosen ?? open.min(by: { $0.placed.count < $1.placed.count })?.id else { return }
        change { $0.drop(photo, on: .add(page)) }
        if let new = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home == .page(page) }) { stage.select(new.id, page: page); sayMoved(to: page) }
    }

    // MARK: Pages

    func addPage() {
        guard let id = stage.focused.page, page != nil else { return }
        var new: UUID?
        change { new = $0.edit(monthOf: id) { $0.addPage(after: id) }; return [] }
        if let new { follow(to: new); stage.say(String(localized: "Page added")) }
    }
    private func follow(to page: UUID) {
        guard let spread = model.year.spreads.first(where: { $0.left?.id == page || $0.right?.id == page }) else { return }
        if spread.id != stage.focused.spread { stage.fly(to: .spread(spread.id)) }
        stage.select(nil, page: page)
    }
    /// The page this many places on in its month, for `movePage`.
    private func neighbour(_ step: Int) -> UUID? {
        guard let id = stage.focused.page, let pages = model.year.months.first(where: { $0.pages.contains { $0.id == id } })?.pages,
              let at = pages.firstIndex(where: { $0.id == id }), pages.indices.contains(at + step) else { return nil }
        return pages[at + step].id
    }
    func canMovePage(_ step: Int) -> Bool { neighbour(step) != nil }
    func movePage(_ step: Int) {
        guard let id = stage.focused.page, let other = neighbour(step) else { return }
        endTyping(); endCrop(keep: true)
        change { $0.movePage(id, to: other); return [] }
        follow(to: id); sayMoved(to: id)
    }
    /// One switch for the whole book.
    var hasPageNumbers: Bool {
        get { model.year.pageNumbers != nil }
        set { if newValue != hasPageNumbers { endTyping(); change { $0.setPageNumbers(newValue); return [] } } }
    }
    var canHavePageNumbers: Bool { !model.year.pages.isEmpty && !model.year.unreadable.contains(.cover) }
    func removePage() {
        guard let id = stage.focused.page, canRemovePage else { return }
        endTyping(); endCrop(keep: false)
        stage.select(nil, page: nil)
        change { $0.edit(monthOf: id) { $0.deletePage(id) }; return [] }
        stage.say(String(localized: "Page removed"))
    }

    // MARK: Texts

    func fields(of page: UUID?) -> [Field] {
        switch page {
        case nil: []
        case Self.backID: [.back]
        case Self.spineID: [.spine]
        case let id?: id == coverID ? [.coverTitle, .subtitle] : words(on: id)
        }
    }
    /// Under a photo across both pages title and text wait.
    private func words(on id: UUID) -> [Field] {
        let words: [Field] = model.year.isAcross(id) ? [] : [.title(id), .text(id)], captions: [Field] = model.year.page(id)?.placed.map { .caption(id, $0.id) } ?? []
        return words + captions + notes(of: id)
    }
    func string(_ field: Field) -> String {
        let year = model.year
        return switch field {
        case .title(let id): year.page(id)?.title ?? ""
        case .text(let id): year.page(id)?.text ?? ""
        case .caption(let id, let photo): year.page(id)?.placed.first { $0.id == photo }?.caption ?? ""
        case .note: note(field)?.text ?? ""
        case .coverTitle: year.cover.title
        case .subtitle: year.cover.subtitle
        case .spine: year.cover.spine
        case .back: year.cover.text
        }
    }
    /// The page or the part of the cover a text is on.
    func spot(of field: Field) -> PageSpot? {
        switch field {
        case .title(let id), .text(let id), .caption(let id, _), .note(let id, _): stage.page(id)
        case .coverTitle, .subtitle: stage.page(coverID)
        case .spine: stage.page(Self.spineID)
        case .back: stage.page(Self.backID)
        }
    }
    struct Line { let string: String, font: Lettering, size: Double, slot: Slot, turned: Bool; var turn = 0.0; var flow: TextFlow { TextFlow(string, font: font, size: size, in: slot, turned: turned) } }
    /// A text exactly as the page draws it now; empty ones are not drawn.
    func line(_ field: Field) -> (line: Line, page: PageSpot)? {
        guard let spot = spot(of: field) else { return nil }
        if case .note(_, let id) = field { return spot.notes.first { $0.id == id }.map { (Line(string: $0.string, font: $0.font, size: $0.size, slot: $0.slot, turned: false, turn: $0.turn), spot) } }
        let drawn = fields(of: spot.id).filter { !string($0).isEmpty || $0 == typing }
        let lines = spot.words.compactMap { item in if case .text(let string, let font, let size, let slot, let turned) = item { Line(string: string, font: font, size: size, slot: slot, turned: turned) } else { nil } }
        return zip(drawn, lines).first { $0.0 == field }.map { ($0.1, spot) }
    }
    func onScreen(_ slot: Slot, on page: PageSpot) -> CGRect {
        let rect = onScreen(page.place.rect), k = rect.width / page.width
        return CGRect(x: rect.minX + slot.x * k, y: rect.minY + slot.y * k, width: slot.width * k, height: slot.height * k)
    }
    /// Where the letters of a text are on screen.
    func box(_ field: Field) -> CGRect? {
        guard let (line, page) = line(field) else { return nil }
        let marks = line.flow.marks(0..<(line.string as NSString).length).filter { $0.width > 0 && $0.height > 0 }
        return marks.map { onScreen($0, on: page) }.reduce(nil) { $0?.union($1) ?? $1 } ?? onScreen(line.flow.caret(at: 0), on: page)
    }
    func text(at point: CGPoint) -> Field? {
        guard stage.focused.isClose, cropping == nil else { return nil }
        for page in stage.scene.pages.filter({ isOpen($0) && onScreen($0.place.rect).contains(point) }).sorted(by: { $0.place.depth > $1.place.depth }) {
            for field in fields(of: page.id) where field != typing && field.part != .notes { if let box = box(field), box.insetBy(dx: -7, dy: -5).contains(point) { return field } }
        }
        return nil
    }

    /// Captions belong to the extras; those that are there can always be changed.
    func isLocked(_ field: Field) -> Bool { [.captions, .notes].contains(field.part) && !stage.shop.extras.allowsCaptions(in: model.year) }

    func type(_ field: Field, at point: CGPoint? = nil) {
        if isLocked(field) { return stage.shop.offer { if self.stage.focused.page == field.page { self.type(field) } } }
        endTyping(); endCrop(keep: true); stopTrying()
        if field == .spine || field == .back, !isCoverOpen { openCover(true) }
        let page: UUID? = switch field { case .title(let id), .text(let id), .caption(let id, _), .note(let id, _): id; case .back: Self.backID; case .spine: Self.spineID; default: coverID }
        stage.select(nil, page: page)
        typing = field; typingNumber += 1; part = field.part
        note = field.part == .notes ? field : nil
        if open != nil, open != .text { open = .text }
        stage.toolsChanged()
        hands.type(string(field), at: point)
    }
    func typed(_ new: String) {
        guard let typing, new != string(typing) else { return }
        var note = note(typing)
        note?.text = new
        if let new = note, new.id == growsUp, let old = drawn(typing)?.note, let page = typing.page.flatMap({ model.year.page($0) }) { note?.y = old.slot.y + old.slot.height - page.drawn(new).slot.height }
        if case .note(let id, _) = typing { held = new.allSatisfy(\.isWhitespace) ? note.map { (id, $0) } : nil }
        change(typing: "\(typing) \(typingNumber)") { year in
            switch typing {
            case .title(let id): if var page = year.page(id) { page.title = new; page.fitAtOnce(); year.put(page) }
            case .text(let id): if var page = year.page(id) { page.text = new; page.fitAtOnce(); year.put(page) }
            case .caption(let id, let photo): if var page = year.page(id), let at = page.placed.firstIndex(where: { $0.id == photo }) { page.placed[at].caption = new.isEmpty ? nil : new; page.fitAtOnce(); year.put(page) }
            case .note(let id, _): if var page = year.page(id), let note { page.put(note); year.put(page) }
            case .coverTitle: year.cover.title = new
            case .subtitle: year.cover.subtitle = new
            case .spine: year.cover.spine = new
            case .back: year.cover.text = new
            }
            return []  // the photos only make room; they are arranged anew when the typing is over
        }
    }
    func endTyping() {
        guard let field = typing else { return }
        if !string(field).isEmpty, string(field).allSatisfy(\.isWhitespace) { typed("") }
        if note == field, string(field).isEmpty { note = nil; held = nil }
        typing = nil
        model.endTyping()
        hands.endTyping()
        stage.toolsChanged()
    }
    /// The end of this text is not printed.
    func isCut(_ field: Field) -> Bool {
        switch field {
        case .title: false
        case .text(let id): model.year.page(id)?.textIsCut ?? false
        case .caption(let id, let photo): model.year.shownPage(id).map { page in page.placed.firstIndex { $0.id == photo }.map { page.captionIsCut($0) } ?? false } ?? false
        case .note: drawn(field)?.note.isCut ?? false
        case .coverTitle, .subtitle: model.year.cover.tooLong(on: sheet).contains(.front)
        case .spine: model.year.cover.tooLong(on: sheet).contains(.spine)
        case .back: model.year.cover.tooLong(on: sheet).contains(.back)
        }
    }

    // MARK: Clicks and keys

    func click(_ hit: Hit?, at point: CGPoint, count: Int) -> Bool {
        if closer != nil { endCloser(); return true }
        guard stage.focused.isClose else { return false }
        if note != nil { select(note: nil) }
        if count == 2, case .photo(let photo) = hit, photo.id == stage.focused.photo, !photo.home.isLoose { startCrop(); return true }
        if let field = text(at: point) { type(field, at: point); return true }
        if case .photo(let photo) = hit, case .cover(let side) = photo.home, stage.focused.spread == coverID { stage.select(photo.id, page: id(of: side)); return true }
        if case .page(let page) = hit, page.month == nil, isCoverOpen { stage.select(nil, page: page.id); return true }
        return false
    }

    func key(_ event: NSEvent) -> Bool {
        if event.charactersIgnoringModifiers == " ", cropping == nil { lookCloser(); return true }
        if closer != nil {
            switch event.specialKey {
            case .leftArrow, .upArrow: if selectPhoto(-1) { closer = stage.focused.photo; stage.toolsChanged() }
            case .rightArrow, .downArrow: if selectPhoto(1) { closer = stage.focused.photo; stage.toolsChanged() }
            default: endCloser()
            }
            return true
        }
        if event.specialKey == .upArrow, event.modifierFlags.contains(.command) { stage.back(); return true }
        guard stage.focused.isClose else { return false }
        if let cropping {
            let step = event.modifierFlags.contains(.shift) ? 40.0 : 8.0, zoom = cropping.placed.focus?.zoom ?? 1
            switch event.specialKey {
            case .leftArrow: moveCrop(by: CGSize(width: -step, height: 0))
            case .rightArrow: moveCrop(by: CGSize(width: step, height: 0))
            case .upArrow: moveCrop(by: CGSize(width: 0, height: -step))
            case .downArrow: moveCrop(by: CGSize(width: 0, height: step))
            case .carriageReturn, .enter: endCrop(keep: true)
            case .delete, .deleteForward: removePhoto()
            default:
                switch event.charactersIgnoringModifiers {
                case "\u{1b}": endCrop(keep: false)
                case "+", "=": zoomCrop(to: zoom * 1.1)
                case "-": zoomCrop(to: zoom / 1.1)
                default: return false
                }
            }
            return true
        }
        if typing != nil, event.charactersIgnoringModifiers == "\u{1b}" { endTyping(); return true }
        if noteKey(event) { return true }
        switch event.specialKey {
        case .leftArrow where stage.focused.photo != nil: return selectPhoto(-1)
        case .rightArrow where stage.focused.photo != nil: return selectPhoto(1)
        case .tab: selectNext(1); return true
        case .backTab: selectNext(-1); return true
        case .carriageReturn, .enter:
            if stage.desk.press() { return true }  // the print check's note offers its fix first
            if stage.focused.photo != nil, !(selectedPhoto?.home.isLoose ?? true) { startCrop(); return true }
            if let field = fields(of: stage.focused.page).first { type(field); return true }
        case .delete, .deleteForward: if side != nil, stage.focused.photo != nil { removePhoto(); return true }
        default:
            if event.charactersIgnoringModifiers == "c", !event.modifierFlags.contains(.command), let photo = selectedPhoto, !photo.home.isLoose { startCrop(); return true }
            if event.charactersIgnoringModifiers == "\u{1b}", isCoverOpen, stage.focused.photo == nil { openCover(false); return true }
        }
        return false
    }
    /// The words under the selected photo.
    var caption: Field? { guard let photo = stage.focused.photo?.photo, let page, page.placed.contains(where: { $0.id == photo }) else { return nil }; return .caption(page.id, photo) }
    func select(_ side: Cover.Side) { stage.select(nil, page: id(of: side)) }
    var selectedPhoto: PhotoSpot? { stage.focused.photo.flatMap { id in stage.scene.photos.first { $0.id == id } } }

    /// Through the open pages and their photos, then the month's loose photos.
    private func selectNext(_ step: Int) {
        let pages = stage.scene.pages.filter { $0.spread == stage.focused.spread && $0.place.opacity > 0.5 }
        var things: [(photo: PhotoID?, page: UUID?, note: Field?)] = []
        for page in pages {
            things.append((nil, page.id, nil))
            things += notes(of: page.id).map { (nil, page.id, $0) }
            things += stage.scene.photos.filter { $0.home == .page(page.id) || $0.home == .cover(.front) && page.id == coverID || $0.home == .cover(.back) && page.id == Self.backID }.map { ($0.id, page.id, nil) }
        }
        if let month = pages.first?.month { things += stage.scene.photos.filter { $0.home == .loose(month) && $0.place.opacity > 0.3 }.map { ($0.id, nil, nil) } }
        if things.isEmpty { return }
        let now = things.firstIndex { $0.photo == stage.focused.photo && $0.page == stage.focused.page && $0.note == note }
        let next = things[((now ?? (step > 0 ? -1 : 0)) + step + things.count) % things.count]
        if next.note != nil || note != nil { select(note: next.note) }
        if next.note == nil { stage.select(next.photo, page: next.page) }
    }

    // MARK: Small pictures

    private var thumbs: [String: CGImage] = [:]
    @ObservationIgnored private var wanted: Set<String> = []
    /// A small picture for the controls; the grey page shows until it is there.
    func thumb(_ photo: Photo) -> CGImage? {
        if let known = thumbs[photo.id] { return known }
        if thumbs.count > 900 { Task { thumbs = [:]; wanted = [] } }  // whatever is in sight asks again
        if wanted.insert(photo.id).inserted { Task { if let image = await model.library.quick(photo.id, pixels: 200) { thumbs[photo.id] = image } else { wanted.remove(photo.id) } } }
        return nil
    }
}

extension StageScene {
    /// Lays other versions of these pages over the ones that are shown. Pages stay where they are, photos keep their names.
    mutating func lay(_ changed: [UUID: Page], in year: YearBook) {
        let changed = year.shown(with: changed)
        var placed: [UUID: [String: PhotoSpot]] = [:], across: [UUID: [String: PhotoSpot]] = [:], beside: [UUID: UUID] = [:]
        for i in pages.indices {
            let old = pages[i]
            guard let page = changed[old.id], let month = old.month else { continue }
            var unused = PhotoNames()
            let new = page.spots(at: old.place.rect, side: old.side, month: month, spread: old.spread, number: old.number, names: &unused)
            pages[i] = new.page
            pages[i].place = old.place
            placed[old.id] = Dictionary(new.photos.map { ($0.photo.id, $0) }) { a, _ in a }
            if page.isAcross { beside[old.id] = old.spread; if old.side == .left { across[old.spread] = placed[old.id] } }
        }
        for i in photos.indices {
            guard case .page(let page) = photos[i].home else { continue }
            // It may come from the right page, and the others of both pages go to the tray.
            let spread = beside[page]
            guard let new = (spread.flatMap { across[$0] } ?? placed[page])?[photos[i].photo.id] else { if spread != nil { photos[i].place.opacity = 0 }; continue }
            photos[i].place.rect = new.place.rect
            photos[i].crop = new.crop
        }
    }
}
