import AppKit
import BookCore
import SwiftUI

/// The words of the pages and the cover: where they are on screen, and typing them.
extension Tools {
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
        if [.coverTitle, .subtitle, .spine, .back].contains(field), model.refusesCover() { return }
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
}
