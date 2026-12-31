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
        if isRefused(stage.focused.page) { return }
        guard let page else { return putOnPage(photo) }
        if broughtInto != model.year.year { broughtInto = model.year.year; brought = [] }
        let was = model.year.page(of: photo.id)?.id, isUsed = was != nil
        if !isUsed, !model.loose.values.contains(where: { $0.contains { $0.id == photo.id } }), !isOffered(photo.id) { brought.insert(photo.id) }
        if let old = selectedPhoto, old.home == .page(page.id) {
            if old.photo.id == photo.id { return }
            let isOnlyTried = brought.contains(old.photo.id) && !isOffered(old.photo.id)
            change { year in
                let pages = year.drop(photo, on: isUsed ? .swap(old.photo.id) : .replace(old.photo.id))
                if !isUsed, isOnlyTried, let month = self.month { year.edit(month: month) { $0.aside.removeAll { $0.id == old.photo.id } } }
                return pages
            }
            if let was, was != page.id, let number = number(of: was) { stage.say(String(localized: "Swapped with a photo on page \(number)")) }
        } else if !page.placed.contains(where: { $0.id == photo.id }) { change { $0.drop(photo, on: .add(page.id)) }; sayMoved(to: page.id) }
        if let new = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home == .page(page.id) }) { stage.select(new.id, page: page.id) }
    }
    /// It belongs to a month of this book, and lies in its tray by itself when it is on no page.
    private func isOffered(_ id: String) -> Bool { model.offered.values.contains { $0.contains { $0.id == id } } }
    /// Takes a photo out of the side bar onto the stage, where it is dragged like any other.
    func pickUp(_ photo: Photo, at point: CGPoint) {
        endTyping(); endCrop(keep: true)
        let at = stage.camera.toSpace(point, stage.size), side = 78 / stage.camera.zoom
        let known = stage.scene.photos.first { if case .cover = $0.home { false } else { $0.photo.id == photo.id && !$0.id.isInGrid && $0.id.copy == 0 } }
        stage.pickUp(known ?? PhotoSpot(id: PhotoID(photo: photo.id), photo: photo, home: .loose(0), place: Place(rect: CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side))), at: point, isFromSideBar: true)
    }

    func startCrop() {
        endCloser()
        guard cropping == nil, let id = stage.focused.photo, let spot = stage.scene.photos.first(where: { $0.id == id }), let seat = seat(of: spot), !isRefused(spot.home.page) else { return }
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
        if let photo = selectedPhoto, photo.home.isLoose { if canRemoveFromBook(photo.photo) { removeFromBook(photo.photo) }; return }
        if side != nil, stage.focused.photo != nil, model.refusesCover() { return }
        if let side, stage.focused.photo != nil { stage.select(nil, page: stage.focused.page); change { $0.cover.setPhoto(nil, on: side); return [] }; stage.say(String(localized: "Taken off the cover")) } else { stage.removeSelected(); stage.refresh() }
    }
    /// Only the tray of a month holds this photo in the book: it came from another album by hand. What the month's own album has would be in the tray again at once.
    private func onlyTray(_ photo: Photo) -> Int? {
        guard model.knowsItsPhotos, !isOffered(photo.id) else { return nil }
        return model.year.months.first { $0.aside.contains { $0.id == photo.id } }?.month
    }
    func canRemoveFromBook(_ photo: Photo) -> Bool {
        guard let month = onlyTray(photo) else { return false }
        return !model.isFilling(month)
    }
    func removeFromBook(_ photo: Photo) {
        guard canRemoveFromBook(photo), let month = onlyTray(photo) else { return }
        endCloser()
        if stage.focused.photo?.photo == photo.id { stage.select(nil, page: stage.focused.page) }
        change { $0.edit(month: month) { $0.aside.removeAll { $0.id == photo.id } }; return [] }
        stage.say(String(localized: "Removed from the book"))
    }

    /// The page a loose photo joins when none is named: of the open pages the one with the fewest photos. nil when there is none in sight.
    /// In Flow it is one of the photo's own chapter, whose double pages it lies among: the nearest one, or in the rows the one with the photos taken closest to it.
    func pageToJoin(_ photo: Photo) -> UUID? {
        func emptiest(_ spread: UUID?) -> UUID? {
            let pages = stage.scene.pages.filter { $0.spread == spread && $0.month != nil }.compactMap { model.year.page($0.id) }
            return pages.min { $0.placed.count < $1.placed.count }?.id
        }
        guard stage.kind == .flow, let spot = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home.isLoose }), case .loose(let month) = spot.home else { return emptiest(stage.focused.spread) }
        let middle = spot.place.rect.middle
        func far(_ page: PageSpot) -> Double { hypot(page.place.rect.midX - middle.x, page.place.rect.midY - middle.y) }
        let mine = stage.scene.pages.filter { $0.month == month && $0.place.opacity > 0.5 }
        if let near = mine.min(by: { far($0) < far($1) }) { return emptiest(near.spread) }
        return emptiest(model.year.spreads.filter { $0.month == month }.min { $0.gap(to: photo) < $1.gap(to: photo) }?.id)
    }
    /// A page is open for it, or, at the cover, its own chapter takes it.
    func canPutOnPage(_ photo: Photo) -> Bool { pageToJoin(photo) != nil || chapterToMake(for: photo) == nil && model.hasRoom(for: photo) }
    /// The chapter of a loose photo, if it has no pages yet and could have some.
    func chapterToMake(for photo: Photo) -> Int? {
        guard let month = model.loose.first(where: { $0.value.contains { $0.id == photo.id } })?.key, model.year.month(month)?.pages.isEmpty ?? true, model.canFill(month) else { return nil }
        return month
    }
    /// A loose photo joins the page it is given, or the one that is meant.
    func putOnPage(_ photo: Photo, _ chosen: UUID? = nil) {
        endCloser()
        guard let page = chosen ?? pageToJoin(photo) else {
            // At the cover no page is open: it goes to its own month. In Flow the photos stand under their month's name, where its pages can be made.
            if stage.kind == .flow, chapterToMake(for: photo) != nil { return NSSound.beep() }
            guard let page = model.putInItsMonth(photo) else { return }
            stage.refresh(); follow(photo, to: page); sayMoved(to: page)
            return
        }
        if isRefused(page) { return }
        change { $0.drop(photo, on: .add(page)) }
        if let new = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home == .page(page) }) { stage.select(new.id, page: page); sayMoved(to: page) }
    }
    /// Goes to the page a photo is on, and selects it there.
    func showOnItsPage(_ photo: Photo) {
        guard let page = model.year.page(of: photo.id)?.id else { return }
        endTyping(); endCrop(keep: true); endCloser()
        follow(photo, to: page, onPages: true)
    }

    // MARK: Pages

    /// The pages of a month, made for the first time or, after a question, again.
    func makePages(of month: Int) {
        let isAgain = model.year.month(month)?.pages.isEmpty == false
        guard model.canFill(month), !isAgain || BookModel.confirmPagesAgain(model.year.name(month)) else { return }
        finish(); endCloser()
        model.fill(month)
    }
    /// A month without pages can also begin with an empty one, to be filled by hand.
    func canBegin(_ month: Int) -> Bool { (model.year.month(month)?.pages.isEmpty ?? true) && !model.isFilling(month) && !model.year.unreadable.contains(.month(month)) }
    func begin(_ month: Int) {
        guard canBegin(month) else { return }
        finish(); endCloser()
        let waiting = model.loose[month] ?? []
        var new: UUID?
        change { new = $0.begin(month: month, with: waiting); return [] }
        guard let new else { return }
        stage.say(String(localized: "Page added"))
        let stage = stage
        stage.arrive(at: new, onPages: true) { stage.select(nil, page: new) }
    }

    func addPage() {
        guard let id = stage.focused.page, page != nil else {
            if let month = stage.emptyMonth { begin(month) }
            return
        }
        if isRefused(id) { return }
        endTyping(); endCrop(keep: true); endCloser()
        // Beside a last page on the left lies one that only fills up the month. A new page in its place would look the same, so it comes after that one.
        let right = model.year.openPages(with: id)?.right.id, last = right.map { isKept($0) } == false ? right ?? id : id
        var new: UUID?
        change { new = $0.edit(monthOf: last) { $0.addPage(after: last) }; return [] }
        if let new { follow(to: new); stage.say(String(localized: "Page added")) }
    }
    /// The first page of a month that has none, by hand.
    var canStartPages: Bool { stage.emptyMonth.map { canBegin($0) } ?? false }
    private func follow(to page: UUID) {
        guard let spread = model.year.spreads.first(where: { $0.left?.id == page || $0.right?.id == page }) else { return }
        if spread.id != stage.focused.spread { stage.fly(to: .spread(spread.id)) }
        stage.select(nil, page: page)
    }

    /// A double page of a month whose pages are not just being made.
    func canChangeSpread(_ id: UUID?) -> Bool {
        guard let id, let month = model.year.spreads.first(where: { $0.id == id })?.month else { return false }
        return !model.isFilling(month)
    }
    /// Two empty pages behind it: all others stay as they face each other.
    func addSpread(after id: UUID?) {
        guard let id, canChangeSpread(id) else { return }
        endTyping(); endCrop(keep: true); endCloser()
        var new: UUID?
        change { new = $0.edit(monthOf: id) { $0.addSpread(after: id) } ?? nil; return [] }
        if let new { follow(to: new); stage.say(String(localized: "Double page added")) }
    }
    /// Its photos go to the tray.
    func removeSpread(_ id: UUID?) {
        let before = model.year.spreads
        guard let id, canChangeSpread(id), let at = before.firstIndex(where: { $0.id == id }) else { return }
        endTyping(); endCrop(keep: false); endCloser()
        stage.select(nil, page: nil)
        if !change({ $0.edit(monthOf: id) { $0.deleteSpread(id) }; return [] }) { stage.say(String(localized: "Double page removed")) }
        // To the one in its place, or if it was the last of its month the one before.
        let now = model.year.spreads, next = now.indices.contains(at) && now[at].month == before[at].month ? at : at - 1
        if now.indices.contains(next) { stage.fly(to: .spread(now[next].id)) }
    }
    /// The page this many places on in its month, for `movePage`.
    private func neighbour(_ step: Int) -> UUID? {
        guard let id = pageAtHand, !isBeingMade(id), let pages = model.year.months.first(where: { $0.pages.contains { $0.id == id } })?.pages,
              let at = pages.firstIndex(where: { $0.id == id }), pages.indices.contains(at + step) else { return nil }
        return pages[at + step].id
    }
    func canMovePage(_ step: Int) -> Bool { neighbour(step) != nil }
    func movePage(_ step: Int) {
        guard let id = stage.focused.page, let other = neighbour(step) else { return }
        endTyping(); endCrop(keep: true); endCloser()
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
        endTyping(); endCrop(keep: false); endCloser()
        stage.select(nil, page: nil)
        if !change({ $0.edit(monthOf: id) { $0.deletePage(id) }; return [] }) { stage.say(String(localized: "Page removed")) }
    }
}
