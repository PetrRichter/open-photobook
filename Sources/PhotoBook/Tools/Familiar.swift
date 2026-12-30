import AppKit
import BookCore

// What people know from Apple Photos: Space looks closer, the arrow keys go from photo to photo, C crops, and a click with Control shows what can be done.

extension Tools {
    /// Space: the photo the hand means, as large as the window; Space again puts it back. From far away it opens the pages.
    func lookCloser() {
        if closer != nil { return endCloser() }
        guard stage.focused.isClose else {
            let spreads = model.year.spreads, id = stage.focused.hoveredSpread ?? stage.focused.spread
            if let spread = spreads.first(where: { $0.id == id }) ?? spreads.first(where: { $0.month != nil }) { stage.fly(to: .spread(spread.id)) }
            return
        }
        if stage.focused.photo == nil, let point = stage.pointsAt, case .photo(let photo) = stage.hit(point) { stage.select(photo.id, page: photo.home.page ?? stage.focused.page) }
        if let photo = selectedPhoto { endTyping(); endCrop(keep: true); look(at: photo.id) }
    }

    /// The photo in the middle of the window, whole, over everything else.
    func layCloser(over scene: inout StageScene) {
        guard let closer, let at = scene.photos.firstIndex(where: { $0.id == closer }) else { return }
        let room = CGRect(x: Rail.room + 14, y: 66, width: max(stage.size.width - 2 * Rail.room - 28, 100), height: max(stage.size.height - 166, 100)), aspect = scene.photos[at].photo.aspect
        let width = min(room.width, room.height * aspect), k = 1 / stage.camera.zoom, middle = stage.camera.toSpace(room.middle, stage.size)
        var photo = scene.photos[at]
        photo.crop = Crop(); photo.edge = nil; photo.mark = Mark()
        photo.place = Place(rect: CGRect(x: middle.x - width * k / 2, y: middle.y - width * k / aspect / 2, width: width * k, height: width * k / aspect), corner: 4 * k, lift: 1, depth: 60)
        scene.photos[at] = photo
        scene.veil = 0.9; scene.veilDepth = 59
    }

    /// The photo before or after the selected one on the open pages; false at the end, where the next pages come.
    func selectPhoto(_ step: Int) -> Bool {
        guard let now = selectedPhoto else { return false }
        let pages = stage.scene.pages.filter { $0.spread == stage.focused.spread && $0.place.opacity > 0.5 }
        let photos = now.home.isLoose ? stage.scene.photos.filter { $0.home == now.home && !$0.id.isInGrid && $0.place.opacity > 0.3 } : pages.flatMap { page in stage.scene.photos.filter { $0.home == .page(page.id) } }
        guard let at = photos.firstIndex(where: { $0.id == now.id }), photos.indices.contains(at + step) else { return false }
        stage.select(photos[at + step].id, page: photos[at + step].home.page)
        return true
    }

    // MARK: The menu under a click with Control, or with two fingers

    func menu(for hit: Hit?) -> NSMenu? {
        guard stage.drag == nil, stage.intro.scene == nil, let hit else { return nil }
        endTyping(); endCrop(keep: true); endCloser()
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ name: String, _ icon: String, isOn: Bool = true, _ action: @escaping () -> Void) {
            let item = ActionItem(name, action)
            item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil); item.isEnabled = isOn
            menu.addItem(item)
        }
        func line() { menu.addItem(.separator()) }
        /// The pages of the book lie open under the hand, so the tools fit.
        func isOpen(_ page: UUID?) -> Bool { stage.focused.isClose && (stage.kind == .flow || stage.page(page)?.spread == stage.focused.spread) }

        switch hit {
        case .photo(let photo) where photo.home.isLoose:
            guard stage.focused.isClose || stage.kind == .live else { return nil }
            let number = model.year.pages.firstIndex { $0.placed.contains { $0.id == photo.photo.id } }
            add(String(localized: "Put on Page"), "plus", isOn: number == nil) { self.putOnPage(photo.photo) }
            if !photo.id.isInGrid { stage.select(photo.id, page: nil); add(String(localized: "Look Closer"), "plus.magnifyingglass") { self.look(at: photo.id) } }
        case .photo(let photo) where isOpen(photo.home.page ?? coverID):
            let side: Cover.Side? = if case .cover(let side) = photo.home { side } else { nil }, isOnCover = side != nil
            stage.select(photo.id, page: side.flatMap { id(of: $0) } ?? photo.home.page)
            add(String(localized: "Replace…"), "arrow.triangle.2.circlepath") { if self.open != .photos { self.show(.photos) } }
            add(String(localized: "Choose Visible Part"), "crop") { self.startCrop() }
            if let field = caption { add(string(field).isEmpty ? String(localized: "Add Caption") : String(localized: "Edit Caption"), isLocked(field) ? "lock.fill" : "text.below.photo") { self.type(field) } }
            if !isOnCover {
                add(String(localized: "Add Note on Photo"), hasLockedWords ? "lock.fill" : "character.textbox") { self.addWordsOnPhoto() }
                let isAcross = isAcross
                add(isAcross ? String(localized: "Put Back on One Page") : String(localized: "Lay across Both Pages"), "rectangle.split.2x1", isOn: canLayAcross) { self.setAcross(!isAcross) }
            }
            add(String(localized: "Look Closer"), "plus.magnifyingglass") { self.look(at: photo.id) }
            line()
            add(isOnCover ? String(localized: "Take off the Cover") : String(localized: "Take off the Page"), "minus.circle") { self.removePhoto() }
        case .page(let page) where isOpen(page.id):
            stage.select(nil, page: page.id)
            for field in fields(of: page.id) where ![.captions, .notes].contains(field.part) {
                add(string(field).isEmpty ? field.add : field.edit, "textformat") { self.type(field) }
            }
            if self.page != nil { add(String(localized: "Add Note"), hasLockedWords ? "lock.fill" : "note.text.badge.plus") { self.addNote() } }
            if side == .back, model.year.cover.back == nil { add(String(localized: "Add Photo"), "photo.badge.plus") { if self.open != .photos { self.show(.photos) } } }
            line()
            add(String(localized: "Layouts"), "rectangle.3.group") { if self.open != .layouts { self.show(.layouts) } }
            add(String(localized: "Looks"), "paintpalette") { if self.open != .colours { self.show(.colours) } }
            if self.page != nil {
                line()
                add(String(localized: "Add Empty Page"), "plus") { self.addPage() }
                add(String(localized: "Move Page Back"), "arrow.left", isOn: canMovePage(-1)) { self.movePage(-1) }
                add(String(localized: "Move Page Forward"), "arrow.right", isOn: canMovePage(1)) { self.movePage(1) }
                line()
                add(String(localized: "Remove Page"), "trash", isOn: canRemovePage) { self.removePage() }
            }
        case .photo, .page:
            let page: PageSpot? = if case .page(let page) = hit { page } else if case .photo(let photo) = hit { stage.page(photo.home.page) ?? stage.scene.pages.first { $0.month == nil } } else { nil }
            guard let page, stage.kind == .canvas else { return nil }
            add(page.month == nil ? String(localized: "Open the Cover") : String(localized: "Open These Pages"), "book") { self.stage.fly(to: .spread(page.spread)) }
        case .label: return nil
        }
        return menu
    }
}
