import AppKit
import BookCore
import SwiftUI

// Notes on the page: laid there, moved, turned and made wider by hand. While the hand has one it lies over the scene (`Tools.held`); the
// book gets it in one step when it is let go.

/// What a hand can take hold of.
enum Grip: Hashable { case paper, width, turn, tip }

/// A note under the hand, and how it lay when it was taken.
struct Grasp {
    let grip: Grip
    /// On the page where it is now. `start`, `drawn` and `from` are counted from the corner of that page.
    var field: Field, start: Note, drawn: Note.Drawn, from: Note.Point
    /// Where it was taken: only when it is let go of does the book hear that it has changed pages.
    let home: Field
    /// Where it has snapped to, in mm: lines across the whole page.
    var across: Double?, down: Double?
}

extension Tools {
    /// The note as the hand has it, or as it is in the book.
    func note(_ field: Field?) -> Note? {
        guard case .note(let page, let id) = field else { return nil }
        return held?.note.id == id ? held?.note : model.year.page(page)?.note(id)
    }
    /// Exactly as the page shows it, also while something is tried on.
    func drawn(_ field: Field?) -> (note: Note.Drawn, page: PageSpot)? {
        guard let field, let note = note(field), let spot = spot(of: field), let page = field.page.flatMap({ model.year.page($0) }) else { return nil }
        return (page.drawn(trial?.result.pages.first { $0.id == page.id }?.note(note.id) ?? note), spot)
    }
    func mm(_ point: CGPoint, on page: PageSpot) -> Note.Point {
        let rect = onScreen(page.place.rect), k = page.width / rect.width
        return Note.Point(x: (point.x - rect.minX) * k, y: (point.y - rect.minY) * k)
    }

    // MARK: Making, copying and removing

    func addNote() {
        guard let page, !isRefused(page.id) else { return }
        if !stage.shop.extras.allowsCaptions(in: model.year) { return stage.shop.offer { if self.stage.focused.page == page.id { self.addNote() } } }
        endTyping(); endCrop(keep: true)
        let kind = newKind, edge = kind.padding, at = page.room(width: kind.width + 2 * edge, height: 12 + 2 * edge)
        begin(Note(kind, x: at.x + edge, y: at.y + edge), on: page.id)
    }
    /// Plain words where the selected photo is calm, in a colour that can be read there.
    func addWordsOnPhoto() {
        guard let page, let photo = selectedPhoto, let seat = seat(of: photo), case .page = photo.home, !isRefused(page.id) else { return }
        if !stage.shop.extras.allowsCaptions(in: model.year) { return stage.shop.offer { if self.stage.focused.photo == photo.id { self.addWordsOnPhoto() } } }
        endCrop(keep: true)
        let area = page.noteArea, x = max(seat.slot.x + 6, area.x + 3), y = max(seat.slot.y + 5, area.y + 3)
        let right = min(seat.slot.x + seat.slot.width - 6, area.x + area.width - 3), bottom = min(seat.slot.y + seat.slot.height - 5, area.y + area.height - 3)
        let size = min(max(((right - x) / 5).rounded(), 12), 30), high = size * 0.5, whole = seat.slot.covered(byAspect: photo.photo.aspect, focus: seat.shown)
        let taken = (page.notes ?? []).map { page.drawn($0).around }
        let picture = stage.pictures.best(photo.photo.id, 0)?.surface
        /// How bright the photo is there, and how much is going on.
        func look(at top: Double) -> (light: Double, unrest: Double) {
            let isTaken = taken.contains { $0.x < right && x < $0.x + $0.width && $0.y < top + high && top < $0.y + $0.height }
            let part = CGRect(x: (x - whole.x) / whole.width, y: (top - whole.y) / whole.height, width: (right - x) * 0.7 / whole.width, height: high / whole.height)
            let seen = picture.map { light(of: $0, in: part) } ?? (0, 0)
            return (seen.0, isTaken ? .infinity : seen.1)
        }
        let low = look(at: bottom - high), up = look(at: y), isUp = up.unrest < low.unrest * 0.6
        let colour: TextStyle.Colour = (isUp ? up : low).light > 0.58 ? .black : .white
        let note = Note(.plain, x: x, y: isUp ? y : bottom - high, width: max(right - x, Note.leastWidth), style: TextStyle(size: size, colour: colour))
        growsUp = isUp ? nil : note.id
        begin(note, on: page.id)
    }
    private func begin(_ note: Note, on page: UUID) {
        held = (page, note)
        type(.note(page, note.id))
    }
    func duplicateNote() {
        guard let field = note, let id = field.page, let page = model.year.page(id), let old = note(field), !old.text.isEmpty else { return }
        endTyping()
        lay(old, on: page)
    }
    /// The same note once more, with an id of its own: in the same place, or a little aside where one lies already.
    private func lay(_ old: Note, on page: Page) {
        func moved(_ step: Double) -> Note { Note(old.kind, old.text, x: old.x + step, y: old.y + step, width: old.width, turn: old.turn, tip: old.tip.map { .init(x: $0.x + step, y: $0.y + step) }, style: old.style) }
        let there = (page.notes ?? []).map { page.drawn($0).middle }
        func isFree(_ note: Note) -> Bool { let middle = page.drawn(note).middle; return there.allSatisfy { hypot($0.x - middle.x, $0.y - middle.y) > 5 } }
        // At the edge of the page it goes the other way.
        let new = [0.0, 7, -7, 14, -14].lazy.map(moved).first(where: isFree) ?? moved(7)
        write(new, on: page.id)
        select(note: .note(page.id, new.id))
    }

    // MARK: From one page to another

    private var selected: Note? { let field: Field? = note; return self.note(field) }
    var canCopyNote: Bool { typing == nil && grasp == nil && selected?.text.isEmpty == false }
    func copyNote() { if canCopyNote { copiedNote = selected } }
    func cutNote() { if canCopyNote { copyNote(); removeNote() } }
    var canPasteNote: Bool { copiedNote != nil && typing == nil && grasp == nil && stage.focused.isClose && page.map { !model.isFilling(.page($0.id), in: model.year) } ?? false }
    func pasteNote() {
        guard canPasteNote, let page, let copied = copiedNote else { return }
        if !stage.shop.extras.allowsCaptions(in: model.year) { return stage.shop.offer { if self.stage.focused.page == page.id { self.pasteNote() } } }
        endCrop(keep: true)
        lay(copied, on: page)
    }

    func canMoveNote(toPage step: Int) -> Bool { grasp == nil && selected?.text.isEmpty == false && note?.page.map { page(beside: $0, step) != nil } ?? false }
    /// To the same place of the page so many places on, which comes into sight.
    func moveNote(toPage step: Int) {
        guard canMoveNote(toPage: step), let from = note?.page, let to = page(beside: from, step)?.id else { return }
        endTyping()
        guard let moved = selected else { return }
        move(moved, from: from, to: to)
        guard let spread = model.year.spreads.first(where: { $0.left?.id == to || $0.right?.id == to })?.id else { return }
        stage.arrive(at: spread) { [weak self] in if self?.model.year.page(to)?.note(moved.id) != nil { self?.select(note: .note(to, moved.id)) } }
        sayMoved(to: to)
    }
    /// Off one page and onto the other in one step, with the id it has.
    private func move(_ note: Note, from: UUID, to: UUID) {
        var gone = note
        gone.text = ""
        change { year in
            if var page = year.page(from) { page.put(gone); year.put(page) }
            if var page = year.page(to) { page.put(note); year.put(page) }
            return []
        }
    }
    func removeNote() {
        guard let field = note, let id = grasp?.home.page ?? field.page, var old = note(field) else { return }
        endTyping()
        note = nil; held = nil; grasp = nil
        old.text = ""
        write(old, on: id)
        hands.place()
    }
    private func write(_ note: Note, on id: UUID, typing field: String? = nil) {
        change(typing: field) { year in if var page = year.page(id) { page.put(note); year.put(page) }; return [] }
    }

    func select(note field: Field?) {
        endTyping(); endCrop(keep: true); stopTrying()
        model.endTyping()  // moving it with the arrow keys was one step until here
        if let field { stage.select(nil, page: field.page); part = .notes }
        note = field
        stage.toolsChanged(); hands.place()
    }
    /// The notes of the page, the uppermost last.
    func notes(of page: UUID?) -> [Field] {
        guard let page, let there = model.year.page(page) else { return [] }
        let new = held.flatMap { $0.page == page && there.note($0.note.id) == nil ? $0.note.id : nil }
        return ((there.notes ?? []).map(\.id) + (new.map { [$0] } ?? [])).map { .note(page, $0) }
    }

    // MARK: Under the hand

    /// The side of a note that makes it wider, and the point above it, or below where a bubble's tip is above, that turns it, along its own sides from its middle, in mm. `mm` is a point on screen.
    static func handles(of note: Note.Drawn, mm: Double) -> [(grip: Grip, x: Double, y: Double)] {
        let away = note.tip.map { note.inside($0).y < 0 } ?? false ? 1.0 : -1
        return [(.width, note.box.width / 2 + (note.kind == .plain ? 4 * mm : 0), 0), (.turn, 0, away * (note.box.height / 2 + 24 * mm))]
    }
    /// What a press at this point of the window would take.
    func grip(at point: CGPoint) -> (field: Field, grip: Grip)? {
        guard stage.focused.isClose, cropping == nil, closer == nil, !stage.isMoving, stage.drag == nil else { return nil }
        if let field = note, typing == nil, let (note, page) = drawn(field) {
            let p = mm(point, on: page), mm = page.width / onScreen(page.place.rect).width
            if let tip = note.tip, hypot(p.x - tip.x, p.y - tip.y) < 12 * mm { return (field, .tip) }
            for handle in Self.handles(of: note, mm: mm) { let at = note.onPage(x: handle.x, y: handle.y); if hypot(p.x - at.x, p.y - at.y) < 13 * mm { return (field, handle.grip) } }
        }
        for page in stage.scene.pages where page.month != nil && isOpen(page) && onScreen(page.place.rect).contains(point) {
            for field in notes(of: page.id).reversed() {
                guard let note = drawn(field)?.note else { continue }
                let p = note.inside(mm(point, on: page)), edge = note.kind == .plain ? 6 * page.width / onScreen(page.place.rect).width : 0
                guard abs(p.x) <= note.box.width / 2 + edge, abs(p.y) <= note.box.height / 2 + edge else { continue }
                // In a note that is typed only its edge can be taken, its words are marked.
                if field == typing, abs(p.x) <= note.slot.width / 2, abs(p.y) <= note.slot.height / 2 { return nil }
                return (field, .paper)
            }
        }
        return nil
    }
    func grasp(_ field: Field, _ grip: Grip, at point: CGPoint) {
        stopTrying()
        guard let start = note(field), let (note, page) = drawn(field) else { return }
        grasp = Grasp(grip: grip, field: field, start: start, drawn: note, from: mm(point, on: page), home: field)
        held = (page.id, start)
        stage.toolsChanged(); hands.place()
    }
    /// The hand has carried the note over another open page: it lies there from now on, still at the same place under the hand.
    private func changePage(at point: CGPoint) {
        guard let now = grasp, now.grip == .paper, let old = spot(of: now.field), !now.start.text.isEmpty,
              let new = stage.scene.pages.first(where: { $0.id != old.id && $0.month != nil && isOpen($0) && onScreen($0.place.rect).contains(point) }),
              model.year.page(new.id) != nil, !model.isFilling(.page(new.id), in: model.year) else { return }
        if typing != nil { endTyping() }
        let a = onScreen(old.place.rect), b = onScreen(new.place.rect), k = old.width / a.width, x = (a.minX - b.minX) * k, y = (a.minY - b.minY) * k
        var start = now.start
        start.x += x; start.y += y; start.tip = start.tip.map { Note.Point(x: $0.x + x, y: $0.y + y) }
        let field = Field.note(new.id, start.id)
        grasp = Grasp(grip: .paper, field: field, start: start, drawn: now.drawn.moved(x: x, y: y), from: Note.Point(x: now.from.x + x, y: now.from.y + y), home: now.home)
        held = (new.id, start)
        note = field
        stage.select(nil, page: new.id)
    }
    func moveNote(to point: CGPoint) {
        changePage(at: point)
        guard var now = grasp, let spot = spot(of: now.field), let page = model.year.page(spot.id) else { return }
        let p = mm(point, on: spot), old = now.drawn, near = 6 * spot.width / onScreen(spot.place.rect).width
        var new = now.start
        now.across = nil; now.down = nil
        /// Its middle there, whatever its size is now.
        func put(_ middle: Note.Point, _ drawn: Note.Drawn) { new.x = middle.x - new.width / 2; new.y = middle.y - drawn.slot.height / 2 }
        switch now.grip {
        case .paper:
            var middle = Note.Point(x: old.middle.x + p.x - now.from.x, y: old.middle.y + p.y - now.from.y)
            /// The nearest of the page's middle and margins, and by how much it is missed.
            func snapped(_ at: Double, half: Double, _ long: Double) -> (line: Double, by: Double)? {
                let far = long - PageSize.margin
                let lines: [(line: Double, by: Double)] = [(long / 2, long / 2 - at), (PageSize.margin, PageSize.margin - at + half), (far, far - at - half)]
                return lines.filter { abs($0.by) < near }.min { abs($0.by) < abs($1.by) }
            }
            if let x = snapped(middle.x, half: old.around.width / 2, spot.width) { middle.x += x.by; now.across = x.line }
            if let y = snapped(middle.y, half: old.around.height / 2, spot.width * spot.place.rect.height / spot.place.rect.width) { middle.y += y.by; now.down = y.line }
            put(middle, old)
        case .width:
            new.width = max(old.slot.width + old.inside(p).x - old.inside(now.from).x, Note.leastWidth)
            // Its upper left corner stays.
            let size = page.drawn(new).slot
            new.width = size.width
            put(old.onPage(x: (size.width - old.slot.width) / 2, y: (size.height - old.slot.height) / 2), page.drawn(new))
        case .turn:
            func angle(_ p: Note.Point) -> Double { atan2(p.y - old.middle.y, p.x - old.middle.x) }
            let turn = remainder(now.start.turn + angle(p) - angle(now.from), 2 * .pi), straight = (turn / (.pi / 4)).rounded() * .pi / 4
            new.turn = abs(turn - straight) < 0.05 ? straight : turn
            put(old.middle, page.drawn(new))
        case .tip: new.tip = p
        }
        grasp = now
        held = (page.id, new)
        stage.toolsChanged(followingHand: true); hands.place()
    }
    func letGo(keep: Bool = true) {
        guard let done = grasp, let page = done.field.page, var new = note(done.field) else { return }
        grasp = nil
        let home = done.home.page ?? page, hasMoved = page != home
        if !keep, hasMoved {  // back to where it was taken; the book has it there still
            held = nil; note = done.home
            stage.select(nil, page: home)
            stage.toolsChanged(); hands.place()
            return
        }
        if !keep { new = done.start } else if new != done.start || hasMoved, let drawn = drawn(done.field)?.note {
            // Where it lies, not where it was pulled to beyond the edge.
            new.width = drawn.slot.width; new.x = drawn.slot.x; new.y = drawn.slot.y
            if new.tip != nil { new.tip = drawn.tip }
        }
        held = new.text.isEmpty ? (page, new) : nil
        if hasMoved { move(new, from: home, to: page) } else if new != done.start, !new.text.isEmpty { write(new, on: page) }
        stage.toolsChanged(); hands.place()
    }
    /// With the arrow keys, in mm.
    private func nudge(_ x: Double, _ y: Double) {
        guard let field = note, let page = field.page, var new = note(field), let old = drawn(field)?.note else { return }
        new.x = old.slot.x + old.slot.width / 2 - new.width / 2 + x; new.y = old.slot.y + y
        write(new, on: page, typing: "move \(new.id)")
        hands.place()
    }

    /// Keys while a note is selected and not typed.
    func noteKey(_ event: NSEvent) -> Bool {
        guard let field = note, typing == nil else { return false }
        let step = event.modifierFlags.contains(.shift) ? 10.0 : 1
        switch event.specialKey {
        case .leftArrow: nudge(-step, 0)
        case .rightArrow: nudge(step, 0)
        case .upArrow: nudge(0, -step)
        case .downArrow: nudge(0, step)
        case .delete, .deleteForward: removeNote()
        case .carriageReturn, .enter: type(field)
        default:
            guard event.charactersIgnoringModifiers == "\u{1b}" else { return false }
            if grasp != nil { letGo(keep: false) } else { select(note: nil) }
        }
        return true
    }
}

/// How bright a part of a picture is, 0 to 1, and how much that changes across it.
private func light(of surface: IOSurface, in part: CGRect) -> (Double, Double) {
    surface.lock(options: .readOnly, seed: nil)
    defer { surface.unlock(options: .readOnly, seed: nil) }
    let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self)
    var all: [Double] = []
    for j in 0..<12 { for i in 0..<24 {
        let x = clamp(part.minX + part.width * (Double(i) + 0.5) / 24, 0, 0.999), y = clamp(part.minY + part.height * (Double(j) + 0.5) / 12, 0, 0.999)
        let p = bytes + Int(y * Double(surface.height)) * surface.bytesPerRow + Int(x * Double(surface.width)) * 4
        all.append((0.07 * Double(p[0]) + 0.72 * Double(p[1]) + 0.21 * Double(p[2])) / 255)
    } }
    let middle = all.reduce(0, +) / Double(all.count)
    return (middle, (all.reduce(0) { $0 + ($1 - middle) * ($1 - middle) } / Double(all.count)).squareRoot())
}

extension Note.Kind {
    var name: LocalizedStringResource { switch self { case .plain: "Plain Words"; case .paper: "Paper Note"; case .bubble: "Speech Bubble" } }
    /// Under its symbol.
    var word: LocalizedStringResource { switch self { case .plain: "Plain"; case .paper: "Paper"; case .bubble: "Bubble" } }
    var icon: String { switch self { case .plain: "textformat"; case .paper: "note.text"; case .bubble: "bubble.left" } }
}

// MARK: Beside the note

/// Under the selected note: what it is written on, its font, another one like it, away with it.
struct NoteControl: View {
    let tools: Tools, field: Field
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                if tools.typing != field {
                    Button { tools.type(field) } label: { NamedIcon("Edit", "character.cursor.ibeam").frame(height: ui(40)).contentShape(.rect) }
                        .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: ui(12))).accessibilityLabel("Edit").help("Change the words")
                    Divider().frame(height: ui(24)).padding(.horizontal, 2)
                }
                ForEach(Note.Kind.allCases, id: \.self) { kind in NoteKindButton(tools: tools, field: field, kind: kind) }
                Divider().frame(height: ui(24)).padding(.horizontal, 2)
                if tools.open != .text { ToolButton("Font, Size and Colour", "paintbrush.pointed", word: "Style") { tools.show(.text) } }
                if tools.typing != field { ToolButton("Duplicate", "plus.square.on.square", word: "Copy") { tools.duplicateNote() } }
                ToolButton("Remove Note", "trash", word: "Remove") { tools.removeNote() }
            }
            .padding(.horizontal, ui(8)).frame(height: ui(48)).glassEffect(.regular.interactive(), in: .capsule)
            .accessibilityElement(children: .contain).accessibilityLabel("Note")
            if tools.isCut(field) { CutNote(field: field) }
        }
    }
}

/// Shows itself on the note while the pointer is on it.
struct NoteKindButton: View {
    let tools: Tools, field: Field, kind: Note.Kind
    var body: some View {
        let choice = Choice.noteKind(field, kind)
        ToolButton(kind.name, kind.icon, word: kind.word, isOn: tools.isChosen(choice)) { tools.keep(choice) }.onHover { tools.hover(choice, $0) }
    }
}

/// In the side bar: the notes of the page, and a new one.
struct NoteList: View {
    let tools: Tools, page: Page
    var body: some View {
        VStack(spacing: 8) {
            Button { tools.addNote() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("Add Note")
                    if tools.hasLockedWords { SmallLock() }
                }
                .font(.ui(size: 13, weight: .semibold)).frame(maxWidth: .infinity).frame(height: ui(34)).background { Capsule().fill(.primary.opacity(0.08)) }.contentShape(.capsule)
            }
            .buttonStyle(.plain).pointed(Capsule()).help("Words anywhere on the page, also on photos").accessibilityLabel(asExtra(String(localized: "Add Note"), tools.hasLockedWords))
            let all = tools.notes(of: page.id)
            if !all.isEmpty {
                ScrollView {
                    VStack(spacing: 4) { ForEach(all, id: \.self) { field in row(field) } }
                }
                .frame(height: min(Double(all.count) * ui(38) - 4, ui(110)))
            }
        }
    }
    private func row(_ field: Field) -> some View {
        let note = tools.note(field), text = note?.text ?? "", isOn = tools.note == field
        return Button { tools.select(note: field) } label: {
            HStack(spacing: 8) {
                Image(systemName: (note?.kind ?? .paper).icon).font(.ui(size: 12, weight: .medium)).foregroundStyle(.secondary).frame(width: ui(18))
                Text(text.isEmpty ? String(localized: "Note") : text).font(.ui(size: 13)).foregroundStyle(text.isEmpty ? .secondary : .primary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: ui(34)).background { RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(0.06)) }
            .overlay { if isOn { RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 1.5) } }.contentShape(.rect)
        }
        .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 10)).accessibilityLabel("Note").accessibilityValue(text).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
