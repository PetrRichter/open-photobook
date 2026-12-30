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
    var open: Tab?
    /// Photos from everywhere in Apple Photos, for the side bar.
    @ObservationIgnored private(set) lazy var browser = Browser(self)
    /// Proposes words when asked.
    @ObservationIgnored private(set) lazy var suggester = Suggester(self)
    /// The page the open side bar works on when nothing is selected.
    @ObservationIgnored private var lastPage: UUID?
    /// The text the side bar sets while none is typed.
    var part = Field.Part.title
    var scope = Scope.page { didSet { stopTrying() } }
    var tried: Choice?
    @ObservationIgnored var trial: (result: Outcome, of: YearBook)?
    var cropping: Cropping?
    var typing: Field?
    @ObservationIgnored var typingNumber = 0
    /// The selected note, also while it is typed.
    var note: Field?
    /// The note in the hand, or one that waits for its first letter: laid over the scene, not in the book.
    var held: (page: UUID, note: Note)?
    var grasp: Grasp?
    /// New words at the foot of a photo: while they are typed their last line stays where it is, or they would leave the photo.
    @ObservationIgnored var growsUp: UUID?
    /// The next one is made like the last one.
    @ObservationIgnored var newKind = Note.Kind.paper
    /// Back and spine lie beside the front.
    var isCoverOpen = false
    var isTrayOpen = false
    /// Automatic layouts for pages that are not in the book like this.
    var laidOut: [Page: Page] = [:]
    @ObservationIgnored var asked: Set<Page> = []
    /// Photos from another album that a choice here has brought into the book. One that is replaced again leaves nothing behind.
    @ObservationIgnored var brought: Set<String> = []
    /// The photo that is looked at closely, as large as the window.
    var closer: PhotoID?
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

    /// Beside the open pages, and as long as it is unfolded. The back of the closed book has no pages to work on.
    var hasRail: Bool { _ = stage.sceneNumber; return open != nil || stage.focused.isClose && !stage.focused.isAtBack && (stage.focused.page != nil || stage.focused.photo != nil || stage.kind != .flow || !stage.isHome) }

    /// Unfolds this part of the side bar; nil folds it, and so does the part that is open already.
    func show(_ tab: Tab?) {
        let new = tab == open ? nil : tab
        guard new != open, new == nil || !stage.focused.isAtBack else { return }
        if new != nil { stage.desk.close() }  // it stands at the same edge
        stopTrying(); endCrop(keep: true)
        if new != .text { endTyping() } else if typing == nil, stage.focused.photo != nil, side == nil, page != nil { part = .captions }
        open = new
        if new != nil { selectSomething() }
        stage.makeRoom(new == nil ? 0 : Rail.openRoom(in: stage))
    }
    /// All photos of the open chapter that are on no page, in the side bar.
    func showLoose() {
        if let month = stage.month { browser.choose(.chapter(month)) }
        browser.onlyNew = true
        if open != .photos { show(.photos) }
    }
    /// While the side bar is open there is always a page it works on.
    private func selectSomething() {
        guard open != nil, stage.focused.isClose, stage.focused.page == nil, stage.focused.photo == nil, stage.drag == nil else { return }
        let pages = stage.scene.pages.filter { $0.spread == stage.focused.spread && $0.place.opacity > 0.5 }
        // An empty page beside a full one is rarely meant.
        let page = pages.first { $0.id == lastPage } ?? pages.first { !(model.year.page($0.id)?.placed.isEmpty ?? true) } ?? pages.first
        if let page { stage.select(nil, page: page.id) }
    }
    func finish() { stopTrying(); endTyping(); endCrop(keep: true) }
    /// Escape and the Back button fold the side bar before anything else. A crop is only thrown away by Escape itself, see `key`.
    func back() -> Bool {
        if open == nil { return false }
        endTyping(); endCrop(keep: true)
        if browser.isChoosing { withAnimation(Rail.spring) { browser.isChoosing = false } } else { show(nil) }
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
        scope = isFar || stage.kind == .flow && stage.isHome ? .book : .page  // the top of Flow is the cover, with the whole year under it
        let isOnIt = chosen != nil && (chosen == spread.left?.id || chosen == spread.right?.id || side != nil)
        stage.select(nil, page: isOnIt ? chosen : spread.month == nil ? coverID : spread.left?.id ?? spread.right?.id)
        show(.colours)
    }

    /// Called when the scene, the selection or the book changed: whatever has lost its place ends, the rest follows.
    func follow() {
        guard hands != nil else { return }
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
    func forget(_ photos: Set<String>) { for id in photos { thumbs[id] = nil; wanted.remove(id) } }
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
