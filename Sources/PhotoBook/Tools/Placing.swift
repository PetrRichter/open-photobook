import SwiftUI

/// `aboveAtEdge`: above it, but at the left edge of the window.
enum Beside {
    case above, below, leading, trailing, aboveAtEdge

    /// Where the bar of a photo may stand, and how bad it is to cover the loose photos under it (`Tools.looseUnder`). Only a photo across both pages has them there. It fills nearly the
    /// whole width: beside it is no room, and a bar pushed back into a small window would lie over the photo's middle and under the side bar.
    static func photo(over loose: [CGRect]) -> (sides: [Beside], weight: Double) {
        loose.isEmpty ? ([.below, .above, .trailing, .leading], 5) : ([.below, .above], 20)
    }
}

/// Where a control of this size goes: next to the thing it changes, inside the window, clear of the thing itself and as far as
/// possible of what else is in the way. The first side that is free wins. `weight`: how bad it is to cover what is in the way; the thing itself counts 20.
func corner(of size: CGSize, beside thing: CGRect, on sides: [Beside], inside: CGRect, avoiding: [CGRect] = [], weight: Double = 5, gap: Double = 10) -> CGPoint {
    let seen = thing.intersection(inside), target = seen.isNull || seen.isEmpty ? thing : seen
    func area(_ a: CGRect, _ b: CGRect) -> Double { let c = a.intersection(b); return c.isNull ? 0 : c.width * c.height }
    var best: (cost: Double, at: CGPoint)?
    for (i, side) in sides.enumerated() {
        let wanted = switch side {
        case .above: CGPoint(x: target.midX - size.width / 2, y: target.minY - gap - size.height)
        case .below: CGPoint(x: target.midX - size.width / 2, y: target.maxY + gap)
        case .leading: CGPoint(x: target.minX - gap - size.width, y: target.midY - size.height / 2)
        case .trailing: CGPoint(x: target.maxX + gap, y: target.midY - size.height / 2)
        case .aboveAtEdge: CGPoint(x: inside.minX, y: target.minY - gap - size.height)
        }
        let at = CGPoint(x: clamp(wanted.x, inside.minX, max(inside.maxX - size.width, inside.minX)).rounded(), y: clamp(wanted.y, inside.minY, max(inside.maxY - size.height, inside.minY)).rounded())
        let frame = CGRect(origin: at, size: size)
        let cost = area(frame, thing) * 20 + avoiding.reduce(0) { $0 + area(frame, $1) } * weight + Double(i)
        if cost < best?.cost ?? .infinity { best = (cost, at) }
    }
    return best?.at ?? inside.origin
}

/// Fills the window and puts its content beside something in it.
struct PlacedBeside: Layout {
    let thing: CGRect, sides: [Beside], window: CGSize
    var gap = 10.0, avoiding: [CGRect] = [], weight = 5.0
    /// Where it may stand, and the bar at the bottom, if they are not the usual ones.
    var inside: CGRect?, bar: CGRect?

    /// The window without its edges and the bar at the top.
    static func inside(_ window: CGSize) -> CGRect {
        let top: Double = 16 + 40 * Reading.saved  // `TopBar.height`, and some air
        return CGRect(x: 6, y: top, width: max(window.width - 12, 10), height: max(window.height - top - 12, 10))
    }
    /// The bar at the bottom, which is only in the middle.
    static func bottomBar(_ window: CGSize) -> CGRect { let k = Reading.saved; return CGRect(x: window.width / 2 - 330 * k, y: window.height - 72 * k, width: 660 * k, height: 72 * k) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions(by: .zero) }  // its own size would make the window grow
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            let at = corner(of: size, beside: thing, on: sides, inside: inside ?? Self.inside(window), avoiding: [bar ?? Self.bottomBar(window)] + avoiding, weight: weight, gap: gap)
            view.place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), proposal: ProposedViewSize(size))
        }
    }
}
