import BookCore
import Foundation

/// A photo that is being moved inside its frame. The book learns about it when it is done.
struct Cropping {
    let photo: PhotoID, home: Home
    /// The number of the book it is in: another one may open meanwhile.
    let book: Int
    var placed: Placed
    let start: Focus?
}

extension Placed {
    static let zooms = 1.0...4.0

    /// The visible part after moving the photo this many millimetres. Its edges never come inside the frame.
    func moved(_ dx: Double, _ dy: Double) -> Focus {
        let now = shown ?? .middle, whole = slot.covered(byAspect: photo.aspect, focus: now), roomX = whole.width - slot.width, roomY = whole.height - slot.height
        return Focus(x: roomX > 0.01 ? now.x - dx / roomX : now.x, y: roomY > 0.01 ? now.y - dy / roomY : now.y, zoom: now.zoom)
    }
    /// The visible part after zooming, with what lies at this point of the frame (in millimetres) staying there.
    func zoomed(to zoom: Double, x: Double, y: Double) -> Focus {
        let now = shown ?? .middle, whole = slot.covered(byAspect: photo.aspect, focus: now), zoom = clamp(zoom, Self.zooms.lowerBound, Self.zooms.upperBound), k = zoom / now.zoom
        func part(_ at: Double, _ start: Double, _ length: Double, _ frame: Double, _ old: Double) -> Double {
            let room = length * k - frame
            return room > 0.01 ? ((at - start) * k - at) / room : old
        }
        return Focus(x: part(x, whole.x - slot.x, whole.width, slot.width, now.x), y: part(y, whole.y - slot.y, whole.height, slot.height, now.y), zoom: zoom)
    }
}

extension PhotoSpot {
    /// The same photo with nothing hidden, lying exactly under the part that shows.
    var whole: PhotoSpot {
        let r = place.rect, part = crop.part(of: photo.aspect, in: r.size)
        guard part.width > 0, part.height > 0 else { return self }
        let w = r.width / part.width, h = r.height / part.height
        var spot = PhotoSpot(id: PhotoID(photo: photo.id, copy: -9), photo: photo, home: home, place: place)
        spot.place.rect = CGRect(x: r.minX - part.minX * w, y: r.minY - part.minY * h, width: w, height: h)
        return spot
    }
}
