import AppKit
import BookCore
import SwiftUI

/// How the grey photos of the intro come and go, and how a book opens: the wave itself is in `Opening.swift`.
extension StageView {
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
    func stepScatter(_ dt: Double) -> Bool {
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
    func layPapers() {
        guard let stage else { return }
        func shown(_ place: Place) -> CGRect { stage.camera.toScreen(place.rect, bounds.size) }
        let names = stage.scene.labels.map { let r = shown($0.place); return CGRect(x: r.minX, y: r.minY, width: width(of: $0) * stage.camera.zoom, height: r.height * 1.2) }
        papers.lay(Papers.places(in: bounds.size, around: stage.scene.photos.map { shown($0.place) } + stage.scene.pages.map { shown($0.place) }, names: names), isDark)
    }
    func stand(_ body: PhotoBody) {
        body.arriving = 1; body.isPlaced = false
        guard body.tile == nil else { return }
        let tile = CALayer()
        tile.delegate = Quiet.shared
        // On a page the paper shows through, whatever its colour.
        tile.backgroundColor = body.spot.home.isLoose ? Papers.grey(isDark) : CGColor(gray: 0.5, alpha: 0.18)
        if let grey = body.before?.picture { tile.contents = grey; tile.contentsGravity = .resizeAspectFill; tile.masksToBounds = true }
        body.tile = tile; world.addSublayer(tile)
    }
    func drop(_ body: PhotoBody) { body.tile?.removeFromSuperlayer(); body.tile = nil; body.isPlaced = false }
}
