import AppKit
import BookCore
import SwiftUI

/// What the tools do with a photo and with a page: use, crop, take away, add and move.
extension Tools {
    // MARK: Photos

    /// A click on a photo in the side bar. It takes the place of the selected one, which is loose then, or changes places with it if it is in the
    /// book already. With only a page selected it joins that page.
    func use(_ photo: Photo) {
        endTyping(); endCrop(keep: true)
        if let side { if side != .spine { keep(.photo(photo)) }; return }
        guard let page else { return putOnPage(photo) }
        let was = model.year.page(of: photo.id)?.id, isUsed = was != nil
        if !isUsed, !model.loose.values.contains(where: { $0.contains { $0.id == photo.id } }), !model.offered.values.contains(where: { $0.contains { $0.id == photo.id } }) { brought.insert(photo.id) }
        if let old = selectedPhoto, old.home == .page(page.id) {
            if old.photo.id == photo.id { return }
            change { year in
                let pages = year.drop(photo, on: isUsed ? .swap(old.photo.id) : .replace(old.photo.id))
                if !isUsed, self.brought.contains(old.photo.id), let month = self.month { year.edit(month: month) { $0.aside.removeAll { $0.id == old.photo.id } } }
                return pages
            }
            if let was, was != page.id, let number = number(of: was) { stage.say(String(localized: "Swapped with a photo on page \(number)")) }
        } else if !page.placed.contains(where: { $0.id == photo.id }) { change { $0.drop(photo, on: .add(page.id)) }; sayMoved(to: page.id) }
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
        cropping = Cropping(photo: id, home: spot.home, book: model.year.year, placed: seat, start: seat.focus)
        stage.toolsChanged(); hands.place()
    }
    func endCrop(keep: Bool) {
        guard let done = cropping else { return }
        cropping = nil
        if keep, done.book == model.year.year, done.placed.focus != done.start {
            let focus = done.placed.focus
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
    /// The app chooses the visible part again. Like every step of a crop it is in the book once that is done.
    func resetCrop() {
        guard cropping != nil else { return }
        cropping!.placed.focus = nil
        stage.toolsChanged()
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
        if side != nil, stage.focused.photo != nil, model.refusesCover() { return }
        if let side, stage.focused.photo != nil { stage.select(nil, page: stage.focused.page); change { $0.cover.setPhoto(nil, on: side); return [] }; stage.say(String(localized: "Taken off the cover")) } else { stage.removeSelected(); stage.refresh() }
    }
    /// A loose photo joins the open page with the fewest photos, or the page it is given.
    func putOnPage(_ photo: Photo, _ chosen: UUID? = nil) {
        // In Flow loose photos lie among several spreads, and the one they are nearest to is meant.
        let middle = stage.scene.photos.first { $0.photo.id == photo.id && $0.home.isLoose }?.place.rect.middle
        func far(_ page: PageSpot) -> Double { middle.map { hypot(page.place.rect.midX - $0.x, page.place.rect.midY - $0.y) } ?? 0 }
        let near = stage.kind == .flow ? stage.scene.pages.filter { $0.month != nil && $0.place.opacity > 0.5 }.min { far($0) < far($1) }?.spread : nil
        let open = stage.scene.pages.filter { $0.spread == near ?? stage.focused.spread && $0.month != nil }.compactMap { model.year.page($0.id) }
        guard let page = chosen ?? open.min(by: { $0.placed.count < $1.placed.count })?.id else {
            // At the cover no page is open: it goes to its own month.
            guard let page = model.putInItsMonth(photo) else { return NSSound.beep() }
            stage.refresh(); follow(to: page); sayMoved(to: page)
            return
        }
        change { $0.drop(photo, on: .add(page)) }
        if let new = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home == .page(page) }) { stage.select(new.id, page: page); sayMoved(to: page) }
    }

    // MARK: Pages

    func addPage() {
        var new: UUID?
        if let id = stage.focused.page, page != nil { change { new = $0.edit(monthOf: id) { $0.addPage(after: id) }; return [] } }
        else if let month = stage.emptyMonth { change { new = $0.addPage(in: month); return [] } }
        if let new, model.year.page(new) != nil { follow(to: new); stage.say(String(localized: "Page added")) }
    }
    /// The first page of a month that has none, by hand.
    var canStartPages: Bool { stage.emptyMonth.map { !model.isFilling($0) } ?? false }
    private func follow(to page: UUID) {
        guard let spread = model.year.spreads.first(where: { $0.left?.id == page || $0.right?.id == page }) else { return }
        if spread.id != stage.focused.spread { stage.fly(to: .spread(spread.id)) }
        stage.select(nil, page: page)
    }
    /// The page this many places on in its month, for `movePage`.
    private func neighbour(_ step: Int) -> UUID? {
        guard let id = pageAtHand, let pages = model.year.months.first(where: { $0.pages.contains { $0.id == id } })?.pages,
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
    /// The book has numbers, but on the selected page something lies where its number would stand.
    var isPageNumberCovered: Bool {
        guard let numbers = model.year.pageNumbers, let id = page?.id, let shown = model.year.shownPage(id), let at = model.year.pages.firstIndex(where: { $0.id == id }) else { return false }
        let words = shown.words
        return !(shown.placed.isEmpty && words.isEmpty) && shown.words(with: numbers[at]).count == words.count
    }
    var canHavePageNumbers: Bool { !model.year.pages.isEmpty && !model.year.unreadable.contains(.cover) }
    func removePage() {
        guard let id = stage.focused.page, canRemovePage else { return }
        endTyping(); endCrop(keep: false)
        stage.select(nil, page: nil)
        change { $0.edit(monthOf: id) { $0.deletePage(id) }; return [] }
        stage.say(String(localized: "Page removed"))
    }
}
