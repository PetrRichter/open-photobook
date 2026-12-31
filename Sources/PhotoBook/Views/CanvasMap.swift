import AppKit
import BookCore
import SwiftUI

/// The whole wall in miniature, bottom right, once the camera is closer. It is drawn anew only when the wall changes; while the camera
/// flies one frame of one layer moves.
final class MapView: NSView {
    private let frameLayer = CALayer(), picture = CALayer()
    private var drawn: (wall: YearBook, loose: [Int: [Photo]], size: CGSize)?, isUnfinished = false, waited = 0.0
    /// The middle colour of each photo.
    private var colours: [String: CGColor] = [:]
    /// Where the wall lies in the view.
    private var scale = 1.0, origin = CGPoint.zero
    private weak var stage: Stage?
    private weak var canvas: CanvasPlacement?
    private var grip: CGSize?

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer!.masksToBounds = true
        for new in [picture, frameLayer] { new.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "hidden": NSNull()]; layer!.addSublayer(new) }
        frameLayer.borderWidth = 1.75; frameLayer.cornerRadius = 4
        setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel(String(localized: "Map of the book"))
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ canvas: CanvasPlacement, _ stage: Stage, _ dt: Double) {
        self.stage = stage; self.canvas = canvas
        guard !stage.isHome, bounds.width > 1, let wall = canvas.wall, let flat = canvas.flat else { return }
        waited += dt
        if drawn.map({ $0.size != bounds.size || $0.wall != wall.year || $0.loose != wall.loose }) ?? true || isUnfinished && waited > 0.5 {
            drawn = (wall.year, wall.loose, bounds.size); waited = 0
            draw(flat.scene, wall.content, stage)
        }
        let seen = stage.camera.visible(stage.size)
        let r = CGRect(x: origin.x + seen.minX * scale, y: origin.y + seen.minY * scale, width: seen.width * scale, height: seen.height * scale)
        frameLayer.frame = r.insetBy(dx: min((r.width - 9) / 2, 0), dy: min((r.height - 7) / 2, 0)).intersection(bounds.insetBy(dx: 1, dy: 1))
    }

    private func draw(_ scene: StageScene, _ content: CGRect, _ stage: Stage) {
        let pixels = window?.backingScaleFactor ?? 2, w = Int(bounds.width * pixels), h = Int(bounds.height * pixels)
        scale = min((bounds.width - 6) / content.width, (bounds.height - 6) / content.height)  // clear of the round corners
        origin = CGPoint(x: (bounds.width - content.width * scale) / 2, y: (bounds.height - content.height * scale) / 2)
        isUnfinished = false
        picture.contents = drawnSurface(w, h, opaque: false) { context in
            context.translateBy(x: 0, y: Double(h)); context.scaleBy(x: pixels, y: -pixels)
            context.translateBy(x: origin.x, y: origin.y); context.scaleBy(x: scale, y: scale)
            for page in scene.pages { context.setFillColor(.ink(page.paper)); context.fill(page.place.rect) }
            for photo in scene.photos { context.setFillColor(colour(of: photo.photo.id, stage)); context.fill(photo.place.rect) }
        }
        picture.frame = bounds
        effectiveAppearance.performAsCurrentDrawingAppearance { frameLayer.borderColor = NSColor.controlAccentColor.cgColor; frameLayer.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor }
    }
    override func viewDidChangeEffectiveAppearance() { drawn = nil; stage?.wake() }

    private func colour(of id: String, _ stage: Stage) -> CGColor {
        if let known = colours[id] { return known }
        guard let surface = stage.pictures.best(id, 0)?.surface else { isUnfinished = true; return CGColor(gray: 0.6, alpha: 0.5) }
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        var sum = [0, 0, 0]
        for y in 0..<6 { for x in 0..<6 {
            let p = surface.baseAddress.advanced(by: surface.height * (2 * y + 1) / 12 * surface.bytesPerRow + surface.width * (2 * x + 1) / 12 * 4).assumingMemoryBound(to: UInt8.self)
            for i in 0..<3 { sum[i] += Int(p[2 - i]) }
        } }
        let new = CGColor(colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!, components: sum.map { Double($0) / 36 / 255 } + [1])!
        colours[id] = new
        return new
    }

    /// Where a point of the wall lies in the map.
    func windowPoint(_ p: CGPoint) -> CGPoint { CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale) }

    // MARK: Travelling

    override func mouseDown(with event: NSEvent) {
        guard let stage else { return }
        let p = place(event), seen = stage.camera.visible(stage.size)
        stage.stop(); stage.isHeld = true
        grip = seen.contains(p) ? CGSize(width: p.x - stage.camera.x, height: p.y - stage.camera.y) : .zero
        travel(to: p)
    }
    override func mouseDragged(with event: NSEvent) { travel(to: place(event)) }
    override func mouseUp(with event: NSEvent) { grip = nil; stage?.isHeld = false; stage?.wake() }

    private func place(_ event: NSEvent) -> CGPoint { let p = convert(event.locationInWindow, from: nil); return CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale) }
    private func travel(to p: CGPoint) {
        guard let grip, let content = canvas?.wall?.content else { return }
        canvas?.goal = CGPoint(x: clamp(p.x - grip.width, content.minX, content.maxX), y: clamp(p.y - grip.height, content.minY, content.maxY))
        stage?.wake()
    }
}

extension CanvasPlacement {
    /// The map has the shape of the window, so the wall fits in and the glass never changes its size.
    static func mapSize(_ window: CGSize) -> CGSize {
        let width = window.width < 1180 ? 150.0 : 188
        return CGSize(width: width, height: (width * clamp(max(window.height - 176, 100) / max(window.width - 88, 100), 0.35, 0.9)).rounded())
    }

    /// In a small window the views come first. `size` is the window without the open side bar; `hasRest`: a button for the rest of the tray stands beside the views.
    static func showsMap(_ size: CGSize, hasRest: Bool) -> Bool {
        let views: Double = ViewSwitch.reach(size.width) + (hasRest ? ui(85) : 0), map: Double = mapSize(size).width + 38
        return Double(size.width) / 2 > views + map
    }

    /// The camera follows the hand on the map, a little softly.
    func travel(_ dt: Double, _ stage: Stage) -> Bool {
        guard let goal else { return false }
        if stage.isFlying { self.goal = nil; return false }
        let e = approach(0.07, dt), dx = goal.x - stage.camera.x, dy = goal.y - stage.camera.y
        stage.camera.x += dx * e; stage.camera.y += dy * e
        if hypot(dx, dy) * stage.camera.zoom < 0.5 { self.goal = nil }
        return true
    }

    func overlay(stage: Stage) -> AnyView { AnyView(Minimap(stage: stage, map: map)) }
}

private struct Minimap: View {
    let stage: Stage, map: MapView

    var body: some View {
        GeometryReader { window in
            let free = CGSize(width: window.size.width - stage.inset, height: window.size.height), size = CanvasPlacement.mapSize(free)
            let rest = (stage.placement(for: .canvas) as? CanvasPlacement)?.waiting(on: stage) ?? 0
            if !stage.isHome, CanvasPlacement.showsMap(free, hasRest: rest > 0) {
                Surface(map: map).frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: 9)).padding(9)
                    .glassEffect(.regular, in: .rect(cornerRadius: 22))
                    .padding([.top, .horizontal], 16).padding(.bottom, 20).padding(.trailing, stage.inset).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.3), value: stage.isHome)
        .animation(stage.barSpring, value: stage.inset)
    }
    private struct Surface: NSViewRepresentable {
        let map: MapView
        func makeNSView(context: Context) -> MapView { map }
        func updateNSView(_ view: MapView, context: Context) {}
    }
}
