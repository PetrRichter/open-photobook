import AppKit
import BookCore
import SwiftUI

/// Something that can be tried on with the pointer and kept with a click.
enum Choice: Hashable { case layout(LayoutTemplate?), across(Bool), count(Int), border(Page.Border), look(Look), text(Field, TextChange), words(Field, String), noteKind(Field, Note.Kind), titlePlace(Page.TitlePlace), design(Cover.Design), coverPlace(Cover.Place), photo(Photo) }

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
    var open: Tab? { didSet { if choseBook, open != .colours { scope = .page } } }  // a click on a text opens its part without `show`
    /// Photos from everywhere in Apple Photos, for the side bar.
    @ObservationIgnored private(set) lazy var browser = Browser(self)
    /// Proposes words when asked.
    @ObservationIgnored private(set) lazy var suggester = Suggester(self)
    /// The page the open side bar works on when nothing is selected.
    @ObservationIgnored private var lastPage: UUID?
    /// The text the side bar sets while none is typed.
    var part = Field.Part.title
    var scope = Scope.page { didSet { choseBook = false; stopTrying() } }
    /// `showLooks` has set the scope to the whole book by itself: only for the looks, not for what is opened after them.
    @ObservationIgnored private var choseBook = false
    var tried: Choice?
    @ObservationIgnored var trial: (result: Outcome, of: YearBook)?
    var cropping: Cropping?
    var typing: Field?
    @ObservationIgnored var typingNumber = 0
    /// The caption typed last: while no photo is selected the side bar stays with it.
    var lastCaption: Field?
    /// The spine as it was when the typing of the cover's title began, if the two go together.
    @ObservationIgnored var spineBefore: String?
    /// The selected note, also while it is typed.
    var note: Field?
    /// The note in the hand, or one that waits for its first letter: laid over the scene, not in the book.
    var held: (page: UUID, note: Note)?
    var grasp: Grasp?
    /// New words at the foot of a photo: while they are typed their last line stays where it is, or they would leave the photo.
    @ObservationIgnored var growsUp: UUID?
    /// The next one is made like the last one.
    @ObservationIgnored var newKind = Note.Kind.paper
    /// What Copy or Cut has taken, for Paste.
    var copiedNote: Note?
    /// Back and spine lie beside the front.
    var isCoverOpen = false
    var isTrayOpen = false
    /// Automatic layouts for pages that are not in the book like this.
    var laidOut: [Page: Page] = [:]
    @ObservationIgnored var asked: Set<Page> = []
    /// Photos from another album that a choice here has brought into the book. One that is replaced again leaves nothing behind.
    @ObservationIgnored var brought: Set<String> = []
    /// The book they were brought into.
    @ObservationIgnored var broughtInto: Int?
    /// The photo that is looked at closely, as large as the window.
    var closer: PhotoID?
    func look(at photo: PhotoID) { closer = photo; stage.toolsChanged() }
    func endCloser() {
        if closer == nil { return }
        closer = nil
        // Book does not show the photos of the tray on its stage, so nothing unseen stays selected.
        if stage.kind.hasTray, selectedPhoto?.home.isLoose == true { stage.select(nil, page: nil) }
        stage.toolsChanged()
    }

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

    nonisolated static let backID = UUID(), spineID = UUID()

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
    /// Also before anything is selected there, so that the side bar's words do not change under the pointer.
    var isAtCover: Bool {
        _ = stage.sceneNumber
        if side != nil { return true }
        guard stage.focused.page == nil, let spread = stage.focused.spread else { return false }
        return spread == coverID  // the cover is one page, and its spread has the same id
    }
    var coverID: UUID? { stage.scene.pages.first { $0.month == nil }?.id }
    func id(of side: Cover.Side) -> UUID? { side == .back ? Self.backID : side == .spine ? Self.spineID : coverID }
    var month: Int? { stage.page(stage.focused.page)?.month }
    var sheet: CoverSheet { model.year.sheet }
    /// Not the empty page that fills up a month: that one is worked out.
    var canRemovePage: Bool { canRemove(stage.focused.page) }
    func canRemove(_ id: UUID?) -> Bool { !isBeingMade(id) && isKept(id) }
    /// It is in the book, not only worked out.
    func isKept(_ id: UUID?) -> Bool { id.map { id in model.year.months.contains { $0.pages.contains { $0.id == id } } } ?? false }

    /// The pages of this page's month are being made, and take the place of those that are there: whatever is changed on it now would be gone.
    func isBeingMade(_ page: UUID?) -> Bool {
        guard let month = stage.page(page)?.month else { return false }
        return model.isFilling(month)
    }
    /// The same for whoever is about to change it, who hears and sees why nothing happens.
    func isRefused(_ page: UUID?) -> Bool {
        guard isBeingMade(page) else { return false }
        stage.refuse()
        return true
    }

    // MARK: The side bar

    /// Beside the open pages, and as long as it is unfolded. The back of the closed book has no pages to work on.
    var hasRail: Bool {
        _ = stage.sceneNumber
        // Where the photos take the whole window in Live, it would lie on them, on their scroller and on the handle that brings the book back.
        if open == nil, stage.kind == .live, (stage.placement as? LivePlacement)?.shown.isSmall == true { return false }
        return open != nil || stage.focused.isClose && !stage.focused.isAtBack && (stage.focused.page != nil || stage.focused.photo != nil || stage.kind != .flow || !stage.isHome)
    }

    /// Unfolds this part of the side bar; nil folds it, and so does the part that is open already.
    func show(_ tab: Tab?) {
        let new = tab == open ? nil : tab
        guard new != open, new == nil || !stage.focused.isAtBack else { return }
        if new != nil { stage.desk.close() }  // it stands at the same edge
        stopTrying(); endCrop(keep: true)
        if new != .text { endTyping() } else if typing == nil, stage.focused.photo != nil, side == nil, page != nil { part = .captions }
        open = new
        ScrollBars.shared.look()
        if new != nil { selectSomething() }
        stage.makeRoom(new == nil ? 0 : Rail.openRoom(in: stage))
    }
    /// All photos of the open chapter that are on no page, in the side bar.
    func showLoose() {
        if let month = stage.month { browser.choose(.chapter(month)) }
        browser.onlyNew = true
        if open != .photos { show(.photos) }
    }
    /// While the side bar is open and a page is in sight there is always one it works on.
    private func selectSomething() {
        guard open != nil, stage.focused.page == nil, stage.focused.photo == nil, stage.drag == nil, let page = pageAtHand else { return }
        stage.select(nil, page: page)
    }
    private var openPages: [PageSpot] { stage.scene.pages.filter { $0.spread == stage.focused.spread && $0.place.opacity > 0.5 } }
    /// The selected page, or as long as there is none the one of the open pages that is meant.
    var pageAtHand: UUID? {
        // Scrolling makes no new scene: what is in sight is looked at again when it begins and ends.
        _ = stage.sceneNumber; _ = stage.isMoving
        if let page = stage.focused.page { return page }
        guard stage.focused.isClose else { return nil }
        // An empty page beside a full one is rarely meant.
        // Beside a month without pages, Flow's nearest ones may lie outside the window: nothing is done to what nobody sees.
        let isFlow = stage.kind == .flow
        let pages: [PageSpot] = openPages.filter { !isFlow || isInSight($0.place.rect) }
        let last = pages.first { $0.id == lastPage }, full = pages.first { !(model.year.page($0.id)?.placed.isEmpty ?? true) }
        return (last ?? full ?? pages.first)?.id
    }
    /// Does something with that page, which is selected then.
    func atHand(_ act: () -> Void) {
        if stage.focused.page == nil, let page = pageAtHand { stage.select(nil, page: page) }
        act()
    }
    /// The page the open side bar works on gets a thin line, if another page lies beside it and nothing on it is selected.
    var markedPage: UUID? {
        guard open != nil, let page = stage.focused.page, stage.focused.isClose, stage.focused.photo == nil, note == nil, typing == nil, closer == nil else { return nil }
        let pages = openPages
        return pages.count > 1 && pages.contains { $0.id == page } ? page : nil
    }
    func finish() { stopTrying(); endTyping(); endCrop(keep: true) }
    /// Escape and the Back button fold the side bar before anything else. A crop is only thrown away by Escape itself, see `key`.
    func back() -> Bool {
        if open == nil { return false }
        endTyping(); endCrop(keep: true)
        if browser.isChoosing { withAnimation(stage.barSpring) { browser.isChoosing = false } } else { show(nil) }
        return true
    }

    /// From the top of the window: the looks, tried on right where they are chosen. From far away they are for the whole book.
    func showLooks() {
        endTyping(); endCrop(keep: true)
        if open == .colours { return show(nil) }
        if stage.focused.isAtBack { return editBack { [weak self] in self?.scope = .page; self?.show(.colours) } }
        let spreads = model.year.spreads, isFar = !stage.focused.isClose, chosen = stage.focused.page
        guard let spread = spreads.first(where: { $0.id == stage.focused.spread }) ?? spreads.first(where: { $0.month != nil }) else { return }
        if (stage.placement as? FlowPlacement)?.openPages(stage) == true || isFar { stage.fly(to: .spread(spread.id)) }
        let isWanted = scope == .book && !choseBook  // by hand, before
        scope = isFar || stage.kind == .flow && stage.isHome ? .book : .page  // the top of Flow is the cover, with the whole year under it
        choseBook = scope == .book && !isWanted
        let isOnIt = chosen != nil && (chosen == spread.left?.id || chosen == spread.right?.id || side != nil)
        stage.select(nil, page: isOnIt ? chosen : spread.month == nil ? coverID : spread.left?.id ?? spread.right?.id)
        show(.colours)
    }

    /// Called when the scene, the selection or the book changed: whatever has lost its place ends, the rest follows.
    func follow() {
        guard hands != nil else { return }
        // Its month is being made again: letters and crops would come to nothing.
        if let typing, isBeingMade(typing.page) { endTyping() }
        if let cropping, isBeingMade(cropping.home.page) { endCrop(keep: false) }
        if closer != nil, closer != stage.focused.photo { closer = nil; stage.toolsChanged() }
        letGoOfWhatIsGone()
        if stage.isMoving { stopTrying() } else if let tried, let of = trial?.of, of != model.year {
            // Only a photo's subject was found meanwhile: what is tried on stays, now with it.
            if model.year.isLike(of) { trial = (outcome(tried), model.year); stage.toolsChanged() } else { stopTrying() }
        }
        if let cropping, stage.focused.photo != cropping.photo || !stage.focused.isClose { endCrop(keep: true) }
        // In Book the closed book stands there again as soon as nothing of the cover is selected.
        let isPutAway = stage.kind == .book && open == nil && stage.drag == nil && stage.focused.page == nil && stage.focused.photo == nil
        if isCoverOpen, stage.focused.spread != coverID || !stage.focused.isClose || isPutAway { isCoverOpen = false; stage.toolsChanged() }
        if open != nil, stage.focused.isAtBack { show(nil) }
        if let now = note, self.note(now) == nil || !stage.focused.isClose || stage.focused.photo != nil || stage.focused.page != now.page {
            if typing == now { endTyping() }
            note = nil; grasp = nil; held = nil
        }
        // In Book and Live a page that was turned away is still in the scene, unseen.
        if let typing { if stage.focused.isClose, let spot = spot(of: typing), isOpen(spot) { hands.take(string(typing)) } else { endTyping() } }
        if let page = stage.focused.page { lastPage = page }
        if open != nil, !stage.isMoving { if stage.focused.isClose { selectSomething() } else { show(nil) } }
        hands.place()
    }

    @ObservationIgnored private var wasMoving = false
    @ObservationIgnored private var restedInset = 0.0
    /// Flow scrolls on with a page selected. Once it rests and the page is out of sight, no key or command should still work on it.
    /// Only then: Tab may select a photo that is not in the window yet, and the side bar moves the book by itself.
    private func letGoOfWhatIsGone() {
        let hasLanded = wasMoving && !stage.isMoving, isSameRoom = stage.inset == restedInset
        wasMoving = stage.isMoving
        if !stage.isMoving { restedInset = stage.inset }
        guard hasLanded, isSameRoom, stage.kind == .flow, typing == nil, cropping == nil, closer == nil, stage.drag == nil else { return }
        let rect: CGRect?
        if let id = stage.focused.photo { rect = stage.scene.photos.first { $0.id == id }?.place.rect }
        else if let id = stage.focused.page { rect = stage.page(id)?.place.rect } else { return }
        if let rect, isInSight(rect) { return }
        stage.select(nil, page: nil)
    }

    // MARK: Small pictures

    /// These photos were edited in Apple Photos.
    func forget(_ photos: Set<String>) { for id in photos { thumbs[id] = nil }; outdated.formUnion(loading.intersection(photos)) }
    private var thumbs: [String: CGImage] = [:]
    /// Not asked for yet, the newest last; and those on their way.
    @ObservationIgnored private var waiting: [Photo] = []
    @ObservationIgnored private var loading: Set<String> = []
    /// Edited while they were on their way: what comes may be the old picture.
    @ObservationIgnored private var outdated: Set<String> = []
    /// When each small picture was last shown. All that are in sight are shown anew whenever one arrives.
    @ObservationIgnored private var lastShown: [String: Int] = [:]
    @ObservationIgnored private var shows = 0
    /// A small picture for the controls; the grey page shows until it is there. What was only scrolled past is not loaded any more.
    func thumb(_ photo: Photo) -> CGImage? {
        if let known = thumbs[photo.id] { shows += 1; lastShown[photo.id] = shows; return known }
        if !loading.contains(photo.id) {
            waiting.removeAll { $0.id == photo.id }
            waiting.append(photo)
            if waiting.count > 60 { waiting.removeFirst() }
            loadThumbs()
        }
        return nil
    }
    #if CHECKS
    /// Whatever is in sight has its small picture.
    var hasAllThumbs: Bool { loading.isEmpty && waiting.isEmpty }
    #endif
    private func loadThumbs() {
        while loading.count < 6, let photo = waiting.popLast() {
            loading.insert(photo.id)
            Task {
                let image = await model.library.quick(photo.id, pixels: 200)
                loading.remove(photo.id)
                if outdated.remove(photo.id) != nil { waiting.append(photo) } else if let image { keep(image, of: photo.id) }
                loadThumbs()
            }
        }
    }
    private func keep(_ image: CGImage, of id: String) {
        var all = thumbs
        if all.count >= 900 {  // the half that was not in sight for the longest time
            for old in all.keys.sorted(by: { lastShown[$0, default: 0] < lastShown[$1, default: 0] }).prefix(all.count / 2) { all[old] = nil; lastShown[old] = nil }
        }
        all[id] = image
        shows += 1; lastShown[id] = shows
        thumbs = all
    }
}
