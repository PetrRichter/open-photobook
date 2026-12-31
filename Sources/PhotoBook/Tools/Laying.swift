import AppKit
import BookCore
import SwiftUI

/// What is laid over the scene and is not in the book: what is tried on, the crop, the note in the hand and the opened cover.
extension Tools {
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
        // Carried over to another page it is still in the book where it was.
        if let held, let home = grasp?.home.page, home != held.page, var page = pages[home] ?? stage.year.page(home) { var gone = held.note; gone.text = ""; page.put(gone); pages[home] = page }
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
            place.rect = Self.openedFront(place.rect, sheet, roomForCover, margin: 44 / stage.camera.zoom)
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
            // The back reaches a millimetre under the spine: where they only met, between two pixels, the closed book behind them showed through.
            let isBack = id == Self.backID, width = (board.width + (isBack ? 1 : 0)) * k
            let rect = CGRect(x: place.rect.minX + (board.x - sheet.trimmedFront.x) * k, y: place.rect.minY, width: width, height: place.rect.height)
            // The front lies on top while it moves. The spine is so little above the back that its shadow stays under it.
            let new = year.boardSpots(isBack ? .back : .spine, at: Place(rect: rect, opacity: place.opacity, depth: place.depth - (isBack ? 1 : 0.98)), spread: spread)
            scene.pages.append(new.page)
            if let photo = new.photo { scene.photos.append(photo) }
        }
    }
    /// What is in the window; in Live only the book's side of it, or the back would lie over the photos.
    private var roomForCover: CGRect {
        let all = stage.camera.visible(stage.size)
        guard stage.kind == .live, let frame = (stage.placement as? LivePlacement)?.frame(stage.size), !frame.isSmall else { return all }
        // Beside the folded bar the open pages, the switch under them and the button over them go a little nearer to it (`LiveFrame.page`): one middle for all.
        let right = stage.inset > 0 ? 0 : Rail.room - LiveFrame.nearer
        let width: Double = all.width - frame.split - right
        // Beside a wide grid in a small window the cover would be too small to work on.
        return width < 220 ? all : CGRect(x: all.minX + frame.split, y: all.minY, width: width, height: all.height)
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
    /// From the back of the closed book, where nothing can be changed, to the cover laid open with the back selected.
    func editBack(then act: @escaping () -> Void = {}) {
        guard let cover = model.year.spreads.first?.id else { return }
        stage.arrive(at: cover) { [weak self] in
            self?.openCover(true); self?.select(.back)
            act()
        }
    }
}

extension YearBook {
    /// The back or the spine of the opened cover, lying there. The place may be wider than the board: what is on it stays as large and where it is.
    func boardSpots(_ side: Cover.Side, at place: Place, spread: UUID) -> (page: PageSpot, photo: PhotoSpot?) {
        let sheet = self.sheet, board = side == .back ? sheet.trimmedBack : sheet.trimmedSpine, k = place.rect.height / board.height
        let words = cover.items(on: sheet).compactMap { item -> Cover.Item? in
            guard case .text(let string, let font, let size, let s, let turned) = item, s.x >= board.x, s.x < board.x + board.width else { return nil }
            return .text(string, font: font, size: size, Slot(x: s.x - board.x, y: s.y - board.y, width: s.width, height: s.height), turned: turned)
        }
        let page = PageSpot(id: side == .back ? Tools.backID : Tools.spineID, side: .front, paper: cover.look.paper, ink: cover.look.ink, words: words, width: place.rect.width / k, month: nil, spread: spread, place: place)
        guard side == .back, let placed = cover.placed(.back, on: sheet) else { return (page, nil) }
        let (inner, crop) = placedPhoto(placed, inside: board, rect: CGRect(x: place.rect.minX, y: place.rect.minY, width: board.width * k, height: place.rect.height))
        return (page, PhotoSpot(id: PhotoNames.cover(.back, placed.id), photo: placed.photo, home: .cover(.back), place: Place(rect: inner, opacity: place.opacity, depth: place.depth), crop: crop))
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
        var there: Set<String> = []  // on some page already
        for i in photos.indices {
            guard case .page(let page) = photos[i].home else { continue }
            there.insert(photos[i].photo.id)
            // It may come from the right page, and the others of both pages go to the tray.
            let spread = beside[page]
            guard let new = (spread.flatMap { across[$0] } ?? placed[page])?[photos[i].photo.id] else { if placed[page] != nil { photos[i].place.opacity = 0 }; continue }
            photos[i].place.rect = new.place.rect
            photos[i].crop = new.crop
            photos[i].edge = new.edge
        }
        // Photos that would join a page come from where they lie loose, or appear on it. What a view holds back while a month fills itself is in the book already.
        for page in pages {
            let joining = (placed[page.id] ?? [:]).values.filter { !there.contains($0.photo.id) }.sorted { $0.photo.id < $1.photo.id }
            if joining.isEmpty { continue }
            let known = Set(year.page(page.id)?.placed.map(\.id) ?? [])
            for new in joining where !known.contains(new.photo.id) {
                let at = photos.firstIndex { $0.photo.id == new.photo.id && $0.home.isLoose && !$0.id.isInGrid }
                var place = page.place
                place.rect = new.place.rect
                let spot = PhotoSpot(id: at.map { photos[$0].id } ?? PhotoID(photo: new.photo.id), photo: new.photo, home: new.home, place: place, crop: new.crop, edge: new.edge)
                if let at { photos[at] = spot } else if !photos.contains(where: { $0.id == spot.id }) { photos.append(spot) }
            }
        }
    }
}
