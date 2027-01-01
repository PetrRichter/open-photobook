import AppKit
import BookCore
import SwiftUI

/// The scrubber at the right edge: a mark for every spread, longer ones where a month begins. Like the map and the strip of the other
/// views it is drawn in layers of its own and moved by the stage's clock; SwiftUI only lays the glass.
final class RailMapView: NSView {
    @Observable final class Shown {
        /// The scrubber is of use here.
        var isHere = false
        /// The stop under the pointer or the hand, and its height in the view.
        var stop: FlowPlacement.Stop?
        var y = 0.0
        /// Its pages, or the cover, in small.
        var pictures: [IOSurface] = []
    }
    let shown = Shown()
    weak var flow: FlowPlacement?
    weak var stage: Stage?
    private(set) var isHeld = false
    private var stops: [FlowPlacement.Stop] = [], marks: [CALayer] = [], knob = CALayer(), knobAt = 0.0, pointer: Double?, near = 0.0, isOld = true
    static let width = 22.0
    private static let foot = 14.0

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        knob.cornerRadius = 4; knob.zPosition = 1
        layer!.addSublayer(knob)
        setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(String(localized: "Place in the book"))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func setFrameSize(_ size: NSSize) { if size != frame.size { isOld = true; stage?.wake() }; super.setFrameSize(size) }
    override func viewDidChangeEffectiveAppearance() { isOld = true; stage?.wake() }

    static func height(_ window: CGSize) -> Double { min(window.height * 0.62, 600).rounded() }
    private func y(_ place: Double) -> Double { Self.foot + place * (bounds.height - 2 * Self.foot) / Double(max(stops.count - 1, 1)) }
    private func place(_ y: Double) -> Double { clamp((y - Self.foot) / (bounds.height - 2 * Self.foot), 0, 1) * Double(max(stops.count - 1, 0)) }

    /// One frame; true while something of it still moves.
    func step(_ dt: Double, _ all: [FlowPlacement.Stop], place now: Double, isHere: Bool, small: SmallPages?) -> Bool {
        if shown.isHere != (isHere && all.count > 2) { shown.isHere = isHere && all.count > 2 }
        guard window != nil, bounds.height > 0, shown.isHere else { return false }
        if all != stops || isOld { build(all) }
        let to = isHeld ? pointer.map(place) ?? now : now, isFar = abs(to - knobAt) > 0.002
        knobAt = isFar ? knobAt + (to - knobAt) * approach(isHeld ? 0.02 : 0.05, dt) : to
        let goal = pointer == nil ? 0.0 : 1, grows = abs(goal - near) > 0.004
        near = grows ? near + (goal - near) * approach(0.06, dt) : goal
        CATransaction.begin(); CATransaction.setDisableActions(true)
        knob.frame = CGRect(x: 4, y: y(knobAt) - 4, width: Self.width - 8, height: 8)
        if near > 0 || grows, let at = pointer ?? lastPointer {
            for (i, mark) in marks.enumerated() { let d = (y(Double(i)) - at) / 20; mark.transform = CATransform3DMakeScale(1 + 0.75 * near * exp(-d * d), 1, 1) }
        }
        CATransaction.commit()
        if let pointer, let stop = stops.indices.contains(Int(place(pointer).rounded())) ? stops[Int(place(pointer).rounded())] : nil {
            small?.want(stage?.year ?? YearBook(cover: Cover(year: 0, months: [])), around: stop.spread?.number ?? 0)
            let pictures = stop.spread.map { $0.month == nil ? [small?.cover] : [small?.picture($0.left?.id), small?.picture($0.right?.id)] }?.compactMap { $0 } ?? []
            if shown.stop != stop { shown.stop = stop }
            if !shown.pictures.elementsEqual(pictures, by: ===) { shown.pictures = pictures }
            if shown.y != pointer { shown.y = pointer }
        } else if shown.stop != nil { shown.stop = nil }
        let name = Self.name(all[min(Int(now.rounded()), all.count - 1)])
        if accessibilityValue() as? String != name { setAccessibilityValue(name) }
        return isFar || grows
    }
    private var lastPointer: Double?

    static func name(_ stop: FlowPlacement.Stop) -> String {
        if stop.month == nil { return stop.name }
        return stop.name + ", " + (stop.spread.map { String(localized: "Pages \($0.leftNumber) and \($0.rightNumber)") } ?? String(localized: "\(stop.photos) photos"))
    }

    private func build(_ all: [FlowPlacement.Stop]) {
        stops = all; isOld = false
        marks.forEach { $0.removeFromSuperlayer() }
        // Too many spreads for the room: only the months are left.
        let isTight = (bounds.height - 2 * Self.foot) / Double(max(all.count - 1, 1)) < 3.5
        effectiveAppearance.performAsCurrentDrawingAppearance {
            knob.backgroundColor = NSColor.controlAccentColor.cgColor
            marks = all.enumerated().map { i, stop in
                let mark = CALayer(), isFirst = i == 0 || all[i - 1].month != stop.month, w = isFirst ? 10.0 : 6
                mark.delegate = StageView.Quiet.shared
                mark.backgroundColor = NSColor.labelColor.withAlphaComponent(isFirst ? 0.8 : 0.32).cgColor
                mark.cornerRadius = 0.75; mark.anchorPoint = CGPoint(x: 1, y: 0.5)
                mark.bounds = CGRect(x: 0, y: 0, width: w, height: isFirst ? 2 : 1.5); mark.position = CGPoint(x: 11 + w / 2, y: y(Double(i)))
                mark.isHidden = isTight && !isFirst
                layer!.addSublayer(mark)
                return mark
            }
        }
    }

    // MARK: Hands

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    private func y(_ event: NSEvent) -> Double { convert(event.locationInWindow, from: nil).y }
    // A check's window ignores the mouse, but macOS still reports where the pointer is.
    override func mouseMoved(with event: NSEvent) { if window?.ignoresMouseEvents != true { point(to: y(event)) } }
    override func mouseExited(with event: NSEvent) { if window?.ignoresMouseEvents != true, !isHeld { point(to: nil) } }
    func point(to y: Double?) { pointer = y; if let y { lastPointer = y }; stage?.wake() }

    override func mouseDown(with event: NSEvent) { hold(at: y(event)) }
    override func mouseDragged(with event: NSEvent) { pull(to: y(event)) }
    override func mouseUp(with event: NSEvent) { letGo(isOver: bounds.contains(convert(event.locationInWindow, from: nil))) }
    func hold(at y: Double) { isHeld = true; stage?.isHeld = true; pull(to: y) }
    func pull(to y: Double) { point(to: y); if let stage { flow?.travel(to: place(y), stage: stage) } }
    func letGo(isOver: Bool) { isHeld = false; stage?.isHeld = false; if !isOver { point(to: nil) }; stage?.wake() }

    override func accessibilityPerformIncrement() -> Bool { stage?.step(1); return true }
    override func accessibilityPerformDecrement() -> Bool { stage?.step(-1); return true }
}

struct FlowRail: View {
    let rail: RailMapView
    /// What stands between the preview and the window's edge: the scrubber, and the side bar when it is there.
    private var beside: Double {
        guard let tools = rail.stage?.tools as? Tools, tools.hasRail else { return 42 }
        return Rail.trailing(.flow) + Rail.width + (tools.open == nil ? 0 : Rail.content) + 8
    }

    var body: some View {
        GeometryReader { window in
            let height = RailMapView.height(window.size), tall = rail.stage?.model.year.tall ?? 1, high = 40 + RailPeek.high(tall), top = (window.size.height - height) / 2
            // Like the side bar beside it, it waits while the print panel hangs over it.
            let isPrinting = rail.stage?.desk.panel != nil
            if rail.shown.isHere {
                Color.clear.frame(width: RailMapView.width, height: height).glassEffect(.regular, in: .capsule)
                    .overlay { Surface(rail: rail) }
                    .padding(.trailing, 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .opacity(isPrinting ? 0 : 1).allowsHitTesting(!isPrinting).animation(.easeInOut(duration: 0.18), value: isPrinting)
                    .transition(.opacity)
                if let stop = rail.shown.stop, !isPrinting {
                    RailPeek(stop: stop, pictures: rail.shown.pictures, tall: tall)
                        .frame(height: high).padding(.trailing, beside)
                        .offset(y: clamp(top + rail.shown.y - high / 2, 60, window.size.height - high - 70)).frame(maxWidth: .infinity, alignment: .trailing)
                        .transition(rail.stage?.reduceMotion == true ? .opacity : .opacity.combined(with: .scale(scale: 0.92, anchor: .trailing))).allowsHitTesting(false)
                }
            }
        }
        .animation(.smooth(duration: 0.25), value: rail.shown.isHere)
        .animation(.smooth(duration: 0.18), value: rail.shown.stop == nil)
    }
    private struct Surface: NSViewRepresentable {
        let rail: RailMapView
        func makeNSView(context: Context) -> RailMapView { rail }
        func updateNSView(_ view: RailMapView, context: Context) {}
    }
}

/// The spread under the pointer in small, with its month, trip and pages.
private struct RailPeek: View {
    let stop: FlowPlacement.Stop, pictures: [IOSurface], tall: Double
    /// A page in here.
    static func high(_ tall: Double) -> Double { min(130 * tall, 150) }

    var body: some View {
        let high = Self.high(tall), side = high / tall
        VStack(spacing: 0) {
            if let spread = stop.spread { SpreadPicture(pictures: pictures, isCover: spread.month == nil).frame(width: spread.month == nil ? side : 2 * side, height: high).clipShape(.rect(cornerRadius: 11)) }
            HStack(spacing: 6) {
                Text(stop.name).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
                if let trip = stop.spread?.trip { Text(trip.components(separatedBy: " · ")[0]).foregroundStyle(.secondary).lineLimit(1) }
                if stop.month != nil {
                    Spacer(minLength: 8)
                    Text(stop.spread.map { "\($0.leftNumber)–\($0.rightNumber)" } ?? String(localized: "\(stop.photos) photos")).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .font(.ui(size: 12, weight: .medium)).padding(.horizontal, 7).frame(width: stop.month == nil ? side : stop.spread == nil ? 180 : 2 * side, height: 26)
        }
        .padding(7).glassEffect(.regular, in: .rect(cornerRadius: 18)).fixedSize()
        .accessibilityHidden(true)
    }
}

private struct SpreadPicture: NSViewRepresentable {
    let pictures: [IOSurface], isCover: Bool

    func makeNSView(context: Context) -> SpreadMapView { SpreadMapView() }
    func updateNSView(_ view: SpreadMapView, context: Context) { view.show(pictures, isCover: isCover) }

    final class SpreadMapView: NSView {
        private let left = CALayer(), right = CALayer()
        override var isFlipped: Bool { true }
        init() {
            super.init(frame: .zero)
            wantsLayer = true
            for page in [left, right] { page.delegate = StageView.Quiet.shared; page.backgroundColor = CGColor(gray: 1, alpha: 1); page.minificationFilter = .trilinear; layer!.addSublayer(page) }
        }
        required init?(coder: NSCoder) { fatalError() }
        func show(_ pictures: [IOSurface], isCover: Bool) {
            left.contents = pictures.first; right.contents = pictures.count > 1 ? pictures[1] : nil
            // The cover's picture is the whole sheet; its front is on the right.
            left.contentsRect = isCover ? CGRect(x: 0.53, y: 0, width: 0.47, height: 1) : CGRect(x: 0, y: 0, width: 1, height: 1)
            right.isHidden = isCover
            needsLayout = true
        }
        override func layout() {
            super.layout()
            let w = right.isHidden ? bounds.width : bounds.width / 2
            left.frame = CGRect(x: 0, y: 0, width: w, height: bounds.height); right.frame = CGRect(x: w, y: 0, width: w, height: bounds.height)
        }
    }
}
