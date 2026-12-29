import AppKit
import BookCore
import SwiftUI

/// Draws the scene with one flat list of layers and moves them. The camera is the transform of one layer above them all, so flying
/// over the year changes a single value per frame. What moves by itself (an edit, another view) is a spring that pulls the distance
/// between the shown and the wanted place to zero; what follows a hand (camera, morph) goes straight to its place.
@MainActor final class StageView: NSView {
    enum Moving { case none, quickly, arriving, gliding, makingRoom }

    weak var stage: Stage?
    private(set) var pointer: CGPoint?
    let pictures: Pictures, painter = PagePainter()
    private let surface = Surface(), world = CALayer(), selection = CALayer(), landing = CALayer(), veil = CALayer(), edge = CAGradientLayer()
    private var glow: Glow!
    private var link: CADisplayLink?, lastFrame = 0.0
    private var turners: [PageTurner] = []
    private let papers = Papers()
    /// Lies over everything while there is no book to show.
    private var scatter: Scatter?
    /// Runs while a book opens.
    private(set) var wave: Wave?
    /// Hears every click, key and scroll meanwhile.
    private var hands: Any?
    /// A photo or page is on its way, or a picture fades in.
    private(set) var movesThings = false
    /// Counts pictures and texts that have come in.
    private(set) var arrivals = 0
    /// Seconds each frame took on the main thread, kept while a check asks for them.
    var frameTimes: [Double]?

    /// Where something is: middle x and y, width, height, turn, opacity, corner, lift, crop x, y and zoom, the three marks, a page's shadow, paper around a photo (for a note: what a millimetre is).
    private typealias Values = SIMD16<Double>
    @MainActor private class Body {
        var goal = Values(), away = Values(), speed = Values(), shown = Values()
        var spring = 0, wait = 0.0, depth = 0.0, goalDepth = 0.0
        var isMoving = false, isLeaving = false, isNew = true, isVisible = false, isInWindow = false
        /// The layers lie where they belong; while only the camera moves there is nothing to do for them.
        var isPlaced = false
        var layers: [CALayer] { [] }
        var rect: CGRect { CGRect(x: shown[0] - shown[2] / 2, y: shown[1] - shown[3] / 2, width: shown[2], height: shown[3]) }
    }
    private final class PhotoBody: Body {
        var spot: PhotoSpot
        let layer = CALayer(), shadow = CALayer()
        var picture: Pictures.Picture?, size = -1
        var marks: Marks?
        /// How much of the fade is left when the first picture arrives late, or before the first wave of colour has reached it.
        var arriving = 0.0
        /// The grey paper under it until then.
        var tile: CALayer?
        /// The paper around it, while it lies over other photos.
        var edge: CALayer?
        /// It comes out of the intro: the grey picture it was there, and the moment of the wave at which it gets its colour.
        var before: (picture: CGImage, colours: Double)?
        init(_ spot: PhotoSpot) { self.spot = spot }
        override var layers: [CALayer] { [shadow, layer] + [tile, edge].compactMap { $0 } }
    }
    private final class PageBody: Body {
        var spot: PageSpot
        let shadow = CALayer(), paper = CALayer(), words = CALayer(), fold = CALayer()
        var text: (PagePainter.Text, area: Slot)?, isDrawn = false, scale = 0.0
        /// The part of the page the picture shown now was drawn for: until the next one is there, the old words keep their place.
        var drawnArea: Slot?
        init(_ spot: PageSpot) { self.spot = spot; super.init(); read() }
        func read() {
            text = PagePainter.texts(of: spot).map { ($0.text, $0.area) }
            isDrawn = false; isPlaced = false
        }
        override var layers: [CALayer] { [shadow, paper, words, fold] }
    }
    /// It lies on its page like a photo, so it can be moved and turned without being drawn again. Its rectangle is the paper around the words.
    private final class NoteBody: Body {
        let id: UUID
        let layer = CALayer(), shadow = CALayer()
        var note: Note.Drawn
        var text: (PagePainter.Text, area: Slot), isDrawn = false, scale = 0.0
        /// The note the picture shows, and the last one that was asked for.
        var drawn: (note: Note.Drawn, area: Slot)?, asked: (text: PagePainter.Text, note: Note.Drawn, area: Slot)?
        init(_ id: UUID, _ note: Note.Drawn) { self.id = id; self.note = note; let new = PagePainter.text(of: note); text = (new.text, new.area) }
        /// Words that need another line, or a wider note, do not glide: `goal` is where it belongs at once then.
        func take(_ new: Note.Drawn, _ goal: Values) {
            if new == note { return }
            if new.slot.width != note.slot.width || new.slot.height != note.slot.height { for i in 0..<5 { self.goal[i] = goal[i] } }
            note = new; isPlaced = false
            let text = PagePainter.text(of: new)
            if text.text != self.text.0 { self.text = (text.text, text.area); isDrawn = false }
        }
        override var layers: [CALayer] { [shadow, layer] }
    }
    private struct NoteSpot: Identifiable {
        let note: Note.Drawn, unit: Double, place: Place
        var id: UUID { note.id }
        /// Fold and shadow of the page do not touch it, but it lies over the page's words, the last one on top.
        init(_ note: Note.Drawn, on page: PageSpot, order: Int) {
            self.note = note
            unit = page.place.rect.width / page.width
            var place = page.place
            let box = note.box
            place.rect = CGRect(x: page.place.rect.minX + box.x * unit, y: page.place.rect.minY + box.y * unit, width: box.width * unit, height: box.height * unit)
            place.turn = note.turn; place.lift = 0; place.corner = 0; place.depth += Double(order) * 0.0005
            self.place = place
        }
    }
    private final class LabelBody: Body {
        var spot: LabelSpot
        let layer = CALayer()
        var text: PagePainter.Text?, width = 0.0, scale = 0.0, isDrawn = false
        init(_ spot: LabelSpot) { self.spot = spot }
        override var layers: [CALayer] { [layer] }
    }
    private final class LensBody: Body {
        let spot: LensSpot, layer = CALayer()
        init(_ spot: LensSpot) { self.spot = spot; layer.contents = PagePainter.lens }
        override var layers: [CALayer] { [layer] }
    }
    private var lenses: [LensBody] = [], shownLenses: [LensSpot] = []
    private var photos: [PhotoBody] = [], pages: [PageBody] = [], notes: [NoteBody] = [], labels: [LabelBody] = [], leaving: [Body] = []
    private var shownPhotos: [PhotoSpot] = [], shownPages: [PageSpot] = [], shownHeld: UUID?, shownLabels: [LabelSpot] = []
    private var picturesChanged = false, textChanged = false, sinceWish = 0, lastCamera: Camera?, lastSize = CGSize.zero, isRebased = false
    /// Springs: (stiffness, damping), by `Body.spring`.
    static let springs = [(13.0, 0.86), (12.0, 0.84), (9.0, 0.92), (26.0, 0.9), (12.0, 0.9)]
    private var pins: [(pin: Pin, host: PinHost, isSmall: Bool)] = []
    /// Measuring a SwiftUI view for every frame is too slow, so it is only done when its size may have changed.
    private final class PinHost: NSHostingView<AnyView> {
        private var known: CGSize?
        var isTouchable = true
        /// How wide it is with its words, which differ in every language.
        var wide = 0.0
        override func hitTest(_ point: NSPoint) -> NSView? { isTouchable ? super.hitTest(point) : nil }
        var size: CGSize { if let known { return known }; let new = fittingSize; known = new; return new }
        func show(_ view: AnyView) { rootView = view; known = nil }
        override func invalidateIntrinsicContentSize() { super.invalidateIntrinsicContentSize(); known = nil }
    }

    init(pictures: Pictures) {
        self.pictures = pictures
        super.init(frame: .zero)
        surface.wantsLayer = true
        surface.autoresizingMask = [.width, .height]
        addSubview(surface)
        let root = surface.layer!
        for layer in [root, papers.layer, world, selection, landing, veil, edge] { layer.delegate = Quiet.shared }
        root.isGeometryFlipped = true
        root.masksToBounds = true
        world.anchorPoint = .zero
        papers.layer.zPosition = -2
        root.addSublayer(papers.layer); root.addSublayer(world)
        for layer in [selection, landing] { layer.isHidden = true; layer.zPosition = 990; world.addSublayer(layer) }
        veil.opacity = 0; veil.zPosition = 18; world.addSublayer(veil)
        edge.locations = [0, 0.6, 1]; edge.opacity = 0; edge.zPosition = 45; world.addSublayer(edge)
        glow = Glow(in: world, pictures.library) { [weak self] in self?.wake() }
        pictures.arrived = { [weak self] _ in self?.picturesChanged = true; self?.arrivals += 1; self?.wake() }
        painter.arrived = { [weak self] in self?.textChanged = true; self?.arrivals += 1; self?.wake() }
        paint()
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(String(localized: "Photo book"))
    }
    required init?(coder: NSCoder) { fatalError() }

    /// The turner's layer shares the root with the stage's own: below them at a negative `zPosition`, above them at a positive one.
    func add(_ turner: PageTurner) {
        guard !turners.contains(where: { $0 === turner }) else { return }
        turners.append(turner)
        if let layer = turner.layer { layer.delegate = Quiet.shared; surface.layer!.addSublayer(layer) }
    }

    /// Holds the layers. Controls that stick to something lie above it.
    private final class Surface: NSView {
        override func makeBackingLayer() -> CALayer { CALayer() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var isFlipped: Bool { true }
    }
    /// Layers never animate by themselves.
    final class Quiet: NSObject, CALayerDelegate {
        static let shared = Quiet()
        func action(for layer: CALayer, forKey event: String) -> CAAction? { NSNull() }
    }

    #if CHECKS
    /// Where a control that sticks to something is in the window, while it can be seen.
    func frame(ofPin id: String) -> CGRect? { pins.first { $0.pin.id == id && !$0.host.isHidden }?.host.frame }
    /// Photos that are still grey paper, and those that are not.
    var standing: (Int, Int) { let seen = photos.filter(\.isVisible), grey = seen.filter { $0.tile != nil }.count; return (grey, seen.count - grey) }
    /// Photos on their way out of the intro, and how much wider than at home they are shown.
    var comingOver: [Double] { photos.filter { $0.before != nil }.map { $0.shown[2] / $0.goal[2] } }
    var hasPapers: Bool { !papers.middles.isEmpty }
    var hasScatter: Bool { scatter?.pictures.isEmpty == false }
    /// For a picture of only the controls.
    var isEmptied: Bool { get { surface.isHidden } set { surface.isHidden = newValue } }
    /// The stage as the screen shows it, drawn by Core Animation itself into a texture. For that the layers leave the window for a moment.
    func picture() -> CGImage? {
        let scale = window?.backingScaleFactor ?? 2, w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        format.usage = [.renderTarget, .shaderRead]; format.storageMode = .shared
        guard let device = MTLCreateSystemDefaultDevice(), let texture = device.makeTexture(descriptor: format), let queue = device.makeCommandQueue() else { return nil }
        let space = CGColorSpace(name: CGColorSpace.displayP3)!, outer = CALayer(), root = CALayer()
        outer.frame = CGRect(x: 0, y: 0, width: w, height: h)
        root.anchorPoint = .zero; root.bounds = CGRect(origin: .zero, size: bounds.size)
        // The renderer counts from the bottom, the stage from the top.
        root.position = CGPoint(x: 0, y: h); root.setAffineTransform(CGAffineTransform(scaleX: scale, y: -scale))
        root.isGeometryFlipped = true
        root.backgroundColor = surface.layer!.backgroundColor
        outer.addSublayer(root)
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: space, kCARendererMetalCommandQueue: queue])
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let layers = [papers.layer] + turners.compactMap(\.layer) + [world] + (scatter.map { [$0.layer] } ?? [])
        layers.forEach(root.addSublayer)
        renderer.layer = outer; renderer.bounds = outer.frame
        CATransaction.commit(); CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil); renderer.addUpdate(renderer.bounds); renderer.render(); renderer.endFrame()
        // The renderer's work is in the queue; an empty buffer behind it tells when it is done.
        let last = queue.makeCommandBuffer(); last?.commit(); last?.waitUntilCompleted()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        renderer.layer = nil; layers.forEach(surface.layer!.addSublayer)
        CATransaction.commit(); CATransaction.flush()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return bytes.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage() }
    }
    #endif

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func viewDidMoveToWindow() {
        link?.invalidate(); link = nil
        guard let window else { return }
        link = displayLink(target: self, selector: #selector(frame(_:)))
        link!.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link!.add(to: .main, forMode: .common)
        window.acceptsMouseMovedEvents = true
        window.makeFirstResponder(self)
        wake()
    }
    override func setFrameSize(_ size: NSSize) {
        let old = frame.size
        super.setFrameSize(size)
        if old != size { stage?.resized(); if isOpening { layPapers() } }
    }
    override func viewDidChangeBackingProperties() { textAgain() }
    override func viewDidChangeEffectiveAppearance() { paint(); textAgain() }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    private var accent = CGColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)
    static func ground(_ isDark: Bool) -> CGColor { isDark ? CGColor(srgbRed: 0.098, green: 0.098, blue: 0.106, alpha: 1) : CGColor(srgbRed: 0.945, green: 0.949, blue: 0.961, alpha: 1) }
    private func paint() {
        surface.layer!.backgroundColor = Self.ground(isDark)
        veil.backgroundColor = surface.layer!.backgroundColor
        edge.colors = [1, 0.9, 0].map { surface.layer!.backgroundColor!.copy(alpha: $0)! }
        effectiveAppearance.performAsCurrentDrawingAppearance { accent = NSColor.controlAccentColor.cgColor }
    }
    private func textAgain() {
        for body in labels { body.text = nil }
        for body in pages { body.isDrawn = false; body.isPlaced = false }
        for body in notes { body.isDrawn = false; body.isPlaced = false }
        for body in photos { body.isPlaced = false }
        textChanged = true; lastCamera = nil
        wake()
    }

    var isResting: Bool { link?.isPaused ?? true }
    func wake() { if let link, link.isPaused || lastFrame == 0 { link.isPaused = false; lastFrame = 0 } }

    /// Everything on the stage changes without moving, for people who asked macOS for less motion.
    func fade() {
        let fade = CATransition()
        fade.duration = 0.3
        surface.layer!.add(fade, forKey: "fade")
    }

    // MARK: The opening

    var isOpening: Bool { wave != nil }

    /// The grey photos of the intro, over whatever the stage shows.
    func strew() {
        guard scatter == nil else { return }
        let new = Scatter()
        scatter = new
        new.layer.delegate = Quiet.shared; new.layer.zPosition = 1000; new.layer.masksToBounds = true
        fade(); surface.layer!.addSublayer(new.layer)
        new.lay { [weak self] in self?.wake() }
        wake()
    }
    /// Takes them away again; `open` first puts photos of the book in their places.
    func gather() {
        guard let old = scatter else { return }
        scatter = nil
        fade(); old.layer.removeFromSuperlayer()
        wake()
    }
    private func stepScatter(_ dt: Double) -> Bool {
        guard let scatter, let stage else { return false }
        var pointer = CGPoint.zero
        if let window, window.isKeyWindow, !window.ignoresMouseEvents {
            let p = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if bounds.contains(p) { pointer = CGPoint(x: p.x / bounds.width - 0.5, y: p.y / bounds.height - 0.5) }
        }
        return scatter.step(dt, in: bounds.size, pointer: pointer, isDark: isDark, isStill: stage.reduceMotion)
    }
    /// The grey photos of the intro go on as photos of the book: they get their colour where they lie, then fly to their places.
    private func handOver() {
        guard let scatter, let stage, !scatter.pictures.isEmpty else { return }
        let places = scatter.places(in: bounds.size, isStill: false), near = stage.camera.visible(bounds.size)
        let bodies = photos.filter { $0.goal[5] > 0.9 && $0.rect.intersects(near) }, middle = CGPoint(x: bounds.width * 0.74, y: bounds.midY)
        for (tile, i) in Scatter.partners(for: bodies.map(\.spot.photo.aspect)) {
            let body = bodies[i], place = places[tile], at = stage.camera.toSpace(place.rect.middle, bounds.size), k = 1 / stage.camera.zoom
            let far = min(hypot(place.rect.midX - middle.x, place.rect.midY - middle.y) / (bounds.width * 0.4), 1)
            var from = body.goal
            from[0] = at.x; from[1] = at.y; from[2] = place.rect.width * k; from[3] = place.rect.height * k
            from[4] = place.turn; from[5] = place.opacity; from[6] = place.corner * k; from[7] = place.lift
            body.away = from - body.goal; body.speed = .zero; body.shown = from; body.spring = 2; body.isMoving = true
            body.wait = Wave.hold + 0.2 * far; body.depth = 80 + Double(tile) / 10
            body.before = (scatter.pictures[tile], 0.25 * far)
        }
    }

    /// Every photo stands as grey paper, and the wave of colour starts.
    func open() {
        defer { gather() }
        guard let stage, !stage.reduceMotion else { return }
        handOver()
        for body in photos where body.isVisible { stand(body) }
        let window = CGRect(origin: .zero, size: bounds.size)
        layPapers()
        wave = Wave(hold: scatter == nil ? Wave.hold : 0.5, from: window.middle, to: stage.scene.photos.map { stage.camera.toScreen($0.place.rect, window.size).middle }.filter(window.contains) + papers.middles)
        // Whoever does something does not want to watch.
        if hands == nil { hands = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel, .magnify]) { [weak self] event in self?.finishOpening(); return event } }
        wake()
    }
    func finishOpening() {
        guard let isOver = wave?.isOver else { return }
        wave = nil
        if let hands { NSEvent.removeMonitor(hands) }
        hands = nil
        for body in photos where body.picture != nil && body.tile != nil { body.arriving = 0; drop(body) }
        for body in photos where body.before != nil {
            body.before = nil
            if isOver { continue }
            body.away = .zero; body.speed = .zero; body.wait = 0; body.isMoving = false; body.depth = body.goalDepth; body.isPlaced = false; sceneChanged = true
        }
        papers.clear()
        wake()
        stage?.intro.pointOut()
    }
    private func layPapers() {
        guard let stage else { return }
        func shown(_ place: Place) -> CGRect { stage.camera.toScreen(place.rect, bounds.size) }
        let names = stage.scene.labels.map { let r = shown($0.place); return CGRect(x: r.minX, y: r.minY, width: width(of: $0) * stage.camera.zoom, height: r.height * 1.2) }
        papers.lay(Papers.places(in: bounds.size, around: stage.scene.photos.map { shown($0.place) } + stage.scene.pages.map { shown($0.place) }, names: names), isDark)
    }
    private func stand(_ body: PhotoBody) {
        body.arriving = 1; body.isPlaced = false
        guard body.tile == nil else { return }
        let tile = CALayer()
        tile.delegate = Quiet.shared
        // On a page the paper shows through, whatever its colour.
        tile.backgroundColor = body.spot.home.isLoose ? Papers.grey(isDark) : CGColor(gray: 0.5, alpha: 0.18)
        if let grey = body.before?.picture { tile.contents = grey; tile.contentsGravity = .resizeAspectFill; tile.masksToBounds = true }
        body.tile = tile; world.addSublayer(tile)
    }
    private func drop(_ body: PhotoBody) { body.tile?.removeFromSuperlayer(); body.tile = nil; body.isPlaced = false }

    // MARK: Taking over a scene

    private static func values(_ place: Place, _ crop: Crop = Crop(), _ mark: Mark = Mark(), edge: Double = 0) -> Values {
        var v = Values()
        v[0] = place.rect.midX; v[1] = place.rect.midY; v[2] = place.rect.width; v[3] = place.rect.height
        v[4] = place.turn; v[5] = place.opacity; v[6] = place.corner; v[7] = place.lift
        v[8] = crop.x; v[9] = crop.y; v[10] = crop.zoom
        v[11] = mark.book; v[12] = mark.ring; v[13] = mark.badge; v[14] = 1; v[15] = edge
        return v
    }

    /// The camera jumps: everything is put where it looks the same as before.
    func rebase(from old: Camera, to new: Camera, _ size: CGSize) {
        let k = old.zoom / new.zoom
        lastShown = new; isRebased = true
        func moved(_ v: Values) -> Values {
            var v = v
            v[0] = (v[0] - old.x) * k + new.x; v[1] = (v[1] - old.y) * k + new.y
            v[2] *= k; v[3] *= k; v[6] *= k; v[15] *= k
            return v
        }
        for body in photos as [Body] + pages + notes + labels + lenses + leaving {
            body.goal = moved(body.goal); body.shown = moved(body.shown); body.isPlaced = false
            for i in [0, 1, 2, 3, 6, 15] { body.away[i] *= k; body.speed[i] *= k }
        }
    }

    func show(_ scene: StageScene, moving: Moving) {
        let isStill = moving == .none || stage?.reduceMotion == true
        if isStill, moving != .none { fade() }
        var changed: [Body] = []
        // What belongs to the window comes along with the camera, whatever else it does.
        if let now = stage?.camera {
            let dx = now.x - (lastShown?.x ?? now.x), dy = now.y - (lastShown?.y ?? now.y)
            func along(_ body: Body) { body.goal[0] += dx; body.goal[1] += dy; body.isPlaced = false }
            if dx != 0 || dy != 0 { for body in pages where body.isInWindow { along(body) }; for body in notes where body.isInWindow { along(body) }; for body in photos where body.isInWindow { along(body) }; for body in labels where body.isInWindow { along(body) } }
            lastShown = now
        }
        func aim(_ body: Body, _ goal: Values, _ depth: Double, _ isInWindow: Bool, isInGrid: Bool = false) {
            var goal = goal
            if goal[5] == 0, body.isVisible, moving == .quickly || moving == .none && body.isMoving {
                goal = body.goal; goal[5] = 0  // what goes out of sight fades where it is
            } else { body.isInWindow = isInWindow }
            if goal[5] == 0 {} else if moving == .quickly, !body.isNew, body.goal[5] == 0, goal[5] > 0 {
                body.goal = goal; body.away = .zero; body.away[5] = body.shown[5] - goal[5]; body.speed = .zero; body.wait = 0  // and what comes into sight appears where it belongs
                body.isMoving = true; body.spring = 0; body.isPlaced = false; body.goalDepth = depth; body.depth = depth
                return
            }
            if body.isNew, isInGrid, moving != .gliding {  // it was there all along: only its other half has left for the page
                body.isNew = false; body.goal = goal; body.shown = goal; body.goalDepth = depth; body.depth = depth
                return
            }
            if body.isNew {
                body.isNew = false
                body.goal = goal; body.shown = goal; body.goalDepth = depth; body.depth = depth
                if !isStill { body.away[5] = -goal[5]; body.speed = .zero; body.isMoving = true; body.spring = 0; body.wait = moving == .arriving ? 0.12 : 0 }
                return
            }
            if !isStill, body.goal != goal {
                body.away += body.goal - goal
                body.spring = moving == .makingRoom ? 4 : moving == .gliding ? 2 : moving == .arriving ? 1 : 0
                body.isMoving = true
                if moving == .arriving { changed.append(body) }
            }
            if body.goal != goal || body.goalDepth != depth { body.isPlaced = false }
            body.goal = goal; body.goalDepth = depth
            body.depth = body.isMoving ? max(body.depth, depth) : depth
        }
        /// Finds the bodies for the new list, makes missing ones and lets the others go. The order rarely changes, so most need no lookup.
        func match<S: Identifiable, B: Body>(_ bodies: inout [B], _ spots: [S], id: (B) -> S.ID, make: (S) -> B) {
            if bodies.count == spots.count, zip(bodies, spots).allSatisfy({ id($0) == $1.id }) { return }
            var known = Dictionary(bodies.map { (id($0), $0) }) { a, _ in a }
            bodies = spots.map { spot in
                if let body = known.removeValue(forKey: spot.id) { return body }
                let body = make(spot)
                for layer in body.layers { layer.delegate = Quiet.shared; layer.isHidden = true; world.addSublayer(layer) }
                return body
            }
            for body in known.values {
                if isStill || !body.isVisible { body.layers.forEach { $0.removeFromSuperlayer() } }
                else { body.isLeaving = true; body.away[5] += body.goal[5]; body.goal[5] = 0; body.isMoving = true; body.wait = 0; leaving.append(body) }
            }
        }
        // Lists that did not change share their memory, so comparing them costs nothing. After `rebase` even the same places are new ones.
        let isAll = isRebased
        isRebased = false
        if isAll || scene.pages != shownPages {
            match(&pages, scene.pages, id: \.spot.id) { PageBody($0) }
            for (body, spot) in zip(pages, scene.pages) {
                let isSame = body.spot.words == spot.words && body.spot.paper == spot.paper && body.spot.ink == spot.ink
                body.spot = spot
                if !isSame { body.read() }
                var goal = Self.values(spot.place)
                if spot.isBound { goal[14] = 0 }
                aim(body, goal, spot.place.depth, spot.place.isInWindow)
            }
        }
        if isAll || scene.pages != shownPages || scene.heldNote != shownHeld {
            let all = scene.pages.flatMap { page in page.notes.enumerated().map { NoteSpot($1, on: page, order: $0) } }
            match(&notes, all, id: \.id) { NoteBody($0.id, $0.note) }
            for (body, spot) in zip(notes, all) {
                var place = spot.place
                if spot.id == scene.heldNote { place.lift = 0.5 }
                let goal = Self.values(place, edge: spot.unit)
                body.take(spot.note, goal)
                aim(body, goal, place.depth, place.isInWindow)
            }
            shownPages = scene.pages; shownHeld = scene.heldNote
        }
        if isAll || scene.photos != shownPhotos || held != stage?.drag?.id {
            match(&photos, scene.photos, id: \.spot.id) { PhotoBody($0) }
            held = stage?.drag?.id
            for (body, spot) in zip(photos, scene.photos) {
                if body.spot.edge != spot.edge { body.isPlaced = false }  // the same place, but other paper around it
                body.spot = spot
                if spot.id == held, !body.isNew { continue }  // follows the pointer
                aim(body, Self.values(spot.place, spot.crop, spot.mark, edge: spot.edge?.width ?? 0), spot.place.depth, spot.place.isInWindow, isInGrid: spot.id.isInGrid)
            }
            shownPhotos = scene.photos
        }
        if isAll || scene.labels != shownLabels {
            match(&labels, scene.labels, id: \.spot.id) { LabelBody($0) }
            for (body, spot) in zip(labels, scene.labels) {
                if body.spot.text != spot.text || body.spot.detail != spot.detail { body.text = nil }
                body.spot = spot
                aim(body, Self.values(spot.place), spot.place.depth, spot.place.isInWindow)
            }
            shownLabels = scene.labels
        }
        if isAll || scene.lenses != shownLenses {
            match(&lenses, scene.lenses, id: \.spot.id) { LensBody($0) }
            for (body, spot) in zip(lenses, scene.lenses) { aim(body, Self.values(spot.place), spot.place.depth, false) }
            shownLenses = scene.lenses
        }
        // When a whole month moves, its photos leave one after the other.
        if changed.count > 20 {
            let list = changed.compactMap { $0 as? PhotoBody }.filter { hypot($0.away[0], $0.away[1]) > 4 }
            for (i, body) in list.enumerated() { body.wait = Double(i) / Double(list.count) * min(0.5, Double(list.count) * 0.012) }
        }
        veilGoal = scene.veil; if veilGoal > 0 { veil.zPosition = scene.veilDepth * 10 - 2 }; outlineGoal = scene.outline; glowGoal = scene.glow
        if isStill { veilShown = veilGoal }
        sceneChanged = true
        wake()
    }
    private var lastShown: Camera?
    static let edgeHeight = 124.0
    private var sceneChanged = true, veilGoal = 0.0, veilShown = 0.0, outlineGoal: CGRect?, outlineShown = 0.0, glowGoal: StageScene.Glow?
    /// Puts a photo exactly where another picture of it is, to be moved on from there.
    func put(_ id: PhotoID, where other: PhotoID) {
        guard let body = photos.first(where: { $0.spot.id == id }), let there = photos.first(where: { $0.spot.id == other }) else { return }
        body.goal = there.goal; body.away = there.away; body.speed = .zero; body.shown = there.shown; body.wait = 0; body.isPlaced = false
    }

    // MARK: The dragged photo

    private var held: PhotoID?, heldAt = CGPoint.zero, heldSpeed = 0.0

    private func moveHeld(_ camera: Camera, _ size: CGSize, _ dt: Double) {
        guard let drag = stage?.drag, let body = photos.first(where: { $0.spot.id == drag.id }) else { return }
        let start = drag.start.photos.first { $0.id == drag.id }?.place.rect ?? body.rect, aspect = body.spot.photo.aspect
        let diagonal = clamp(hypot(start.width, start.height) * camera.zoom * 0.72, 120, 250) / camera.zoom, h = diagonal / hypot(aspect, 1)
        if heldAt == .zero { heldAt = drag.point }
        heldSpeed += ((drag.point.x - heldAt.x) / max(dt, 0.001) - heldSpeed) * approach(0.06, dt)
        heldAt = drag.point
        let at = camera.toSpace(drag.point, size)
        let place = Place(rect: CGRect(x: at.x - h * aspect / 2, y: at.y - h / 2, width: h * aspect, height: h), turn: clamp(heldSpeed * 0.00022, -0.12, 0.12), opacity: 0.97, corner: 5 / camera.zoom, lift: 1)
        let goal = Self.values(place)
        if body.goalDepth != 90 {  // just picked up
            body.away += body.goal - goal; body.spring = 3; body.isMoving = true; body.wait = 0
        } else { body.away[4] += body.goal[4] - goal[4]; body.isMoving = body.isMoving || body.goal != goal }
        body.goal = goal; body.goalDepth = 90; body.depth = 90; body.isPlaced = false
    }
    /// The photo is dropped: from the pointer it springs to wherever the next scene has it.
    func letGo(_ id: PhotoID) {
        heldAt = .zero; heldSpeed = 0
        if let body = photos.first(where: { $0.spot.id == id }) { body.spring = 0; body.isMoving = true; body.goalDepth = 0 }
        shownPhotos = []
    }

    // MARK: One frame

    @objc private func frame(_ link: CADisplayLink) {
        guard stage != nil, bounds.width > 1 else { return }
        let start = CACurrentMediaTime(), isFirst = lastFrame == 0
        // `link.duration` means nothing before the first frame; a wild value there sends the camera nowhere (NaN).
        let dt = isFirst ? 1.0 / 120 : clamp(link.targetTimestamp - lastFrame, 0.001, 0.05)
        lastFrame = link.targetTimestamp
        let moves = step(dt)
        if frameTimes != nil { CATransaction.flush(); frameTimes!.append(CACurrentMediaTime() - start) }
        if !moves { link.isPaused = true; lastFrame = 0 }
    }
    /// Moves the camera, springs and fades on by `dt` seconds; false when all is still. Nothing on the stage moves by any other
    /// clock, so something else can step it evenly and draw each frame.
    func step(_ dt: Double) -> Bool {
        guard let stage else { return false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let turns = turners.reduce(false) { $1.step(dt, on: stage) || $0 }
        let moves = stage.advance(dt)
        movesThings = draw(stage.camera, dt)
        let goesOn = movesThings || moves || turns
        if !goesOn { stage.rested() }
        return goesOn
    }

    private func draw(_ camera: Camera, _ dt: Double) -> Bool {
        let size = stage?.size ?? bounds.size, scale = window?.backingScaleFactor ?? 2, isMoved = camera != lastCamera || size != lastSize
        if isMoved {
            lastSize = size
            surface.layer!.sublayerTransform = CATransform3DIdentity
            world.setAffineTransform(CGAffineTransform(a: camera.zoom, b: 0, c: 0, d: camera.zoom, tx: size.width / 2 - camera.x * camera.zoom, ty: size.height / 2 - camera.y * camera.zoom))
            lastCamera = camera
        }
        moveHeld(camera, size, dt)
        wave?.time += dt
        if let wave { papers.step(dt, wave) }
        let steps = Self.springs.map { SpringStep(stiffness: $0.0, damping: $0.1, dt: dt) }
        // Also what lies under the side bar.
        let window = CGRect(origin: camera.toSpace(.zero, size), size: CGSize(width: bounds.width / camera.zoom, height: bounds.height / camera.zoom)).insetBy(dx: -30 / camera.zoom, dy: -30 / camera.zoom), pixels = camera.zoom * scale
        let everything = isMoved || sceneChanged || picturesChanged || textChanged
        var isMoving = false, wishes: [Pictures.Wish] = []
        let middle = CGPoint(x: camera.x, y: camera.y), collects = !isMoved && !picturesChanged || sinceWish >= 6

        /// Moves a body on; false when there is nothing to draw for it.
        func step(_ body: Body) -> Bool {
            if body.isMoving {
                if body.wait > 0 { body.wait -= dt }
                else {
                    let s = steps[body.spring], away = body.away
                    body.away = s.xx * away + s.xv * body.speed
                    body.speed = s.vx * away + s.vv * body.speed
                }
                let a = body.away
                if body.wait <= 0, max(abs(a[0]), abs(a[1]), abs(a[2]), abs(a[3])) * pixels < 0.15, abs(a[4]) < 0.0005, abs(a[5]) < 0.004, abs(a[7]) < 0.01, max(abs(a[8]), abs(a[9]), abs(a[10])) < 0.0008, max(abs(a[11]), abs(a[12]), abs(a[13])) < 0.01,
                   max(abs(body.speed[0]), abs(body.speed[1]), abs(body.speed[2])) * pixels < 3 {
                    body.away = .zero; body.speed = .zero; body.isMoving = false; body.depth = body.goalDepth
                }
            } else if !everything { return false }
            if body.isMoving || body.shown != body.goal { body.isPlaced = false }
            body.shown = body.goal + body.away
            return true
        }
        func isSeen(_ body: Body) -> Bool {
            let v = body.shown, r = abs(v[4]) > 0.001 ? (v[2] + v[3]) / 2 : 0
            return v[5] > 0.004 && v[0] + max(v[2] / 2, r) > window.minX && v[0] - max(v[2] / 2, r) < window.maxX && v[1] + max(v[3] / 2, r) > window.minY && v[1] - max(v[3] / 2, r) < window.maxY
        }
        func hide(_ body: Body) {
            if body.isVisible { body.isVisible = false; body.isPlaced = false; if let photo = body as? PhotoBody { drop(photo) }; for layer in body.layers { layer.isHidden = true; layer.contents = nil } }
        }

        /// Outside the window. What will come in goes on moving; nobody sees something fly from outside to outside.
        func rest(_ body: Body) {
            hide(body)
            if !body.isMoving { return }
            if body.goal[5] > 0.004, CGRect(x: body.goal[0] - body.goal[2] / 2, y: body.goal[1] - body.goal[3] / 2, width: max(body.goal[2], 0.01), height: max(body.goal[3], 0.01)).intersects(window) { isMoving = true }
            else { body.away = .zero; body.speed = .zero; body.wait = 0; body.isMoving = false; body.depth = body.goalDepth }
        }

        func drawPhoto(_ body: PhotoBody) {
            if body.arriving > 0, body.picture != nil, wave.map({ wave in body.before.map { wave.time >= $0.colours } ?? wave.hasReached(camera.toScreen(body.rect, size).middle) }) != false {
                body.arriving = max(body.arriving - dt / (body.tile == nil ? 0.22 : Wave.fade), 0); body.isPlaced = false
                if body.arriving == 0 { drop(body) }
            }
            guard step(body) || !body.isPlaced && body.isVisible else { if collects, body.isVisible { wish(body) }; return }
            guard isSeen(body) else { return rest(body) }
            isMoving = isMoving || body.isMoving || body.arriving > 0 && body.picture != nil
            let v = body.shown, layer = body.layer, wasHidden = !body.isVisible
            body.isVisible = true
            if wasHidden { layer.isHidden = false; body.picture = nil; body.size = -1; body.arriving = 0; if isOpening { stand(body) } }
            let w = max(v[2], 0), h = max(v[3], 0)
            let aspect = body.spot.photo.aspect
            if !body.isPlaced { place() }
            func place() {
                body.isPlaced = !body.isMoving
                layer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
                layer.position = CGPoint(x: v[0], y: v[1])
                // The wave lifts what it colours, unless that lies in a page.
                let k = body.tile == nil || !body.spot.home.isLoose ? 1 : 1 + 0.06 * sin(.pi * body.arriving)
                layer.setAffineTransform(v[4] == 0 && k == 1 ? .identity : CGAffineTransform(rotationAngle: v[4]).scaledBy(x: k, y: k))
                layer.opacity = Float(clamp(v[5], 0, 1) * (1 - (body.tile == nil ? body.arriving : smooth(body.arriving))))
                layer.cornerRadius = max(v[6], 0); layer.masksToBounds = v[6] > 0.01
                // Photos of one page lie over each other in their order.
                let z = body.depth * 10 + 2 + Double(body.spot.edge?.order ?? 0) * 0.02
                layer.zPosition = z
                if v[15] > 0.01, let paper = body.spot.edge?.paper {
                    let edge = body.edge ?? CALayer()
                    if body.edge == nil { edge.delegate = Quiet.shared; body.edge = edge; world.addSublayer(edge) }
                    edge.isHidden = false; edge.backgroundColor = .ink(paper); edge.opacity = layer.opacity; edge.zPosition = z - 0.01
                    edge.bounds = layer.bounds.insetBy(dx: -v[15], dy: -v[15]); edge.position = layer.position; edge.setAffineTransform(layer.affineTransform())
                } else if let edge = body.edge { edge.removeFromSuperlayer(); body.edge = nil }
                layer.contentsRect = w > 0 && h > 0 ? Crop(x: v[8], y: v[9], zoom: max(v[10], 1)).part(of: aspect, in: CGSize(width: w, height: h)) : CGRect(x: 0, y: 0, width: 1, height: 1)
                if let tile = body.tile {
                    tile.bounds = layer.bounds; tile.position = layer.position; tile.setAffineTransform(layer.affineTransform()); tile.cornerRadius = layer.cornerRadius
                    tile.opacity = Float(clamp(v[5], 0, 1)); tile.zPosition = body.depth * 10 + 1.998
                }
                if body.marks != nil || max(v[11], v[12], v[13]) > 0.01 {
                    if body.marks == nil { body.marks = Marks(on: layer) }
                    body.marks!.place(book: v[11], ring: v[12], badge: v[13], page: body.spot.mark.page, in: CGSize(width: w, height: h), corner: max(v[6], 0), accent)
                }
                // The shadow of something lifted.
                if v[7] > 0.02 {
                    body.shadow.isHidden = false
                    Self.cast(body.shadow, under: CGRect(x: v[0] - w / 2, y: v[1] - h / 2, width: w, height: h), turn: v[4], lift: v[7], opacity: v[5], isDark)
                    body.shadow.zPosition = body.depth * 10 + 1.995
                } else if !body.shadow.isHidden { body.shadow.isHidden = true }
            }
            // The picture.
            let across = max(w, h * aspect) * max(v[10], 1), size = Pictures.size(for: max(across, across / aspect) * pixels)
            if size != body.size || picturesChanged || body.picture == nil {
                let best = pictures.best(body.spot.photo.id, size)
                body.size = size
                if let best, best.surface !== body.picture?.surface {
                    if body.picture == nil, !wasHidden, body.tile == nil { body.arriving = 1; layer.opacity = 0; isMoving = true }
                    body.picture = best
                    layer.contents = best.surface; layer.backgroundColor = nil
                } else if best == nil { layer.contents = nil; layer.backgroundColor = CGColor(gray: 0.5, alpha: 0.16) }
            }
            if collects { wish(body) }
        }
        func wish(_ body: PhotoBody) {
            if body.size >= 0, !pictures.has(body.spot.photo.id, body.size) { wishes.append(.init(photo: body.spot.photo, size: body.size, distance: body.before == nil ? hypot(body.shown[0] - middle.x, body.shown[1] - middle.y) : 0)) }
        }

        func drawPage(_ body: PageBody) {
            guard step(body) else { return }
            guard isSeen(body) else { return rest(body) }
            isMoving = isMoving || body.isMoving
            let v = body.shown, r = body.rect, z = body.depth * 10, opacity = Float(clamp(v[5], 0, 1)), wasHidden = !body.isVisible
            body.isVisible = true
            if wasHidden {
                body.shadow.contents = PagePainter.shadow; body.shadow.contentsCenter = CGRect(x: 0.49, y: 0.49, width: 0.02, height: 0.02)
                body.fold.contents = body.spot.side == .front ? nil : PagePainter.fold
                body.shadow.isHidden = false; body.paper.isHidden = false; body.fold.isHidden = body.spot.side == .front
                body.isDrawn = false
            }
            if !body.isPlaced { place() }
            func place() {
                body.isPlaced = !body.isMoving
                let edge = r.width * (0.1 + 0.06 * v[7])
                body.shadow.contentsScale = PagePainter.shadowEdge / edge
                body.shadow.frame = r.insetBy(dx: -edge, dy: -edge).offsetBy(dx: 0, dy: edge * 0.4)
                body.shadow.opacity = Float((isDark ? 0.55 : 0.2 + 0.12 * v[7]) * clamp(v[14], 0, 1)) * opacity
                body.shadow.zPosition = z
                body.paper.frame = r; body.paper.opacity = opacity; body.paper.zPosition = z + 1
                body.paper.backgroundColor = .ink(body.spot.paper)
                if body.spot.side != .front {
                    let fold = r.width * 0.13
                    body.fold.setAffineTransform(body.spot.side == .left ? .identity : CGAffineTransform(scaleX: -1, y: 1))
                    body.fold.frame = CGRect(x: body.spot.side == .left ? r.maxX - fold : r.minX, y: r.minY, width: fold, height: r.height)
                    body.fold.opacity = opacity; body.fold.zPosition = z + 4
                }
                placeWords()
                body.words.opacity = opacity; body.words.zPosition = z + 3
            }
            func placeWords() {
                guard let area = body.drawnArea ?? body.text?.area else { return }
                let k = r.width / body.spot.width
                body.words.frame = CGRect(x: r.minX + area.x * k, y: r.minY + area.y * k, width: area.width * k, height: area.height * k)
            }
            guard let text = body.text else { if !body.words.isHidden { body.words.isHidden = true; body.words.contents = nil; body.drawnArea = nil }; return }
            let k = r.width / body.spot.width, perMM = k * pixels
            if !body.isDrawn || textChanged || abs(perMM / body.scale - 1) > 0.02, let picture = painter.picture(of: text.0, scale: perMM) {
                body.words.contents = picture; body.words.isHidden = false; body.isDrawn = true; body.scale = perMM
                if body.drawnArea != text.area { body.drawnArea = text.area; placeWords() }
            }
        }

        func drawNote(_ body: NoteBody) {
            guard step(body) || !body.isPlaced && body.isVisible else { return }
            guard isSeen(body) else { return rest(body) }
            isMoving = isMoving || body.isMoving
            let v = body.shown, k = v[15], perMM = k * pixels
            if !body.isVisible { body.isVisible = true; body.isDrawn = false; body.asked = nil; body.layer.isHidden = false }
            // One picture after the other: a hand is faster than they are drawn.
            if !body.isDrawn || textChanged || abs(perMM / body.scale - 1) > 0.02, body.asked.map({ !painter.isDrawing($0.text) }) ?? true {
                let now = (text: body.text.0, note: body.note, area: body.text.area)
                for asked in [body.asked, now].compactMap({ $0 }) where asked.text == now.text || !body.isDrawn {
                    guard let picture = painter.picture(of: asked.text, scale: perMM) else { continue }
                    body.layer.contents = picture; body.drawn = (asked.note, asked.area); body.scale = perMM; body.isPlaced = false
                    body.isDrawn = asked.text == now.text
                }
                body.asked = now
            }
            guard !body.isPlaced, let drawn = body.drawn else { return }
            body.isPlaced = !body.isMoving
            // Until the picture of another width or tip is there, the old one stays where it was. The same note only moves and turns.
            let isSame = drawn.note.slot.width == body.note.slot.width && drawn.note.slot.height == body.note.slot.height
            let from = isSame ? CGVector.zero : CGVector(dx: (drawn.note.middle.x - body.note.middle.x) * k, dy: (drawn.note.middle.y - body.note.middle.y) * k)
            let z = body.depth * 10 + 3.1
            body.layer.bounds = CGRect(x: 0, y: 0, width: drawn.area.width * k, height: drawn.area.height * k)
            body.layer.position = CGPoint(x: v[0] + from.dx, y: v[1] + from.dy)
            let turn = v[4] - drawn.note.turn
            body.layer.setAffineTransform(abs(turn) < 1e-9 ? .identity : CGAffineTransform(rotationAngle: turn))
            body.layer.opacity = Float(clamp(v[5], 0, 1)); body.layer.zPosition = z
            if v[7] > 0.02, body.note.kind != .plain {
                body.shadow.isHidden = false
                Self.cast(body.shadow, under: body.rect, turn: v[4], lift: v[7], opacity: v[5], isDark)
                body.shadow.zPosition = z - 0.005
            } else if !body.shadow.isHidden { body.shadow.isHidden = true }
        }

        func drawLabel(_ body: LabelBody) {
            guard step(body) else { return }
            isMoving = isMoving || body.isMoving
            let v = body.shown, h = v[3]
            if body.text == nil { let text = text(of: body.spot); body.text = text; body.isDrawn = false }
            let corner = CGPoint(x: v[0] - v[2] / 2, y: v[1] - h / 2 - h * PagePainter.labelTop)
            guard v[5] > 0.01, CGRect(origin: corner, size: CGSize(width: PagePainter.width(of: body.text!) * h, height: 2 * h)).intersects(window) else { return hide(body) }
            if !body.isVisible { body.isVisible = true; body.isDrawn = false; body.layer.isHidden = false }
            if body.spot.isOnPhoto { body.layer.shadowOpacity = 0.6; body.layer.shadowRadius = h * 0.2; body.layer.shadowOffset = CGSize(width: 0, height: h * 0.05) }
            if !body.isDrawn || textChanged || abs(h * pixels / body.scale - 1) > 0.02, let picture = painter.picture(of: body.text!, scale: h * pixels) {
                // The drawn picture is rounded up to whole pixels, so its shape decides the layer's.
                body.layer.contents = picture; body.isDrawn = true; body.scale = h * pixels
                body.width = Double(picture.width) / Double(picture.height) * PagePainter.labelHeight
            }
            body.layer.frame = CGRect(origin: corner, size: CGSize(width: body.width * h, height: PagePainter.labelHeight * h)); body.layer.opacity = Float(clamp(v[5], 0, 1)); body.layer.zPosition = body.depth * 10 + 5
        }

        func drawLens(_ body: LensBody) {
            guard step(body) else { return }
            isMoving = isMoving || body.isMoving
            body.isVisible = body.shown[5] > 0.01
            body.layer.isHidden = !body.isVisible; body.layer.opacity = Float(clamp(body.shown[5], 0, 1))
            // The picture has a soft shadow around the glass.
            body.layer.frame = body.rect.scaled(PagePainter.lensRoom); body.layer.zPosition = body.depth * 10 + 6
        }

        for body in pages { drawPage(body) }
        for body in notes { drawNote(body) }
        for body in photos { drawPhoto(body) }
        for body in labels { drawLabel(body) }
        for body in lenses { drawLens(body) }
        if !leaving.isEmpty {
            for body in leaving {
                if let body = body as? PhotoBody { drawPhoto(body) } else if let body = body as? PageBody { drawPage(body) } else if let body = body as? NoteBody { drawNote(body) } else if let body = body as? LabelBody { drawLabel(body) } else if let body = body as? LensBody { drawLens(body) }
            }
            leaving.removeAll { body in
                if body.isMoving { return false }
                body.layers.forEach { $0.removeFromSuperlayer() }
                return true
            }
        }
        if outline(camera, dt) { isMoving = true }
        if glow.move(to: glowGoal, isDark, dt) { isMoving = true }
        if veilShown != veilGoal {
            veilShown += (veilGoal - veilShown) * approach(0.09, dt)
            if abs(veilGoal - veilShown) < 0.004 { veilShown = veilGoal } else { isMoving = true }
        }
        if stage?.scene.edge ?? 0 > 0 || edge.opacity > 0 {
            edge.opacity = Float(stage?.scene.edge ?? 0)
            edge.frame = CGRect(origin: camera.toSpace(.zero, size), size: CGSize(width: bounds.width / camera.zoom, height: Self.edgeHeight / camera.zoom))
        }
        if veilShown > 0 || veil.opacity > 0 { veil.opacity = Float(veilShown); veil.frame = window }
        if collects { pictures.wish(wishes); sinceWish = 0 } else { sinceWish += 1 }
        sceneChanged = false; picturesChanged = false; textChanged = false
        if stepScatter(dt) { isMoving = true }
        if wave?.isOver == true { finishOpening() }
        placePins(flies: isMoved)
        return isMoving || sinceWish > 0 || isOpening
    }

    static func cast(_ shadow: CALayer, under rect: CGRect, turn: Double, lift: Double, opacity: Double, _ isDark: Bool) {
        let short = min(rect.width, rect.height), edge = min(short * (0.1 + 0.1 * lift), short / 2.1)
        if shadow.contents == nil { shadow.contents = PagePainter.shadow; shadow.contentsCenter = CGRect(x: 0.49, y: 0.49, width: 0.02, height: 0.02) }
        shadow.contentsScale = PagePainter.shadowEdge / edge
        shadow.bounds = CGRect(x: 0, y: 0, width: rect.width + 2 * edge, height: rect.height + 2 * edge)
        shadow.position = CGPoint(x: rect.midX, y: rect.midY + edge * 0.35)
        shadow.setAffineTransform(CGAffineTransform(rotationAngle: turn))
        shadow.opacity = Float(clamp((isDark ? 0.6 : 0.34) * min(lift * 1.6, 1) * opacity, 0, 1))
    }

    private func text(of spot: LabelSpot) -> PagePainter.Text { .label(spot.text, detail: spot.detail, weight: spot.weight.rawValue, dark: isDark || spot.isOnPhoto) }
    func width(of spot: LabelSpot) -> Double { PagePainter.width(of: text(of: spot)) * spot.place.rect.height }

    /// The selected photo, and where a dragged one will land.
    private func outline(_ camera: Camera, _ dt: Double) -> Bool {
        guard let stage else { return false }
        let px = 1 / camera.zoom
        if let id = stage.focused.photo, let body = photos.first(where: { $0.spot.id == id }), body.isVisible, stage.drag == nil, body.depth < 50 {  // not around a photo that is looked at closely
            selection.isHidden = false
            selection.bounds = CGRect(x: 0, y: 0, width: body.shown[2] + 6 * px, height: body.shown[3] + 6 * px)
            selection.position = CGPoint(x: body.shown[0], y: body.shown[1])
            selection.setAffineTransform(CGAffineTransform(rotationAngle: body.shown[4]))
            selection.borderColor = accent; selection.borderWidth = 3 * px; selection.cornerRadius = max(body.shown[6], 0) + 3 * px
        } else { selection.isHidden = true }
        if let drag = stage.drag, drag.preview != nil, let spot = stage.scene.photos.first(where: { drag.goal == .cover(.front) ? $0.home == .cover(.front) : $0.id == drag.id }), !spot.home.isLoose || drag.goal == .cover(.front), !drag.isLeavingItsPage {
            landing.isHidden = false; landing.opacity = 1; outlineShown = 0
            landing.frame = spot.place.rect
            landing.zPosition = spot.place.depth * 10 + 2.5
            landing.backgroundColor = accent.copy(alpha: 0.16); landing.borderColor = accent; landing.borderWidth = 2 * px
            return false
        }
        // The page a click would use glows up softly.
        let goal = outlineGoal == nil || stage.drag != nil ? 0.0 : 1
        outlineShown = abs(goal - outlineShown) < 0.01 ? goal : outlineShown + (goal - outlineShown) * approach(0.07, dt)
        landing.isHidden = outlineShown == 0; landing.opacity = Float(outlineShown)
        if let rect = outlineGoal { landing.frame = rect; landing.zPosition = 24.5; landing.backgroundColor = accent.copy(alpha: 0.07); landing.borderColor = accent; landing.borderWidth = 2.5 * px }
        return outlineShown != goal
    }

    func shown(photo id: PhotoID) -> CGRect? { photos.first { $0.spot.id == id }?.rect }
    func shown(page id: UUID) -> CGRect? { pages.first { $0.spot.id == id }?.rect }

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
    private func placePins(flies: Bool = false) {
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

    // MARK: Hands

    private var press: (at: CGPoint, last: CGPoint, time: Double, speed: CGSize, hit: Hit?, isDragging: Bool)?
    /// The view has taken this press for itself.
    private var ownsPress = false

    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    // A check's window ignores the mouse, but macOS still reports where the pointer is.
    override func mouseMoved(with event: NSEvent) { if window?.ignoresMouseEvents != true { point(to: isCovered(at: event.locationInWindow) ? nil : point(event)) } }
    /// Under a control nothing rises.
    func isCovered(at p: CGPoint) -> Bool { window?.contentView?.hitTest(p) !== self }
    override func mouseExited(with event: NSEvent) { if window?.ignoresMouseEvents != true { point(to: nil) } }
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
    override func smartMagnify(with event: NSEvent) {
        guard let stage else { return }
        if stage.kind == .canvas, stage.focused.isClose { stage.back() } else { stage.placement.click(stage.hit(point(event)), stage: stage) }
    }

    /// A click with Control, or with two fingers. A note has its own menu in `Hands`.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let stage, press == nil else { return nil }
        return (stage.tools as? Tools)?.menu(for: stage.hit(point(event)))
    }

    override func keyDown(with event: NSEvent) {
        guard let stage else { return }
        if stage.intro.scene != nil { return stage.intro.key(event) }
        if stage.drag != nil || stage.placement.isCarrying {  // what Escape puts back is let go of
            if event.keyCode == 53 { press = nil; stage.isHeld = false }
        } else if stage.tools?.key(event) == true || stage.placement.skip(nil, stage: stage) { return }
        switch event.specialKey {
        case .leftArrow, .upArrow, .pageUp: stage.step(-1)
        case .rightArrow, .downArrow, .pageDown: stage.step(1)
        case .delete, .deleteForward: stage.removeSelected()
        case .carriageReturn, .enter: if stage.desk.press() {} else if let id = stage.focused.spread { stage.fly(to: .spread(id)) }
        default:
            switch event.charactersIgnoringModifiers {
            case "\u{1b}": if !stage.guide.leave() { stage.back() }
            case "+", "=": stage.zoomStep(0.35)
            case "-": stage.zoomStep(-0.35)
            case "0": stage.fly(to: .all)
            default: super.keyDown(with: event)
            }
        }
    }

    // MARK: VoiceOver

    override func accessibilityChildren() -> [Any]? {
        guard let stage, stage.intro.scene == nil else { return nil }
        func element(_ name: String, _ rect: CGRect?, _ press: @escaping () -> Void) -> NSAccessibilityElement? {
            guard let rect, rect.intersects(bounds) else { return nil }
            let e = PressElement(press)
            e.setAccessibilityRole(.button); e.setAccessibilityLabel(name); e.setAccessibilityParent(self)
            let r = rect.intersection(bounds)
            e.setAccessibilityFrameInParentSpace(NSRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height))
            return e
        }
        let months = stage.scene.labels.compactMap { label -> NSAccessibilityElement? in
            guard case .month(let month) = label.goal else { return nil }
            return element([label.text, label.detail].filter { !$0.isEmpty }.joined(separator: ", "), stage.rect(of: .label(label.id))) { stage.fly(to: .month(month)) }
        }
        let inSight = Set(stage.scene.pages.filter { $0.place.opacity > 0 }.map(\.spread))
        let spreads = stage.year.spreads.filter { inSight.contains($0.id) }.compactMap { spread in
            element(spread.month == nil ? String(localized: "Cover") : String(localized: "Pages \(spread.leftNumber) and \(spread.rightNumber)") + (spread.trip.map { ", " + $0 } ?? ""), stage.rect(of: .spread(spread.id))) { stage.fly(to: .spread(spread.id)) }
        }
        // Close up, the open pages and their photos, so that the tools can be reached.
        let open = stage.focused.isClose ? stage.scene.pages.filter { $0.spread == stage.focused.spread && $0.place.opacity > 0.5 } : [], numbers = stage.year.pages.map(\.id), first = stage.year.firstNumber
        let tools = stage.tools as? Tools
        let things = open.flatMap { page -> [NSAccessibilityElement?] in
            let number = numbers.firstIndex(of: page.id).map { $0 + first }
            let mine = stage.scene.photos.filter { $0.home == .page(page.id) || page.month == nil && $0.home == .cover(.front) }
            let notes = page.notes.map { note -> NSAccessibilityElement? in
                element(String(localized: "Note on page \(number ?? 0): \(note.string)"), tools?.onScreen(note.around, on: page)) { tools?.select(note: .note(page.id, note.id)) }
            }
            return [element(number.map { String(localized: "Page \($0)") } ?? String(localized: "Cover"), stage.rect(of: .page(page.id))) { stage.select(nil, page: page.id) }]
                + mine.enumerated().map { i, photo in element(number.map { String(localized: "Photo \(i + 1) of \(mine.count) on page \($0)") } ?? String(localized: "Photo \(i + 1) of \(mine.count) on the cover"), stage.rect(of: .photo(photo.id))) { stage.select(photo.id, page: page.id) } } + notes
        }.compactMap { $0 }
        let own = stage.placement.elements(on: stage).compactMap { element($0.name, $0.rect, $0.press) }
        return months + spreads + things + own + pins.filter { !$0.host.isHidden }.map(\.host)
    }
    private final class PressElement: NSAccessibilityElement {
        let press: () -> Void
        init(_ press: @escaping () -> Void) { self.press = press; super.init() }
        override func accessibilityPerformPress() -> Bool { press(); return true }
    }
}
