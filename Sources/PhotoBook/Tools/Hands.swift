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

    private func index(at p: CGPoint) -> Int? {
        guard let field = tools.typing, let (line, page) = tools.line(field) else { return nil }
        let rect = tools.onScreen(page.place.rect), k = page.width / rect.width
        return line.flow.index(x: (p.x - rect.minX) * k, y: (p.y - rect.minY) * k)
    }
    private var caretOnScreen: CGRect? {
        guard let field = tools.typing, let (line, page) = tools.line(field) else { return nil }
        return tools.onScreen(line.flow.caret(at: input.string.isEmpty ? 0 : input.selectedRange().location), on: page)
    }

    // MARK: Cursor, marks and the crop's corners

    private final class Ink: NSView {
        enum What { case typing(caret: CGRect?, marks: [CGRect], turned: Bool, hint: ((CGContext) -> Void)?), pointing(CGRect), frame(CGRect) }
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
            case .typing(let caret, let marks, let turned, let hint):
                hint?(context)
                NSColor.controlAccentColor.withAlphaComponent(0.28).setFill()
                for mark in marks { NSBezierPath(rect: mark).fill() }
                if isLit, let caret {
                    NSColor.controlAccentColor.setFill()
                    let bar = turned ? CGRect(x: caret.minX, y: caret.minY - 1, width: caret.width, height: 2) : CGRect(x: caret.minX - 1, y: caret.minY, width: 2, height: caret.height)
                    NSBezierPath(roundedRect: bar, xRadius: 1, yRadius: 1).fill()
                }
            case .frame(let r):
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
    }

    /// Puts everything where the page is now.
    func place() {
        blink?.invalidate(); blink = nil
        if let cropping = tools.cropping, let rect = tools.frame(of: cropping)?.rect { show(.frame(visible(rect)), in: visible(rect).insetBy(dx: -10, dy: -10)); return }
        guard let field = tools.typing else { return show(nil, in: .zero) }
        guard !stage.isMoving, let (line, page) = tools.line(field), let caret = caretOnScreen else { return show(nil, in: .zero) }
        let picked = input.selectedRange(), rect = tools.onScreen(page.place.rect), k = rect.width / page.width
        let marks = input.string.isEmpty || picked.length == 0 ? [] : line.flow.marks(picked.location..<picked.location + picked.length).map { tools.onScreen($0, on: page) }
        var hint: ((CGContext) -> Void)?
        if input.string.isEmpty {
            // Drawn like the text itself, only fainter.
            let slot = Slot(x: line.slot.x, y: line.slot.y, width: line.turned ? line.slot.width + 4 : line.slot.width, height: line.turned ? line.slot.height : line.slot.height + 8)
            hint = { context in
                context.saveGState()
                context.setAlpha(0.32)
                context.translateBy(x: rect.minX, y: rect.maxY); context.scaleBy(x: k * PageText.mmPerPoint, y: -k * PageText.mmPerPoint)
                PagePainter.draw([.text(field.name, font: line.font, size: line.size, slot, turned: line.turned)], paper: page.paper, ink: page.ink, origin: Slot(x: 0, y: 0, width: page.width, height: rect.height / k), height: rect.height / k, context)
                context.restoreGState()
            }
        }
        // The arrow keys move through the same lines as on the page.
        input.font = NSFont(name: line.font, size: line.size)
        input.setFrameSize(NSSize(width: (line.turned ? line.slot.height : line.slot.width) / PageText.mmPerPoint, height: 20))
        ink.isLit = true
        show(.typing(caret: picked.length == 0 ? caret : nil, marks: marks, turned: line.turned, hint: hint), in: tools.onScreen(line.slot, on: page).union(caret).insetBy(dx: -8, dy: -40))
        if picked.length == 0 { blink = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.ink.isLit.toggle() } } }
    }
    private func show(_ what: Ink.What?, in area: CGRect) { if ink.frame != area { ink.frame = area }; ink.what = what }
    private func visible(_ rect: CGRect) -> CGRect { let seen = rect.intersection(tools.visiblePage ?? rect); return seen.isNull ? rect : seen }

    // MARK: The mouse

    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        if tools.cropping != nil { return self }
        if let field = tools.typing, let (line, page) = tools.line(field), tools.onScreen(line.slot, on: page).insetBy(dx: -8, dy: -8).contains(p) { return self }
        return nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    private enum Press { case crop(CGPoint), marking(Int), passed }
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
        case .passed: stage.view.mouseDragged(with: event)
        case nil: break
        }
    }
    override func mouseUp(with event: NSEvent) {
        if case .passed = press { stage.view.mouseUp(with: event) } else if case .crop = press { NSCursor.openHand.set() }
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
    override func mouseMoved(with event: NSEvent) { if window?.ignoresMouseEvents != true { point(at: point(event)) } }
    override func mouseExited(with event: NSEvent) { if window?.ignoresMouseEvents != true { point(at: nil) } }
    /// A text under the pointer shows that it can be typed in, a photo being cropped that it can be moved.
    func point(at p: CGPoint?) {
        var cursor: NSCursor?
        if let p {
            if let cropping = tools.cropping { if tools.frame(of: cropping).map({ visible($0.rect).contains(p) }) ?? false { cursor = .openHand } }
            else if hitTest(convert(p, to: superview)) === self { cursor = .iBeam }
        }
        let new = p.flatMap { stage.isMoving || stage.drag != nil ? nil : tools.text(at: $0) }
        if new != nil { cursor = .iBeam }
        if let cursor { cursor.set() } else if hadCursor { NSCursor.arrow.set() }
        hadCursor = cursor != nil
        guard new != pointed || new == nil && pointed != nil else { return }
        pointed = new
        if tools.typing == nil, tools.cropping == nil { if let new, let box = tools.box(new) { show(.pointing(box), in: box.insetBy(dx: -8, dy: -8)) } else { show(nil, in: .zero) } }
    }
}

extension Tools {
    /// The page the crop is on, on screen: what is trimmed off there cannot be taken hold of.
    var visiblePage: CGRect? {
        guard let cropping else { return nil }
        let id: UUID? = switch cropping.home { case .page(let id): id; case .cover(.back): Self.backID; default: stage.scene.pages.first { $0.month == nil }?.id }
        return stage.page(id).map { onScreen($0.place.rect) }
    }
}
