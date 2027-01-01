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
        case let id?: id == coverID ? model.year.cover.design.hasWords ? [.coverTitle, .subtitle] : [] : words(on: id)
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
    func isLocked(_ field: Field) -> Bool { [.captions, .notes].contains(field.part) && hasLockedWords }
    /// The same for a new caption or note.
    var hasLockedWords: Bool { !stage.shop.extras.allowsCaptions(in: model.year) }

    func type(_ field: Field, at point: CGPoint? = nil) {
        if isLocked(field) { return stage.shop.offer { if self.stage.focused.page == field.page { self.type(field) } } }
        if isRefused(field.page) { return }
        if [.coverTitle, .subtitle, .spine, .back].contains(field), model.refusesCover() { return }
        endTyping(); endCrop(keep: true); endCloser(); stopTrying()
        if field == .spine || field == .back, !isCoverOpen { openCover(true) }
        let page: UUID? = switch field { case .title(let id), .text(let id), .caption(let id, _), .note(let id, _): id; case .back: Self.backID; case .spine: Self.spineID; default: coverID }
        stage.select(nil, page: page)
        typing = field; typingNumber += 1; part = field.part
        if field.part == .captions { lastCaption = field }
        spineBefore = field == .coverTitle && model.year.spineFollowsTitle ? model.year.cover.spine : nil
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
            case .coverTitle: year.setCoverTitle(new, spineBefore: spineBefore)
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
    /// Where Tab goes from here: through the captions of the page, between its title and its text, and between the two on the cover.
    func field(beside field: Field, _ step: Int) -> Field? {
        let page: UUID?, isCaption = field.part == .captions
        switch field {
        case .note, .spine, .back: return nil  // each by itself
        case .title(let id), .text(let id), .caption(let id, _): page = id
        case .coverTitle, .subtitle: page = coverID
        }
        let all = fields(of: page).filter { $0.part != .notes && ($0.part == .captions) == isCaption }
        guard let at = all.firstIndex(of: field), all.indices.contains(at + step) else { return nil }
        return all[at + step]
    }
    /// The end of this text is not printed.
    func isCut(_ field: Field) -> Bool {
        switch field {
        case .title(let id): model.year.shownPage(id)?.titleIsCut ?? false
        case .text(let id): model.year.page(id)?.textIsCut ?? false
        case .caption(let id, let photo): model.year.shownPage(id).map { page in page.placed.firstIndex { $0.id == photo }.map { page.captionIsCut($0) } ?? false } ?? false
        case .note: drawn(field)?.note.isCut ?? false
        case .coverTitle, .subtitle: model.year.cover.tooLong(on: sheet).contains(.front)
        case .spine: model.year.cover.tooLong(on: sheet).contains(.spine)
        case .back: model.year.cover.tooLong(on: sheet).contains(.back)
        }
    }
}

extension YearBook {
    /// In a book with a name of its own title and spine begin as this name, and they stay together until one is written differently.
    var spineFollowsTitle: Bool {
        guard let name = own?.name, !cover.spine.isEmpty else { return false }
        return cover.spine == cover.title.onOneLine || cover.title.isEmpty && cover.spine == name
    }
    /// `spineBefore`: the spine goes along, and stays as it was when the front is to have no words.
    mutating func setCoverTitle(_ new: String, spineBefore: String?) {
        cover.title = new
        if let spineBefore { let line = new.onOneLine; cover.spine = line.isEmpty ? spineBefore : line }
    }
}

extension String {
    /// Every run of line breaks and tabs is one space, and there are none at the ends: for a text that has only one line.
    var onOneLine: String {
        let parts: [String] = split(whereSeparator: { $0.isNewline || $0 == "\t" }).map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// What is typed in one go is one step to take back. A new one begins with a paste, when something marked is replaced, when letters are taken away after
/// some were written or the other way round, somewhere else in the text, and after a pause.
struct Strokes {
    static let pause = 2.0
    private var last: (isDeleting: Bool, isLong: Bool, end: Int, time: Double)?

    /// This change begins a new step. `range` is what goes, as `NSString` counts.
    mutating func isNewStep(_ range: NSRange, with new: String, at time: Double) -> Bool {
        let isLong = new.count > 1, isDeleting = new.isEmpty, end = range.location + (new as NSString).length
        defer { last = (isDeleting, isLong, end, time) }
        // One letter can count as two, and an accent chosen from macOS's list takes the place of the plain letter.
        let takesMarked = range.length > (isDeleting ? 2 : 1)
        guard let last, !isLong, !last.isLong, !takesMarked, isDeleting == last.isDeleting else { return true }
        return time - last.time > Self.pause || range.location != last.end && NSMaxRange(range) != last.end
    }
}
