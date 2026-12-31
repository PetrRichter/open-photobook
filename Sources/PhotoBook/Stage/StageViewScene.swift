import AppKit
import BookCore
import SwiftUI

/// How the stage takes over a new scene, and the photo that hangs on the pointer: the bodies get their goals here, `StageViewFrame.swift` moves them there.
extension StageView {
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
        // Where the camera moves on or a photo is in the hand, a fade would show everything twice, a little apart.
        if isStill, moving != .none, stage?.drag == nil, lastShown == stage?.camera { fade() }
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

    /// Puts a photo exactly where another picture of it is, to be moved on from there.
    func put(_ id: PhotoID, where other: PhotoID) {
        guard let body = photos.first(where: { $0.spot.id == id }), let there = photos.first(where: { $0.spot.id == other }) else { return }
        body.goal = there.goal; body.away = there.away; body.speed = .zero; body.shown = there.shown; body.wait = 0; body.isPlaced = false
    }

    // MARK: The dragged photo

    func moveHeld(_ camera: Camera, _ size: CGSize, _ dt: Double) {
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
}
