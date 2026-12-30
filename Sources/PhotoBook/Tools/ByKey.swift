import BookCore
import Foundation

// What a hand does by dragging, one step at a time, for the menus, the keyboard and VoiceOver. The book changes through the same edits as after a drop.

extension Tools {
    /// The selected photo and its page, unless it is loose or on the cover.
    private var photoOnPage: (photo: Photo, page: UUID)? { selectedPhoto.flatMap { spot in spot.home.page.map { (photo: spot.photo, page: $0) } } }
    private func number(of page: UUID) -> Int? { model.year.pages.firstIndex { $0.id == page }.map { $0 + model.year.firstNumber } }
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
        guard let (photo, from) = photoOnPage, let to = page(beside: from, step)?.id else { return }
        endTyping(); endCrop(keep: true)
        putOnPage(photo, to)
        follow(photo, to: to)
    }
    func canSwapPhoto(_ step: Int) -> Bool { photoOnPage.map { photo(beside: $0.photo.id, step) != nil } ?? false }
    func swapPhoto(_ step: Int) {
        guard let (photo, _) = photoOnPage, let other = self.photo(beside: photo.id, step) else { return }
        endTyping(); endCrop(keep: true)
        change { $0.drop(photo, on: .swap(other.photo.id)) }
        follow(photo, to: other.page)
        if let number = number(of: other.page) { stage.say(String(localized: "Swapped with a photo on page \(number)")) }
    }
    /// It stays selected on the page where it is now, which comes into sight.
    private func follow(_ photo: Photo, to page: UUID) {
        guard let spread = model.year.spreads.first(where: { $0.left?.id == page || $0.right?.id == page })?.id else { return }
        let stage = stage
        stage.arrive(at: spread) { if let spot = stage.scene.photos.first(where: { $0.photo.id == photo.id && $0.home == .page(page) }) { stage.select(spot.id, page: page) } }
    }

    var canPutOnCover: Bool { selectedPhoto.map { if case .cover = $0.home { false } else { true } } ?? false && !model.year.unreadable.contains(.cover) }
    func putOnCover() {
        guard canPutOnCover, let photo = selectedPhoto?.photo else { return }
        endTyping(); endCrop(keep: true)
        change { $0.drop(photo, on: .cover(.front)) }
        stage.say(String(localized: "Now on the cover"))
    }

    // MARK: Layouts and double pages

    /// The next ready-made layout of the page, or one before; the automatic one is among them.
    func nextLayout(_ step: Int) {
        guard let page, !page.placed.isEmpty else { return }
        let all: [LayoutTemplate?] = [nil] + LayoutTemplate.all(for: page.placed.count), now = all.firstIndex { $0?.id == page.template } ?? 0, next = (now + step + all.count) % all.count
        keep(.layout(all[next]))
        stage.say(next == 0 ? String(localized: "Automatic") : String(localized: "Layout \(next)"))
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
    var canLayAcross: Bool { isAcross || photoToLay.map { !model.isFilling(.page($0.page), in: model.year) } ?? false }
    /// The others of both pages go to the tray in the same step; back on one page they stay there.
    func setAcross(_ isOn: Bool) {
        guard isOn != isAcross, canLayAcross, let id = page?.id ?? photoToLay?.page else { return }
        endTyping(); endCrop(keep: true)
        let hadPhoto = stage.focused.photo != nil
        if !isOn {
            change { $0.endAcross(id) }
            stage.say(String(localized: "On one page again"))
        } else if let (photo, from) = photoToLay {
            change { $0.layAcross(photo.id, of: from) }
            guard let left = model.year.openPages(with: from)?.left.id, model.year.isAcross(left) else { return }
            if hadPhoto { follow(photo, to: left) } else { stage.select(nil, page: left) }
            stage.say(String(localized: "Now across both pages"))
        }
    }

    /// The open double page; far away in Canvas there is none, nor behind the closed back.
    var openSpread: UUID? { stage.focused.isAtBack ? nil : stage.focused.isClose || stage.kind != .canvas ? stage.focused.spread : nil }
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
        endTyping(); endCrop(keep: true)
        change { $0.moveSpread(id, to: other); return [] }
        if stage.focused.spread != id { stage.fly(to: .spread(id)) }
        if let now = model.year.spreads.first(where: { $0.id == id }) { stage.say(String(localized: "Now pages \(now.leftNumber) and \(now.rightNumber)")) }
    }
}
