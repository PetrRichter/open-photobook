import AppKit
import BookCore
import SwiftUI

/// The pointer, the trackpad and the keys. What they mean is asked of the tools and the view that is shown.
extension StageView {
    // MARK: Hands

    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    // A check's window ignores the mouse, but macOS still reports where the pointer is.
    override func mouseMoved(with event: NSEvent) {
        if window?.ignoresMouseEvents == true { return }
        isOnControl = isCovered(at: event.locationInWindow)
        point(to: isOnControl ? nil : point(event))
    }
    /// Under a control nothing rises.
    func isCovered(at p: CGPoint) -> Bool { window?.contentView?.hitTest(p) !== self }
    override func mouseExited(with event: NSEvent) { if window?.ignoresMouseEvents != true { isOnControl = false; point(to: nil) } }
    func point(to p: CGPoint?) { pointer = p; stage?.pointerMoved(inside: p != nil) }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self); pressDown(at: point(event), time: event.timestamp, clicks: event.clickCount) }
    override func mouseDragged(with event: NSEvent) { pressMove(to: point(event), time: event.timestamp) }
    override func mouseUp(with event: NSEvent) { pressUp(at: point(event), time: event.timestamp, clicks: event.clickCount) }

    func pressDown(at p: CGPoint, time: Double, clicks: Int = 1) {
        guard let stage else { return }
        if clicks < 2 { stage.stop() }  // the first of two clicks may have sent the camera off
        stage.isHeld = true
        ownsPress = stage.placement.press(.began, at: p, time: time, stage: stage)
        if ownsPress { stage.wake(); return }
        let hit = stage.hit(p)
        press = (p, p, time, .zero, stage.placement.skip(hit, stage: stage) ? nil : hit, false)
    }
    func pressMove(to p: CGPoint, time: Double) {
        if ownsPress, let stage { pointer = p; _ = stage.placement.press(.changed, at: p, time: time, stage: stage); return stage.wake() }
        guard let stage, var now = press else { return }
        pointer = p
        let d = CGSize(width: p.x - now.last.x, height: p.y - now.last.y)
        if !now.isDragging {
            guard hypot(p.x - now.at.x, p.y - now.at.y) > 4 else { return }
            // Just after a page was turned its photos are not there to be taken yet. The hand is asked again as it goes on, so that the drag is not lost.
            if stage.kind == .book, case .photo = now.hit, !stage.placement.canDrag(stage.camera, size: stage.size) { now.last = p; now.time = time; press = now; return }
            now.isDragging = true
            if stage.placement.pickUp(now.hit, at: now.at, stage: stage) {} else if case .photo(let photo) = now.hit, stage.placement.canDrag(stage.camera, size: stage.size) { stage.pickUp(photo, at: p) }
        }
        if stage.drag != nil { stage.moveDrag(to: p) }
        else if stage.placement.isCarrying { stage.placement.carry(to: p, stage: stage) }
        else if stage.kind == .canvas || stage.kind == .flow {
            let e = approach(0.03, max(time - now.time, 0.001)), dt = max(time - now.time, 0.001)
            now.speed.width += (d.width / dt - now.speed.width) * e; now.speed.height += (d.height / dt - now.speed.height) * e
            stage.pan(by: stage.kind == .flow ? CGSize(width: 0, height: d.height) : d)
        }
        now.last = p; now.time = time
        press = now
    }
    func pressUp(at p: CGPoint, time: Double, clicks: Int = 1) {
        if ownsPress, let stage { ownsPress = false; stage.isHeld = false; _ = stage.placement.press(.ended, at: p, time: time, stage: stage); return stage.wake() }
        guard let stage, let now = press else { return }
        press = nil
        stage.isHeld = false
        if stage.drag != nil { return stage.drop() }
        if stage.placement.isCarrying { return stage.placement.putDown(isDropped: true, stage: stage) }
        if !now.isDragging {
            if hypot(p.x - now.at.x, p.y - now.at.y) > 4 { return stage.wake() }  // meant as a drag
            if stage.tools?.click(now.hit, at: p, count: clicks) == true {}
            else if clicks == 2 { stage.placement.doubleClick(now.hit, stage: stage) } else { stage.placement.click(now.hit, stage: stage) }
            return stage.wake()
        }
        if time - now.time < 0.08 { stage.throwCamera(stage.kind == .flow ? CGSize(width: 0, height: now.speed.height) : now.speed) }
    }

    override func scrollWheel(with event: NSEvent) {
        guard let stage, stage.drag == nil, !stage.placement.isCarrying else { return }
        if event.phase == .began { stage.stop() }
        if event.phase == .began || event.phase == .changed { stage.isHeld = true }
        if event.phase == .ended || event.phase == .cancelled { stage.isHeld = false }
        if event.phase == .mayBegin { return stage.stop() }
        stage.placement.scroll(event, at: point(event), stage: stage)
    }
    override func magnify(with event: NSEvent) {
        guard let stage, stage.drag == nil, !stage.placement.isCarrying else { return }
        stage.isHeld = event.phase == .began || event.phase == .changed
        stage.placement.pinch(event.magnification, event.phase, at: point(event), stage: stage)
    }
    /// A double tap with two fingers: closer, or back out.
    override func smartMagnify(with event: NSEvent) { doubleTap(at: point(event)) }
    /// It only looks: a click there may put a photo into the book, or turn a page.
    func doubleTap(at p: CGPoint) {
        guard let stage, stage.drag == nil, !stage.placement.isCarrying else { return }
        let hit = stage.hit(p), tools = stage.tools as? Tools
        if let tools, tools.closer != nil { return tools.endCloser() }
        if stage.kind == .canvas, stage.focused.isClose { return stage.back() }
        // In Canvas and on Flow's wall that is how one comes closer.
        if stage.kind == .canvas || stage.kind == .flow && !stage.placement.canDrag(stage.camera, size: stage.size) { return stage.placement.click(hit, stage: stage) }
        guard let tools, case .photo(let photo) = hit, !photo.id.isInGrid else { return }
        tools.endTyping(); tools.endCrop(keep: true)
        let page: UUID? = if case .cover(let side) = photo.home { tools.id(of: side) } else { photo.home.page }
        stage.select(photo.id, page: page)
        tools.look(at: photo.id)
    }

    /// A click with Control, or with two fingers. A note has its own menu in `Hands`.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let stage, press == nil else { return nil }
        return (stage.tools as? Tools)?.menu(for: stage.hit(point(event)))
    }

    // Edit > Cut, Copy and Paste, for the selected note. While words are typed the text view in `Hands` answers.
    @objc func copy(_ sender: Any?) { (stage?.tools as? Tools)?.copyNote() }
    @objc func cut(_ sender: Any?) { (stage?.tools as? Tools)?.cutNote() }
    @objc func paste(_ sender: Any?) { (stage?.tools as? Tools)?.pasteNote() }

    override func keyDown(with event: NSEvent) {
        guard let stage else { return }
        let isTab = event.keyCode == 48
        if stage.intro.scene != nil { if isTab { super.keyDown(with: event) } else { stage.intro.key(event) }; return }
        // The bookshelf and the offer lie over the book. When nothing in them has the keys, they still are not meant for the pages below.
        if stage.bookWaits {
            if event.keyCode == 53 { stage.back() } else if isTab { super.keyDown(with: event) }
            return
        }
        if stage.drag != nil || stage.placement.isCarrying {  // what Escape puts back is let go of
            if event.keyCode == 53 { press = nil; stage.isHeld = false }
        } else if stage.tools?.key(event) == true || stage.placement.skip(nil, stage: stage) { return }
        switch event.specialKey {
        case .leftArrow, .upArrow, .pageUp: stage.step(-1)
        case .rightArrow, .downArrow, .pageDown: stage.step(1)
        case .delete, .deleteForward: if let tools = stage.tools as? Tools { tools.removePhoto() } else { stage.removeSelected() }
        case .carriageReturn, .enter: if stage.desk.press() {} else if let id = stage.focused.spread { stage.fly(to: .spread(id)) }
        default:
            switch event.charactersIgnoringModifiers {
            case "\u{1b}": if !(stage.guide.isInSight && stage.guide.leave()) { stage.back() }
            case "+", "=": stage.zoomStep(0.35)
            case "-": stage.zoomStep(-0.35)
            case "0": stage.showWhole()
            default: super.keyDown(with: event)
            }
        }
    }
}

extension StageView: NSUserInterfaceValidations {
    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        let tools = stage?.tools as? Tools
        switch item.action {
        case #selector(copy(_:)), #selector(cut(_:)): return tools?.canCopyNote == true
        case #selector(paste(_:)): return tools?.canPasteNote == true
        default: return true
        }
    }
}
