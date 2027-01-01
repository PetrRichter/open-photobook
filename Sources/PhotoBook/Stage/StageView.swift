import AppKit
import BookCore
import SwiftUI

/// Draws the scene with one flat list of layers and moves them. The camera is the transform of one layer above them all, so flying
/// over the year changes a single value per frame. What moves by itself (an edit, another view) is a spring that pulls the distance
/// between the shown and the wanted place to zero; what follows a hand (camera, morph) goes straight to its place.
@MainActor final class StageView: NSView {
    enum Moving { case none, quickly, arriving, gliding, makingRoom }

    weak var stage: Stage?
    var pointer: CGPoint?
    /// The pointer is over a control: then `pointer` is nil too.
    var isOnControl = false
    let pictures: Pictures, painter = PagePainter()
    let surface = Surface(), world = CALayer(), selection = CALayer(), landing = CALayer(), veil = CALayer(), edge = CAGradientLayer()
    var glow: Glow!
    private var link: CADisplayLink?, lastFrame = 0.0
    var turners: [PageTurner] = []
    let papers = Papers()
    /// Lies over everything while there is no book to show.
    var scatter: Scatter?
    /// Runs while a book opens.
    var wave: Wave?
    /// Hears every click, key and scroll meanwhile.
    var hands: Any?
    /// A photo or page is on its way, or a picture fades in.
    var movesThings = false
    /// Counts pictures and texts that have come in.
    private(set) var arrivals = 0
    /// Seconds each frame took on the main thread, kept while a check asks for them.
    var frameTimes: [Double]?

    var lenses: [LensBody] = [], shownLenses: [LensSpot] = []
    var photos: [PhotoBody] = [], pages: [PageBody] = [], notes: [NoteBody] = [], labels: [LabelBody] = [], leaving: [Body] = []
    var shownPhotos: [PhotoSpot] = [], shownPages: [PageSpot] = [], shownHeld: UUID?, shownLabels: [LabelSpot] = []
    var picturesChanged = false, textChanged = false, sinceWish = 0, lastCamera: Camera?, lastSize = CGSize.zero, isRebased = false
    /// Springs: (stiffness, damping), by `Body.spring`.
    static let springs = [(13.0, 0.86), (12.0, 0.84), (9.0, 0.92), (26.0, 0.9), (12.0, 0.9)]
    var pins: [(pin: Pin, host: PinHost, form: Pin.Form)] = []
    var lastShown: Camera?
    static let edgeHeight = 124.0
    var sceneChanged = true, veilGoal = 0.0, veilShown = 0.0, outlineGoal: CGRect?, outlineShown = 0.0, glowGoal: StageScene.Glow?
    var held: PhotoID?, heldAt = CGPoint.zero, heldSpeed = 0.0
    var press: (at: CGPoint, last: CGPoint, time: Double, speed: CGSize, hit: Hit?, isDragging: Bool)?
    /// The view has taken this press for itself.
    var ownsPress = false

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
        edge.locations = [0, 0.68, 1]; edge.opacity = 0; edge.zPosition = 45; world.addSublayer(edge)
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
    final class Surface: NSView {
        override func makeBackingLayer() -> CALayer { CALayer() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var isFlipped: Bool { true }
    }
    /// Layers never animate by themselves.
    final class Quiet: NSObject, CALayerDelegate {
        static let shared = Quiet()
        func action(for layer: CALayer, forKey event: String) -> CAAction? { NSNull() }
    }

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

    var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    var accent = CGColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)
    static func ground(_ isDark: Bool) -> CGColor { isDark ? CGColor(srgbRed: 0.098, green: 0.098, blue: 0.106, alpha: 1) : CGColor(srgbRed: 0.945, green: 0.949, blue: 0.961, alpha: 1) }
    private func paint() {
        surface.layer!.backgroundColor = Self.ground(isDark)
        veil.backgroundColor = surface.layer!.backgroundColor
        // Nothing shows through behind the names that stay at the top: in dark mode the edge of a page ran through their letters.
        edge.colors = [1, 1, 0].map { surface.layer!.backgroundColor!.copy(alpha: $0)! }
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

    /// Everything on the stage changes without moving, for people who asked macOS for less motion.
    func fade() {
        let fade = CATransition()
        fade.duration = 0.3
        surface.layer!.add(fade, forKey: "fade")
    }

    // MARK: VoiceOver

    /// See `VoiceOver.swift`.
    private(set) lazy var voice = VoiceOver(self)
    override func accessibilityChildren() -> [Any]? {
        // What lies over the whole book is all there is then, for VoiceOver as for the eye.
        if let stage, stage.intro.scene != nil || stage.shelf.isOpen || stage.shop.isOpen || stage.wish.isOpen { return nil }
        return voice.children(and: pins.filter { !$0.host.isHidden }.map(\.host))
    }
}
