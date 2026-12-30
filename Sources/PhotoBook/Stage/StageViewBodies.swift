import AppKit
import BookCore
import SwiftUI

/// What lies on the stage: a body for each photo, page, note, label and lens, with its layers and the spring that moves it.
extension StageView {
    /// Where something is: middle x and y, width, height, turn, opacity, corner, lift, crop x, y and zoom, the three marks, a page's shadow, paper around a photo (for a note: what a millimetre is).
    typealias Values = SIMD16<Double>
    @MainActor class Body {
        var goal = Values(), away = Values(), speed = Values(), shown = Values()
        var spring = 0, wait = 0.0, depth = 0.0, goalDepth = 0.0
        var isMoving = false, isLeaving = false, isNew = true, isVisible = false, isInWindow = false
        /// The layers lie where they belong; while only the camera moves there is nothing to do for them.
        var isPlaced = false
        var layers: [CALayer] { [] }
        var rect: CGRect { CGRect(x: shown[0] - shown[2] / 2, y: shown[1] - shown[3] / 2, width: shown[2], height: shown[3]) }
    }
    final class PhotoBody: Body {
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
    final class PageBody: Body {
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
    final class NoteBody: Body {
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
    struct NoteSpot: Identifiable {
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
    final class LabelBody: Body {
        var spot: LabelSpot
        let layer = CALayer()
        var text: PagePainter.Text?, width = 0.0, scale = 0.0, isDrawn = false
        init(_ spot: LabelSpot) { self.spot = spot }
        override var layers: [CALayer] { [layer] }
    }
    final class LensBody: Body {
        let spot: LensSpot, layer = CALayer()
        init(_ spot: LensSpot) { self.spot = spot; layer.contents = PagePainter.lens }
        override var layers: [CALayer] { [layer] }
    }
}
