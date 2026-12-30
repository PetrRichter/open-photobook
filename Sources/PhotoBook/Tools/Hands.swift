import AppKit
import BookCore

/// Lies over the stage and takes the mouse only while a photo is moved in its frame or a text is typed; otherwise everything goes
/// through to the stage. The page itself draws the typed text, so it stands exactly where it will be printed; here is only the
/// cursor, what is marked, and a text view nobody sees that knows about keys, accents, other scripts and pasting.
@MainActor final class Hands: NSView, NSTextViewDelegate {
    private unowned let tools: Tools
    private let ink = Ink(), input = Input(usingTextLayoutManager: false)
    private var blink: Timer?

    init(_ tools: Tools) {
        self.tools = tools
        super.init(frame: .zero)
        ink.isHidden = true; ink.wantsLayer = true
        input.delegate = self
        input.isRichText = false; input.allowsUndo = false; input.alphaValue = 0
        input.isAutomaticQuoteSubstitutionEnabled = false; input.isAutomaticSpellingCorrectionEnabled = false
        input.textContainerInset = .zero; input.textContainer?.lineFragmentPadding = 0
        input.ended = { [unowned self] in self.tools.endTyping() }
        input.place = { [unowned self] in caretOnScreen }
        input.isHidden = true
        addSubview(input); addSubview(ink)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private var stage: Stage { tools.stage }

    // MARK: Typing

    private final class Input: NSTextView {
        var ended: () -> Void = {}, place: () -> CGRect? = { nil }
        override func resignFirstResponder() -> Bool { let done = super.resignFirstResponder(); if done { ended() }; return done }
        /// Where macOS shows accents and suggestions.
        override func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
            guard let rect = place(), let window, let stage = superview else { return super.firstRect(forCharacterRange: range, actualRange: actualRange) }
            return window.convertToScreen(stage.convert(rect, to: nil))
        }
    }
    /// The text view is being set up, or put away: what it reports then is not typing.
    private var isBusy = false

    func type(_ string: String, at point: CGPoint?) {
        guard let field = tools.typing else { return }
        isBusy = true
        input.isHidden = false
        input.string = string
        input.setAccessibilityLabel(field.name)
        window?.makeFirstResponder(input)
        isBusy = false
        let end = (string as NSString).length
        // A click puts the cursor there. Without one everything is marked, ready to be replaced.
        if let point, let at = index(at: point) { input.setSelectedRange(NSRange(location: min(at, end), length: 0)) } else { input.setSelectedRange(NSRange(location: 0, length: end)) }
        place()
    }
    /// The book has another text: undo, for one.
    func take(_ string: String) { if input.string != string { isBusy = true; input.string = string; isBusy = false } }
    func endTyping() {
        isBusy = true
        if window?.firstResponder === input { window?.makeFirstResponder(stage.view) }
        input.isHidden = true
        isBusy = false
        place()
    }
    func textDidChange(_ notification: Notification) { if !isBusy { tools.typed(input.string); place() } }
    func textViewDidChangeSelection(_ notification: Notification) { if !isBusy { place() } }
    func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): if tools.typing?.isShort != true { return false }
        case #selector(NSResponder.cancelOperation(_:)), #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): break
        default: return false
        }
        tools.endTyping()
        return true
    }

    /// Where this point is on the words before they are turned.
    private func unturned(_ p: CGPoint, _ line: Tools.Line, _ page: PageSpot) -> CGPoint {
        if line.turn == 0 { return p }
        let m = tools.onScreen(line.slot, on: page).middle, x = p.x - m.x, y = p.y - m.y
        return CGPoint(x: m.x + x * cos(line.turn) + y * sin(line.turn), y: m.y + y * cos(line.turn) - x * sin(line.turn))
    }
    private func index(at p: CGPoint) -> Int? {
        guard let field = tools.typing, let (line, page) = tools.line(field) else { return nil }
        let p = unturned(p, line, page)
        let rect = tools.onScreen(page.place.rect), k = page.width / rect.width
        return line.flow.index(x: (p.x - rect.minX) * k, y: (p.y - rect.minY) * k)
    }
    private var caretOnScreen: CGRect? {
        guard let field = tools.typing, let (line, page) = tools.line(field) else { return nil }
        return tools.onScreen(line.flow.caret(at: input.string.isEmpty ? 0 : input.selectedRange().location), on: page)
    }

    // MARK: Cursor, marks and the crop's corners

    private final class Ink: NSView {
        enum What { case typing(caret: CGRect?, marks: [CGRect], turned: Bool, hint: ((CGContext) -> Void)?, spin: Spin?), pointing(CGRect), frame(CGRect, fold: Double?), note(NoteMarks) }
        /// A note is turned around its middle, and what lies on it with it.
        struct Spin { let middle: CGPoint, turn: Double
            func apply(to context: CGContext) { context.translateBy(x: middle.x, y: middle.y); context.rotate(by: turn); context.translateBy(x: -middle.x, y: -middle.y) }
        }
        /// Its edge, what can be taken hold of, and the lines of the page it has snapped to. All as it lies unturned, but `tip` and `lines`.
        struct NoteMarks { var spin: Spin, box: CGRect?, corner = 0.0, handles: [Grip: CGPoint] = [:], tip: CGPoint? = nil, lines: [CGRect] = [], isFaint = false }
        var what: What? { didSet { isHidden = what == nil; needsDisplay = true } }
        var isLit = true { didSet { needsDisplay = true } }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func draw(_ dirtyRect: NSRect) {
            guard let what, let context = NSGraphicsContext.current?.cgContext else { return }
            context.translateBy(x: -frame.minX, y: -frame.minY)
            switch what {
            case .pointing(let box):
                NSColor.controlAccentColor.withAlphaComponent(0.12).setFill()
                NSBezierPath(roundedRect: box.insetBy(dx: -6, dy: -3), xRadius: 6, yRadius: 6).fill()
            case .note(let note): draw(note, context)
            case .typing(let caret, let marks, let turned, let hint, let spin):
                spin?.apply(to: context)
                hint?(context)
                NSColor.controlAccentColor.withAlphaComponent(0.28).setFill()
                for mark in marks { NSBezierPath(rect: mark).fill() }
                if isLit, let caret {
                    NSColor.controlAccentColor.setFill()
                    let bar = turned ? CGRect(x: caret.minX, y: caret.minY - 1, width: caret.width, height: 2) : CGRect(x: caret.minX - 1, y: caret.minY, width: 2, height: caret.height)
                    NSBezierPath(roundedRect: bar, xRadius: 1, yRadius: 1).fill()
                }
            case .frame(let r, let fold):
                // The photo lies over the fold while it is moved, so a quiet line says where that is.
                if let fold {
                    NSColor.black.withAlphaComponent(0.22).setFill(); NSBezierPath(rect: CGRect(x: fold - 1.5, y: r.minY, width: 3, height: r.height)).fill()
                    NSColor.white.withAlphaComponent(0.85).setFill(); NSBezierPath(rect: CGRect(x: fold - 0.5, y: r.minY, width: 1, height: r.height)).fill()
                }
                // Corners like those in Photos, just outside the frame.
                let l = min(22, r.width / 3, r.height / 3), o = r.insetBy(dx: -2, dy: -2), path = NSBezierPath()
                for (x, sx) in [(o.minX, 1.0), (o.maxX, -1.0)] {
                    for (y, sy) in [(o.minY, 1.0), (o.maxY, -1.0)] {
                        path.move(to: CGPoint(x: x + l * sx, y: y)); path.line(to: CGPoint(x: x, y: y)); path.line(to: CGPoint(x: x, y: y + l * sy))
                    }
                }
                NSColor.white.withAlphaComponent(0.9).setStroke()
                let line = NSBezierPath(rect: r.insetBy(dx: -1.5, dy: -1.5)); line.lineWidth = 3; line.stroke()  // over the ring
                path.lineWidth = 5; path.lineCapStyle = .round; path.lineJoinStyle = .round
                context.setShadow(offset: .zero, blur: 3, color: CGColor(gray: 0, alpha: 0.45))
                NSColor.white.setStroke(); path.stroke()
            }
        }
        private func draw(_ note: NoteMarks, _ context: CGContext) {
            let accent = NSColor.controlAccentColor
            accent.setFill()
            for line in note.lines { NSBezierPath(rect: line).fill() }
            func knob(_ p: CGPoint, _ size: CGSize) {
                let path = NSBezierPath(roundedRect: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), xRadius: min(size.width, size.height) / 2, yRadius: min(size.width, size.height) / 2)
                context.saveGState(); defer { context.restoreGState() }
                context.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: CGColor(gray: 0, alpha: 0.35))
                NSColor.white.setFill(); path.fill()
                context.setShadow(offset: .zero, blur: 0, color: nil)
                accent.setStroke(); path.lineWidth = 1.5; path.stroke()
            }
            context.saveGState()
            note.spin.apply(to: context)
            if let box = note.box {
                let ring = NSBezierPath(roundedRect: box, xRadius: note.corner, yRadius: note.corner)
                accent.withAlphaComponent(note.isFaint ? 0.45 : 1).setStroke(); ring.lineWidth = 1.5; ring.stroke()
                if let turn = note.handles[.turn] { let stem = NSBezierPath(); stem.move(to: CGPoint(x: turn.x, y: turn.y < box.midY ? box.minY : box.maxY)); stem.line(to: turn); stem.lineWidth = 1.5; stem.stroke() }
            }
            if let turn = note.handles[.turn] { knob(turn, CGSize(width: 13, height: 13)) }
            if let side = note.handles[.width] { knob(side, CGSize(width: 8, height: 22)) }
            context.restoreGState()
            if let tip = note.tip { knob(tip, CGSize(width: 13, height: 13)) }
        }
    }

    /// Puts everything where the page is now.
    func place() {
        blink?.invalidate(); blink = nil
        if let cropping = tools.cropping, let rect = tools.frame(of: cropping)?.rect {
            let isAcross = cropping.home.page.map(tools.model.year.isAcross) ?? false
            return show(.frame(visible(rect), fold: isAcross ? rect.midX : nil), in: visible(rect).insetBy(dx: -10, dy: -10))
        }
        guard let field = tools.typing else { return placeNote() }
        guard !stage.isMoving, let (line, page) = tools.line(field), let caret = caretOnScreen else { return show(nil, in: .zero) }
        let picked = input.selectedRange(), rect = tools.onScreen(page.place.rect), k = rect.width / page.width
        let marks = input.string.isEmpty || picked.length == 0 ? [] : line.flow.marks(picked.location..<picked.location + picked.length).map { tools.onScreen($0, on: page) }
        var hint: ((CGContext) -> Void)?
        if input.string.isEmpty {
            // Drawn like the text itself, only fainter.
            let slot = Slot(x: line.slot.x, y: line.slot.y, width: line.turned ? line.slot.width + 4 : line.slot.width, height: line.turned ? line.slot.height : line.slot.height + 8)
            hint = { context in
                context.saveGState()
                context.setAlpha(field.part == .notes ? 0.55 : 0.32)  // on a photo it has to stand out more
                context.translateBy(x: rect.minX, y: rect.maxY); context.scaleBy(x: k * PageText.mmPerPoint, y: -k * PageText.mmPerPoint)
                PagePainter.draw([.text(field.name, font: line.font, size: line.size, slot, turned: line.turned)], paper: page.paper, ink: page.ink, origin: Slot(x: 0, y: 0, width: page.width, height: rect.height / k), height: rect.height / k, context)
                context.restoreGState()
            }
        }
        let spin = line.turn == 0 ? nil : Ink.Spin(middle: tools.onScreen(line.slot, on: page).middle, turn: line.turn)
        // The arrow keys move through the same lines as on the page.
        input.font = NSFont(name: line.font.font, size: line.size); input.alignment = line.font.align == .center ? .center : line.font.align == .right ? .right : .left
        input.setFrameSize(NSSize(width: (line.turned ? line.slot.height : line.slot.width) / PageText.mmPerPoint, height: 20))
        ink.isLit = true
        show(.typing(caret: picked.length == 0 ? caret : nil, marks: marks, turned: line.turned, hint: hint, spin: spin), in: spin == nil ? tools.onScreen(line.slot, on: page).union(caret).insetBy(dx: -8, dy: -40) : round(tools.onScreen(line.slot, on: page).insetBy(dx: -40, dy: -40)))
        if picked.length == 0 { blink = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.ink.isLit.toggle() } } }
    }
    /// Around whichever way it is turned.
    private func round(_ rect: CGRect) -> CGRect { let r = hypot(rect.width, rect.height) / 2; return CGRect(x: rect.midX - r, y: rect.midY - r, width: 2 * r, height: 2 * r) }
    /// The selected note: while a hand has it, only what the hand needs to see.
    private func placeNote() {
        guard !stage.isMoving, let (note, page) = tools.drawn(tools.note) else { return show(nil, in: .zero) }
        var marks = marks(of: note, on: page)
        let whole = tools.onScreen(page.place.rect), k = whole.width / page.width
        for handle in Tools.handles(of: note, mm: 1 / k) { marks.handles[handle.grip] = CGPoint(x: marks.spin.middle.x + handle.x * k, y: marks.spin.middle.y + handle.y * k) }
        marks.tip = note.tip.map { CGPoint(x: whole.minX + $0.x * k, y: whole.minY + $0.y * k) }
        var area = round(marks.box!.insetBy(dx: -40, dy: -40))
        if let tip = marks.tip { area = area.union(CGRect(origin: tip, size: .zero).insetBy(dx: -12, dy: -12)) }
        if let grasp = tools.grasp {
            if grasp.grip != .width, grasp.grip != .turn { marks.box = nil }
            marks.handles = marks.handles.filter { $0.key == grasp.grip }
            if grasp.grip != .tip { marks.tip = nil }
            if let x = grasp.across { marks.lines.append(CGRect(x: whole.minX + x * k - 0.5, y: whole.minY, width: 1, height: whole.height)) }
            if let y = grasp.down { marks.lines.append(CGRect(x: whole.minX, y: whole.minY + y * k - 0.5, width: whole.width, height: 1)) }
            for line in marks.lines { area = area.union(line) }
        }
        show(.note(marks), in: area)
    }
    private func marks(of note: Note.Drawn, on page: PageSpot) -> Ink.NoteMarks {
        let box = tools.onScreen(note.box, on: page), edge = note.kind == .plain ? 4.0 : 0.75, k = box.width / note.box.width
        return Ink.NoteMarks(spin: Ink.Spin(middle: box.middle, turn: note.turn), box: box.insetBy(dx: -edge, dy: -edge), corner: note.kind == .bubble ? min(6 * k, box.height / 2) + edge : note.kind == .plain ? 5 : 1)
    }
    private func show(_ what: Ink.What?, in area: CGRect) { if ink.frame != area { ink.frame = area }; ink.what = what }
    private func visible(_ rect: CGRect) -> CGRect { let seen = rect.intersection(tools.visiblePage ?? rect); return seen.isNull ? rect : seen }

    // MARK: The mouse

    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        if tools.cropping != nil { return self }
        if let field = tools.typing, let (line, page) = tools.line(field), tools.onScreen(line.slot, on: page).insetBy(dx: -8, dy: -8).contains(unturned(p, line, page)) { return self }
        // SwiftUI's controls lie above, so whatever reaches this place is meant for the page.
        return tools.grip(at: p) == nil ? nil : self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    /// `types`: letting go without having moved it starts the typing.
    private enum Press { case crop(CGPoint), marking(Int), note(Field, Grip, from: CGPoint, types: Bool), passed }
    private var press: Press?

    override func mouseDown(with event: NSEvent) {
        let p = point(event)
        if let cropping = tools.cropping {
            if tools.frame(of: cropping).map({ visible($0.rect).contains(p) }) ?? false {
                if event.clickCount == 2 { tools.endCrop(keep: true); press = nil } else { press = .crop(p); NSCursor.closedHand.set() }
            } else {  // a click beside it is a click like any other
                tools.endCrop(keep: true)
                press = .passed; stage.view.mouseDown(with: event)
            }
        } else if let (field, grip) = tools.grip(at: p) {
            let isKnown = tools.note == field && tools.typing == nil
            press = .note(field, grip, from: p, types: grip == .paper && (isKnown || event.clickCount == 2))
            if tools.note != field { window?.makeFirstResponder(stage.view); tools.select(note: field) }
        } else if let at = index(at: p) {
            let old = input.selectedRange()
            if event.clickCount > 1 { input.setSelectedRange(input.selectionRange(forProposedRange: NSRange(location: at, length: 0), granularity: event.clickCount == 2 ? .selectByWord : .selectByParagraph)); press = nil; return }
            let start = event.modifierFlags.contains(.shift) ? (at < old.location ? old.location + old.length : old.location) : at
            press = .marking(start); mark(start, at)
        }
    }
    private func mark(_ a: Int, _ b: Int) { input.setSelectedRange(NSRange(location: min(a, b), length: abs(a - b))) }
    override func mouseDragged(with event: NSEvent) {
        let p = point(event)
        switch press {
        case .crop(let last): press = .crop(p); tools.moveCrop(by: CGSize(width: p.x - last.x, height: p.y - last.y))
        case .marking(let start): if let at = index(at: p) { mark(start, at) }
        case .note(let field, let grip, let from, _):
            if tools.grasp == nil {
                guard hypot(p.x - from.x, p.y - from.y) > 3 else { return }
                tools.grasp(field, grip, at: from)
                if grip == .paper { NSCursor.closedHand.set() }
            }
            tools.moveNote(to: p)
        case .passed: stage.view.mouseDragged(with: event)
        case nil: break
        }
    }
    override func mouseUp(with event: NSEvent) {
        if case .note(let field, _, _, let types) = press {
            if tools.grasp != nil { tools.letGo(); NSCursor.openHand.set() } else if types { tools.type(field, at: point(event)) }
        } else if case .passed = press { stage.view.mouseUp(with: event) } else if case .crop = press { NSCursor.openHand.set() }
        press = nil
    }
    override func scrollWheel(with event: NSEvent) {
        guard let zoom = tools.cropping.map({ $0.placed.focus?.zoom ?? 1 }) else { return super.scrollWheel(with: event) }
        tools.zoomCrop(to: zoom * exp(clamp(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 18), -120, 120) * 0.004), at: point(event))
    }
    override func magnify(with event: NSEvent) {
        guard let zoom = tools.cropping.map({ $0.placed.focus?.zoom ?? 1 }) else { return super.magnify(with: event) }
        tools.zoomCrop(to: zoom * max(1 + event.magnification, 0.2), at: point(event))
    }

    // MARK: Pointing

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    private var pointed: Field?, hadCursor = false
    /// What can be done with the note under the pointer.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let (field, _) = tools.grip(at: point(event)) else { return super.menu(for: event) }
        if tools.note != field { tools.select(note: field) }
        let menu = NSMenu()
        func item(_ name: String, isOn: Bool = false, _ action: @escaping () -> Void) { menu.addItem(ActionItem(name, isOn: isOn, action)) }
        item(String(localized: "Edit Note")) { [tools] in tools.type(field) }
        item(String(localized: "Duplicate Note")) { [tools] in tools.duplicateNote() }
        menu.addItem(.separator())
        for kind in Note.Kind.allCases { item(String(localized: kind.name), isOn: tools.isChosen(.noteKind(field, kind))) { [tools] in tools.keep(.noteKind(field, kind)) } }
        menu.addItem(.separator())
        item(String(localized: "Remove Note")) { [tools] in tools.removeNote() }
        return menu
    }
    override func mouseMoved(with event: NSEvent) { if window?.ignoresMouseEvents != true { point(at: point(event)) } }
    override func mouseExited(with event: NSEvent) { if window?.ignoresMouseEvents != true { point(at: nil) } }
    /// A text under the pointer shows that it can be typed in, a photo being cropped that it can be moved.
    func point(at p: CGPoint?) {
        var cursor: NSCursor?
        if let p {
            if let cropping = tools.cropping { if tools.frame(of: cropping).map({ visible($0.rect).contains(p) }) ?? false { cursor = .openHand } }
            else if let grip = tools.grip(at: p)?.grip { cursor = switch grip { case .paper: .openHand; case .width: .resizeLeftRight; case .turn, .tip: .crosshair } }
            else if hitTest(convert(p, to: superview)) === self { cursor = .iBeam }
        }
        let new = p.flatMap { stage.isMoving || stage.drag != nil ? nil : tools.grip(at: $0)?.field ?? tools.text(at: $0) }
        if let new, new.part != .notes { cursor = .iBeam }
        if let cursor { cursor.set() } else if hadCursor { NSCursor.arrow.set() }
        hadCursor = cursor != nil
        guard new != pointed || new == nil && pointed != nil else { return }
        pointed = new
        if tools.typing == nil, tools.cropping == nil {
            // The selected note has its edge already.
            if tools.note != nil, new == nil || new == tools.note { return placeNote() }
            if let (note, page) = tools.drawn(new) {
                var marks = marks(of: note, on: page)
                marks.isFaint = true
                return show(.note(marks), in: round(marks.box!.insetBy(dx: -4, dy: -4)))
            }
            if let new, let box = tools.box(new) { show(.pointing(box), in: box.insetBy(dx: -8, dy: -8)) } else { show(nil, in: .zero) }
        }
    }
}

/// A menu item that does something by itself.
final class ActionItem: NSMenuItem {
    private let act: () -> Void
    init(_ name: String, isOn: Bool = false, _ act: @escaping () -> Void) {
        self.act = act
        super.init(title: name, action: #selector(chosen), keyEquivalent: "")
        target = self; state = isOn ? .on : .off
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func chosen() { act() }
}

extension Tools {
    /// The page the crop is on, or both, on screen: what is trimmed off there cannot be taken hold of.
    var visiblePage: CGRect? {
        guard let cropping else { return nil }
        let id: UUID? = switch cropping.home { case .page(let id): id; case .cover(.back): Self.backID; default: stage.scene.pages.first { $0.month == nil }?.id }
        guard let page = stage.page(id) else { return nil }
        let beside = id.flatMap { model.year.isAcross($0) ? model.year.openPages(with: $0)?.right.id : nil }.flatMap { stage.page($0) }
        return onScreen(beside.map { page.place.rect.union($0.place.rect) } ?? page.place.rect)
    }
}
