import AppKit
import BookCore
import SwiftUI

/// The controls that stick to something on the stage.
extension StageView {
    // MARK: Controls that stick to something

    func setPins(_ new: [Pin]) {
        var old = Dictionary(pins.map { ($0.pin.id, $0) }) { a, _ in a }
        pins = new.map { pin in
            if let known = old.removeValue(forKey: pin.id) { known.host.show(pin.view(known.form)); return (pin, known.host, known.form) }
            let host = PinHost(rootView: pin.view(.whole))
            // Counted in, the title bar would push some of them half its height down.
            host.safeAreaRegions = []
            host.isHidden = true; host.isTouchable = pin.isTouchable
            addSubview(host)
            return (pin, host, .whole)
        }
        for gone in old.values { gone.host.removeFromSuperview() }
        placePins()
    }

    /// While the camera flies only the layers move: a new frame makes AppKit lay out the window, up to 6 ms each time.
    func placePins(flies: Bool = false) {
        guard let stage else { return }
        let seen = bounds.insetBy(dx: -60, dy: -60)
        let isLooking = (stage.tools as? Tools)?.closer != nil  // nothing lies over a photo that is looked at closely
        let places = pins.map { pin, _, _ -> CGRect? in
            guard scatter == nil, stage.showsPins || pin.staysInDrag && !isLooking, let r = stage.rect(of: pin.anchor), r.intersects(seen) else { return nil }
            return r
        }
        let forms = self.forms(at: places, stage), free = freeWidth(stage)
        for i in pins.indices {
            let (pin, host, form) = pins[i]
            guard let r = places[i] else { if !host.isHidden { host.isHidden = true }; continue }
            if forms[i] != form { host.show(pin.view(forms[i])); pins[i].form = forms[i] }
            let size = host.size, right = max(free - Double(size.width), 12)
            let at: CGPoint = switch pin.side {
            case .middle: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2)
            case .above: CGPoint(x: r.midX - size.width / 2, y: r.minY - size.height - 10)
            case .below: CGPoint(x: r.midX - size.width / 2, y: r.maxY + 10)
            case .trailing: CGPoint(x: r.maxX + 12, y: r.midY - size.height / 2)
            case .end: CGPoint(x: max(r.maxX - size.width, r.minX - 8), y: r.midY - size.height / 2)
            case .hint: CGPoint(x: clamp(max(r.maxX, r.minX + 20) - size.width + 20, 12, max(bounds.width - size.width - 12, 12)), y: r.midY + 14)
            case .inside: CGPoint(x: clamp(r.midX - size.width / 2, 12, right), y: Self.top(inside: r, high: size.height, window: bounds.height, isPhoto: pin.isAtPhoto))
            case .top: CGPoint(x: clamp(r.midX - size.width / 2, 12, right), y: clamp(r.minY + 10, 60, bounds.height - size.height - 76))
            }
            let frame = CGRect(origin: CGPoint(x: at.x.rounded(), y: at.y.rounded()), size: size)
            // Seen once, just after the start, cause unknown: AppKit ends the app when a view gets such a frame.
            if !(frame.minX + frame.minY + frame.width + frame.height).isFinite {
                #if CHECKS
                print("a control has no place:", pin.id, r, size, stage.camera, stage.size)
                #endif
                continue
            }
            let isFlying = flies && !host.isHidden && host.frame.size == size
            host.layer?.setAffineTransform(isFlying ? CGAffineTransform(translationX: frame.minX - host.frame.minX, y: frame.minY - host.frame.minY) : .identity)
            if !isFlying, host.frame != frame { host.frame = frame }
            if host.isHidden { host.isHidden = false }
            let alpha = wave?.controls ?? 1
            if host.alphaValue != alpha { host.alphaValue = alpha }
        }
    }

    /// Where a note begins that lies on the lower edge of something. A photo that is hardly higher than the note would be hidden: there it stands above the photo, or under
    /// the photo's own bar.
    static func top(inside thing: CGRect, high: Double, window: Double, isPhoto: Bool) -> Double {
        let from = Double(thing.minY), to = Double(thing.maxY)
        let usual: Double = clamp(to - high - 10, 60, window - high - 76), end: Double = to + 10 + ui(48)  // the lower edge of `PhotoControl`
        // Near the bottom of the window that bar stands above the photo itself.
        if !isPhoto || to - from > 2.5 * high || end > window - ui(72) { return usual }
        let above: Double = from - 10 - high, below: Double = end + 8
        if above >= ui(TopBar.height) + 20 { return above }
        return below <= window - high - 76 ? below : usual
    }

    /// How far a control may reach to the right: to the side bar, open or folded, or to the window's edge.
    func freeWidth(_ stage: Stage) -> Double {
        if stage.inset > 0 { return stage.size.width - 12 }
        let width = Double(bounds.width), hasRail = (stage.tools as? Tools)?.hasRail == true
        return hasRail ? Rail.free(of: width, stage.kind) : width - 12
    }

    /// With how many words each control stands there. Those at the end of a name speak alike: as soon as one of them has no room for all its words, all say less.
    private func forms(at places: [CGRect?], _ stage: Stage) -> [Pin.Form] {
        for (pin, host, form) in pins {
            if host.scale != ui(1) {  // larger words, or the first time
                host.scale = ui(1); host.narrow = 0
                if form != .whole { host.show(pin.view(.whole)); host.wide = host.size.width; host.show(pin.view(form)) }
            }
            if form == .whole { host.wide = host.size.width }
        }
        func free(_ i: Int) -> Double? {
            guard pins[i].pin.side == .end, let r = places[i] else { return nil }
            let end = pins[i].pin.room.flatMap { stage.rect(of: $0) }?.maxX ?? r.maxX
            return max(end, r.maxX) - r.minX + 8  // it may begin a little before its place, see `placePins`
        }
        let isTight = pins.indices.contains { i in free(i).map { $0 < pins[i].host.wide } ?? false }
        return pins.indices.map { i in
            let (pin, host, form) = pins[i]
            guard let r = places[i] else { return form }
            if pin.side == .middle { return r.width < max(170, host.wide) ? .icon : .whole }
            guard isTight, let room = free(i) else { return .whole }
            if host.narrow == 0, let short = pin.short {
                host.show(short()); host.narrow = host.size.width
                host.show(pin.view(form))
            }
            return host.narrow > 0 && host.narrow <= room ? .short : .icon
        }
    }

    /// Measuring a SwiftUI view for every frame is too slow, so it is only done when its size may have changed.
    final class PinHost: NSHostingView<AnyView> {
        private var known: CGSize?
        var isTouchable = true
        /// How wide it is with its words, which differ in every language.
        var wide = 0.0
        /// The same with fewer words; 0 until it was needed.
        var narrow = 0.0
        /// How large the app's words were when it was measured.
        var scale = 0.0
        override func hitTest(_ point: NSPoint) -> NSView? { isTouchable ? super.hitTest(point) : nil }
        var size: CGSize { if let known { return known }; let new = fittingSize; known = new; return new }
        func show(_ view: AnyView) { rootView = view; known = nil }
        override func invalidateIntrinsicContentSize() { super.invalidateIntrinsicContentSize(); known = nil }
    }
}
