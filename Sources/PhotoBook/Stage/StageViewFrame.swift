import AppKit
import BookCore
import SwiftUI

/// One frame: the springs move on, and every layer in sight is put in its place and gets its picture.
extension StageView {
    // MARK: One frame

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
        if !goesOn {
            // The last bit of a flight is too small to be seen, so this frame may be the last and still have moved only the layers of the controls: clicks would go to where they were.
            placePins()
            stage.rested()
        }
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
            // It may have been cropped or turned since its page was made: then the picture's own shape counts, as in print.
            var aspect: Double { body.picture?.aspect(of: body.spot.photo) ?? body.spot.photo.aspect }
            var part: CGRect { w > 0 && h > 0 ? Crop(x: v[8], y: v[9], zoom: max(v[10], 1)).part(of: aspect, in: CGSize(width: w, height: h)) : CGRect(x: 0, y: 0, width: 1, height: 1) }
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
                layer.contentsRect = part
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
            func wanted() -> Int {
                let real = aspect, across = max(w, h * real) * max(v[10], 1)
                return Pictures.size(for: max(across, across / real) * pixels, aspect: real)
            }
            let size = wanted()
            if size != body.size || picturesChanged || body.picture == nil {
                let best = pictures.best(body.spot.photo.id, size)
                body.size = size
                if let best, best.surface !== body.picture?.surface {
                    if body.picture == nil, !wasHidden, body.tile == nil { body.arriving = 1; layer.opacity = 0; isMoving = true }
                    body.picture = best
                    layer.contents = best.surface; layer.contentsRect = part; layer.backgroundColor = nil
                    body.size = wanted()  // of another shape it needs other pixels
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

    /// The selected photo or page, and where a dragged photo will land.
    private func outline(_ camera: Camera, _ dt: Double) -> Bool {
        guard let stage else { return false }
        let px = 1 / camera.zoom
        if let id = stage.focused.photo, let body = photos.first(where: { $0.spot.id == id }), body.isVisible, stage.drag == nil, body.depth < 50 {  // not around a photo that is looked at closely
            selection.isHidden = false
            selection.bounds = CGRect(x: 0, y: 0, width: body.shown[2] + 6 * px, height: body.shown[3] + 6 * px)
            selection.position = CGPoint(x: body.shown[0], y: body.shown[1])
            selection.setAffineTransform(CGAffineTransform(rotationAngle: body.shown[4]))
            selection.borderColor = accent; selection.borderWidth = 3 * px; selection.cornerRadius = max(body.shown[6], 0) + 3 * px
        } else if stage.drag == nil, let page = stage.tools?.markedPage, let body = pages.first(where: { $0.spot.id == page }), body.isVisible {
            // Only a thin line around the paper, so that the page can be judged as it is.
            let rect = body.rect.insetBy(dx: -1.5 * px, dy: -1.5 * px)
            selection.isHidden = false
            selection.setAffineTransform(.identity)
            selection.bounds = CGRect(origin: .zero, size: rect.size); selection.position = rect.middle
            selection.borderColor = accent.copy(alpha: 0.6); selection.borderWidth = 1.5 * px; selection.cornerRadius = 0
        } else { selection.isHidden = true }
        if let spot = landingSpot {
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

    /// The photo that shows where the one in the hand would come to lie; on the cover that is another spot than the one in the hand.
    private var landingSpot: PhotoSpot? {
        guard let stage, let drag = stage.drag, drag.preview != nil, !drag.isLeavingItsPage else { return nil }
        let photos = stage.scene.photos
        if case .cover(let side) = drag.goal { return photos.first { $0.home == .cover(side) } }
        return photos.first { $0.id == drag.id && !$0.home.isLoose }
    }

    func shown(photo id: PhotoID) -> CGRect? { photos.first { $0.spot.id == id }?.rect }
    func shown(page id: UUID) -> CGRect? { pages.first { $0.spot.id == id }?.rect }
}
