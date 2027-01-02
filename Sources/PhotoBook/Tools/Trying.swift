import AppKit
import BookCore
import SwiftUI

/// Trying on and keeping: what the book would be with a choice, and the one step that puts it in.
extension Tools {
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
            // A photo across both pages is alone on its page then, also one that only waits to lie across again.
            return Outcome(pages: page.map { var page = $0; if isAcross { page.endAcross() } else { page.forgetAcross() }; return [settled(page.arranged(template), asking: !quickly)] } ?? [])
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
            if field.page != nil {
                // The large titles that open a month stay larger than the others: a size is for titles of the same kind.
                let style: Page.Style? = if case .size = change, field.part == .title { page?.style } else { nil }
                return Outcome(pages: all { if style == nil || $0.style == style { $0.set(field, change) } })
            }
            cover.set(field, change)
        case .noteKind(let field, let kind):
            guard var note = note(field), var page = field.page.flatMap({ year.page($0) }) else { return Outcome() }
            if note.width == note.kind.width { note.width = kind.width }
            // Its first line stays in the middle of where it was.
            note.x += (self.note(field)!.width - note.width) / 2
            note.kind = kind
            // White was for the photo under the words; on light paper nobody could read it.
            if kind != .plain, note.style?.colour == .white { note.style?.colour = nil; if note.style == TextStyle() { note.style = nil } }
            page.lay(note)
            return Outcome(pages: [page])
        case .words(let field, let words):
            if let id = field.page { return Outcome(pages: year.page(id).map { var page = $0; if let held, held.page == id { page.lay(held.note) }; page.write(words, in: field); return [settled(page, asking: !quickly)] } ?? []) }
            if field == .coverTitle {
                var new = year
                new.setCoverTitle(words, spineBefore: year.spineFollowsTitle ? year.cover.spine : nil)
                cover = new.cover
            } else { cover.write(words, in: field) }
        case .titlePlace(let place): return Outcome(pages: all { $0.titlePlace = place == .above ? nil : place })
        case .look(let look):
            cover.look = look
            return Outcome(pages: all { $0.look = look }, cover: side != nil || scope == .book ? cover : nil)
        case .design(let design): cover.design = design
        case .coverPlace(let place): cover.place = place == cover.design.places.first ? nil : place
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
        case .coverPlace(let place): model.year.cover.titlePlace == place
        case .photo(let photo): (side == .back ? model.year.cover.back : model.year.cover.front)?.photo == photo
        }
    }

    func hover(_ choice: Choice, _ isOver: Bool) {
        if isOver {
            guard !stage.isMoving, cropping == nil else { return }
            tried = choice; trial = (outcome(choice), model.year)
        } else if tried == choice { tried = nil; trial = nil } else { return }
        stage.toolsChanged(); if note != nil || typing != nil { hands.place() }
    }
    func stopTrying() { if tried != nil { tried = nil; trial = nil; stage.toolsChanged(); if typing != nil { hands.place() } } }

    /// A look or a caption that belongs to the extras can be tried on, but not kept.
    func isLocked(_ choice: Choice) -> Bool { switch choice { case .look(let look): !stage.shop.extras.allows(look, in: model.year); case .words(let field, _): isLocked(field); default: false } }

    func keep(_ choice: Choice) {
        if isLocked(choice) {
            let page = stage.focused.page
            stopTrying()
            return stage.shop.offer { if self.stage.focused.page == page { self.keep(choice) } }
        }
        endCloser()
        if side == nil, isRefused(stage.focused.page) { return stopTrying() }
        endCrop(keep: true)  // its frame may get another shape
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
        // Also asked for the menu bar, so it has to be quick.
        var known = Set(model.year.months.flatMap { $0.pages.flatMap { $0.placed.map(\.id) } })
        let loose = (model.loose[month] ?? []).filter { known.insert($0.id).inserted }
        return loose + (model.offered[month] ?? []).filter { known.insert($0.id).inserted }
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
    /// Changes the book and shows it in the same moment, so that nothing goes back for a frame. True when it has said that a photo is still on the
    /// cover: words of the deed's own would cut that off.
    @discardableResult func change(typing field: String? = nil, _ change: (inout YearBook) -> Set<UUID>) -> Bool {
        let before = model.year
        model.edit(typing: field, change)
        stage.refresh()
        return stage.tellOfCover(since: before)
    }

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
}
