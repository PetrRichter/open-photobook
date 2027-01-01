import BookCore
import Foundation

// What a hand does by dragging, one step at a time, for the menus, the keyboard and VoiceOver. The book changes through the same edits as after a drop.

extension Tools {
    /// The selected photo and its page, unless it is loose or on the cover.
    private var photoOnPage: (photo: Photo, page: UUID)? { selectedPhoto.flatMap { spot in spot.home.page.map { (photo: spot.photo, page: $0) } } }
    func number(of page: UUID) -> Int? { model.year.pages.firstIndex { $0.id == page }.map { $0 + model.year.firstNumber } }
    /// Says where this page is now.
    func sayMoved(to page: UUID) { if let number = number(of: page) { stage.say(String(localized: "Moved to page \(number)")) } }

    // MARK: A photo

    /// The page so many places on in the book. Pages that are just being made take nothing.
    func page(beside id: UUID, _ step: Int) -> Page? {
        let all = model.year.pages
        guard let at = all.firstIndex(where: { $0.id == id }), all.indices.contains(at + step), !model.isFilling(.page(id), in: model.year), !model.isFilling(.page(all[at + step].id), in: model.year) else { return nil }
        return all[at + step]
    }
    /// The photo so many places on, as one reads the pages.
    func photo(beside id: String, _ step: Int) -> (photo: Photo, page: UUID)? {
        let all = model.year.pages.flatMap { page in page.inOrder.map { (photo: $0.photo, page: page.id) } }
        guard let at = all.firstIndex(where: { $0.photo.id == id }), all.indices.contains(at + step), all[at + step].photo.id != id,
              !model.isFilling(.page(all[at].page), in: model.year), !model.isFilling(.page(all[at + step].page), in: model.year) else { return nil }
        return all[at + step]
    }

    func canMovePhoto(_ step: Int) -> Bool { photoOnPage.map { page(beside: $0.page, step) != nil } ?? false }
    func movePhoto(_ step: Int) {
        guard let (_, from) = photoOnPage, let to = page(beside: from, step)?.id else { return }
        movePhoto(to: to)
    }
    /// The selected photo, also one from the tray, goes on this page, which comes into sight.
    func movePhoto(to page: UUID) {
        guard let photo = selectedPhoto?.photo else { return }
        endTyping(); endCrop(keep: true)
        putOnPage(photo, page)
        if model.year.page(of: photo.id)?.id == page { follow(photo, to: page) }
    }
    func canSwapPhoto(_ step: Int) -> Bool { photoOnPage.map { photo(beside: $0.photo.id, step) != nil } ?? false }
    func swapPhoto(_ step: Int) {
        guard let (photo, _) = photoOnPage, let other = self.photo(beside: photo.id, step) else { return }
        endTyping(); endCrop(keep: true); endCloser()
        change { $0.drop(photo, on: .swap(other.photo.id)) }
        follow(photo, to: other.page)
        if let number = number(of: other.page) { stage.say(String(localized: "Swapped with a photo on page \(number)")) }
    }
    /// It stays selected on the page where it is now, which comes into sight. `onPages`: Flow shows its pages for it, not its rows.
    func follow(_ photo: Photo, to page: UUID, onPages: Bool = false) {
        guard let spread = model.year.spreads.first(where: { $0.left?.id == page || $0.right?.id == page })?.id else { return }
        let stage = stage
        stage.arrive(at: spread, onPages: onPages) { if let spot = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home == .page(page) }) { stage.select(spot.id, page: page) } }
    }

    var canCoverChange: Bool { !model.year.unreadable.contains(.cover) }
    var canPutOnCover: Bool { selectedPhoto.map { if case .cover = $0.home { false } else { true } } ?? false && canCoverChange }
    /// The selected photo, or this one. The cover comes into sight: it has lost another photo for it.
    func putOnCover(_ other: Photo? = nil) {
        guard let photo = other ?? (canPutOnCover ? selectedPhoto?.photo : nil), !model.refusesCover() else { return }
        endTyping(); endCrop(keep: true); endCloser()
        change { $0.drop(photo, on: .cover(.front)) }
        stage.say(String(localized: "Now on the cover"))
        let stage = stage, cover = model.year.spreads[0].id  // it is one page, and its spread has the same id
        stage.arrive(at: cover, onPages: true) { if let spot = stage.scene.photos.first(where: { $0.home == .cover(.front) }) { stage.select(spot.id, page: cover) } }
    }

    /// To the page with this printed number, or the nearest one there is.
    func go(toPage number: Int) {
        let pages = model.year.pages, first = model.year.firstNumber
        guard !pages.isEmpty else { return }
        let id = pages[clamp(number, first...first + pages.count - 1) - first].id
        guard let spread = model.year.spreads.first(where: { $0.left?.id == id || $0.right?.id == id })?.id else { return }
        let stage = stage
        stage.arrive(at: spread, onPages: true) { stage.select(nil, page: id) }
    }

    // MARK: Layouts and double pages

    /// The next ready-made layout of the page, or one before; the automatic one is among them.
    func nextLayout(_ step: Int) {
        guard let page, !page.placed.isEmpty, !isRefused(page.id) else { return }
        let all: [LayoutTemplate?] = [nil] + LayoutTemplate.all(for: page.placed.count), now = all.firstIndex { $0?.id == page.template } ?? 0, next = (now + step + all.count) % all.count
        keep(.layout(all[next]))
        stage.say(all[next].map { [String(localized: "Layout \(next)"), $0.words].joined(separator: ", ") } ?? String(localized: "Automatic"))
    }

    // Across both pages

    /// A photo lies over the selected page and the one beside it.
    var isAcross: Bool { page.map { model.year.isAcross($0.id) } ?? false }
    /// The photo that would: the selected one, or the only one of the page.
    var photoToLay: (photo: Photo, page: UUID)? {
        if let photoOnPage { return photoOnPage }
        guard let page, page.placed.count == 1 else { return nil }
        return (page.placed[0].photo, page.id)
    }
    var canLayAcross: Bool { !isBeingMade(stage.focused.page) && (isAcross || photoToLay != nil) }
    /// The others of both pages go to the tray in the same step; back on one page they stay there.
    func setAcross(_ isOn: Bool) {
        guard isOn != isAcross, canLayAcross, let id = page?.id ?? photoToLay?.page else { return }
        endTyping(); endCrop(keep: true); endCloser()
        let hadPhoto = stage.focused.photo != nil
        if !isOn {
            change { $0.endAcross(id) }
            stage.say(String(localized: "On one page again"))
        } else if let (photo, from) = photoToLay {
            let isOnCover = change { $0.layAcross(photo.id, of: from) }
            guard let left = model.year.openPages(with: from)?.left.id, model.year.isAcross(left) else { return }
            if hadPhoto { follow(photo, to: left) } else { stage.select(nil, page: left) }
            // The photo that left for the tray is not the one that was laid: heard alone, the line about the cover would seem to speak of this one.
            stage.say(isOnCover ? String(localized: "Now across both pages. The photo from the cover is in the tray, and still on the cover.") : String(localized: "Now across both pages"))
        }
    }

    /// The open double page; of several in Flow the one with the selected page. Far away, in Flow's rows and behind the closed back there is none.
    var openSpread: UUID? {
        if stage.focused.isAtBack || !stage.focused.isClose { return nil }
        return stage.page(stage.focused.page)?.spread ?? stage.focused.spread
    }
    private func spread(beside id: UUID, _ step: Int) -> UUID? {
        let all = model.year.spreads
        guard let month = all.first(where: { $0.id == id })?.month, !model.isFilling(month) else { return nil }
        let mine = all.filter { $0.month == month }
        guard let at = mine.firstIndex(where: { $0.id == id }), mine.indices.contains(at + step) else { return nil }
        return mine[at + step].id
    }
    func canMoveSpread(_ id: UUID?, _ step: Int) -> Bool { id.map { spread(beside: $0, step) != nil } ?? false }
    /// Within its chapter, as Canvas carries it.
    func moveSpread(_ id: UUID?, _ step: Int) {
        guard let id, let other = spread(beside: id, step) else { return }
        endTyping(); endCrop(keep: true); endCloser()
        change { $0.moveSpread(id, to: other); return [] }
        if stage.focused.spread != id { stage.fly(to: .spread(id)) }
        if let now = model.year.spreads.first(where: { $0.id == id }) { stage.say(String(localized: "Now pages \(now.leftNumber) and \(now.rightNumber)")) }
    }
}

extension LayoutTemplate {
    /// What it looks like, for whoever cannot see it: where the largest photo lies.
    var words: String {
        let all = slots(in: Slot(x: 0, y: 0, width: 100, height: 100), gap: 0).sorted { $0.width * $0.height > $1.width * $1.height }
        func size(_ slot: Slot) -> Double { slot.width * slot.height }
        guard let large = all.first, let small = all.last else { return "" }
        if all.count > 1, size(large) < size(small) * 1.25 { return String(localized: "All about the same size") }
        if all.count > 1, size(large) < size(all[1]) * 1.25 { return String(localized: "Several large photos") }
        if large.width > 95, large.height > 95 { return String(localized: "Largest photo fills the page") }
        let x = large.x + large.width / 2 - 50, y = large.y + large.height / 2 - 50
        if max(abs(x), abs(y)) < 5 { return String(localized: "Largest photo in the middle") }
        if abs(x) >= abs(y) { return x < 0 ? String(localized: "Largest photo at the left") : String(localized: "Largest photo at the right") }
        return y < 0 ? String(localized: "Largest photo at the top") : String(localized: "Largest photo at the bottom")
    }
}
