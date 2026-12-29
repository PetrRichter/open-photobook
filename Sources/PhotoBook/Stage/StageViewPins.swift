import AppKit
import BookCore
import SwiftUI

/// The controls that stick to something on the stage.
extension StageView {
    // MARK: Controls that stick to something

    func setPins(_ new: [Pin]) {
        var old = Dictionary(pins.map { ($0.pin.id, $0) }) { a, _ in a }
        pins = new.map { pin in
            if let known = old.removeValue(forKey: pin.id) { known.host.show(pin.view(known.isSmall)); return (pin, known.host, known.isSmall) }
            let host = PinHost(rootView: pin.view(false))
            host.isHidden = true; host.isTouchable = pin.isTouchable
            addSubview(host)
            return (pin, host, false)
        }
        for gone in old.values { gone.host.removeFromSuperview() }
        placePins()
    }

    /// While the camera flies only the layers move: a new frame makes AppKit lay out the window, up to 6 ms each time.
    func placePins(flies: Bool = false) {
        guard let stage else { return }
        for i in pins.indices {
            let (pin, host, isSmall) = pins[i]
            guard scatter == nil, stage.showsPins || pin.staysInDrag, let r = stage.rect(of: pin.anchor), r.intersects(bounds.insetBy(dx: -60, dy: -60)) else { if !host.isHidden { host.isHidden = true }; continue }
            if !isSmall { host.wide = host.size.width }
            let small = pin.side == .middle && r.width < max(170, host.wide) || pin.side == .end && r.width < max(100, host.wide - 8)
            if small != isSmall { host.show(pin.view(small)); pins[i].isSmall = small }
            let size = host.size
            let at: CGPoint = switch pin.side {
            case .middle: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2)
            case .above: CGPoint(x: r.midX - size.width / 2, y: r.minY - size.height - 10)
            case .below: CGPoint(x: r.midX - size.width / 2, y: r.maxY + 10)
            case .trailing: CGPoint(x: r.maxX + 12, y: r.midY - size.height / 2)
            case .end: CGPoint(x: max(r.maxX - size.width, r.minX - 8), y: r.midY - size.height / 2)
            case .hint: CGPoint(x: clamp(max(r.maxX, r.minX + 20) - size.width + 20, 12, max(bounds.width - size.width - 12, 12)), y: r.midY + 14)
            case .inside: CGPoint(x: clamp(r.midX - size.width / 2, 12, bounds.width - size.width - 12), y: clamp(r.maxY - size.height - 10, 60, bounds.height - size.height - 76))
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

    /// Measuring a SwiftUI view for every frame is too slow, so it is only done when its size may have changed.
    final class PinHost: NSHostingView<AnyView> {
        private var known: CGSize?
        var isTouchable = true
        /// How wide it is with its words, which differ in every language.
        var wide = 0.0
        override func hitTest(_ point: NSPoint) -> NSView? { isTouchable ? super.hitTest(point) : nil }
        var size: CGSize { if let known { return known }; let new = fittingSize; known = new; return new }
        func show(_ view: AnyView) { rootView = view; known = nil }
        override func invalidateIntrinsicContentSize() { super.invalidateIntrinsicContentSize(); known = nil }
    }
}
