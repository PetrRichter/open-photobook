import BookCore
import Foundation

/// A photo on its way. The book is only changed when it is dropped; until then the pages it would change are laid over the scene.
struct Drag {
    let photo: Photo
    let id: PhotoID
    let from: Home
    /// The year as it is without the drop. Asking the preview instead would make the answer flicker.
    var base: YearBook
    var point: CGPoint
    /// The scene when the photo was picked up, for its old place.
    let start: StageScene
    /// The photo as it was picked up.
    let new: PhotoSpot
    var goal: DropTarget?
    /// Off every page there is no place to show.
    var isLeavingItsPage: Bool { if case .loose = goal { true } else { false } }
    var preview: (pages: [Page], cover: YearBook?)?
    /// What the photo shows, if that is known: it is cropped in the air as it will be on the page.
    var subject: PhotoSubject?
    /// It comes from the side bar: put back there, or let go beside the pages, it changes nothing.
    var isFromSideBar = false

    /// What a drop at this point of the space would do.
    @MainActor func target(at p: CGPoint, in scene: StageScene, _ model: BookModel) -> DropTarget? {
        guard let page = scene.pages.filter({ $0.place.opacity > 0.05 && $0.place.rect.contains(p) }).max(by: { $0.place.depth < $1.place.depth }) else { return besideThePages(in: scene) }
        guard let month = page.month else { return page.id == Tools.spineID ? nil : .cover(page.id == Tools.backID ? .back : .front) }
        if model.isFilling(month) { return nil }
        let scale = page.width / page.place.rect.width
        return base.dropTarget(for: photo.id, x: (p.x - page.place.rect.minX) * scale, y: (p.y - page.place.rect.minY) * scale, on: page.id)
    }

    /// Off the pages, or over the side bar, which hides what lies under it: the photo leaves its page.
    func besideThePages(in scene: StageScene) -> DropTarget? {
        guard !isFromSideBar, case .page(let home) = from, let month = scene.pages.first(where: { $0.id == home })?.month else { return nil }
        return .loose(month)
    }

    func previewed(dropping goal: DropTarget) -> (pages: [Page], cover: YearBook?) {
        if case .cover(let side) = goal {
            var after = base
            after.drop(photo, on: goal)
            if let subject { after.see([.cover(side, photo): subject]) }
            return ([], after)
        }
        return (base.preview(dropping: photo, on: goal).map { var page = $0; if let subject { page.see(subject, in: photo.id) }; return page }, nil)
    }

    /// How large a photo is in the hand, in points of the window, wherever it was taken from.
    static func heldSize(_ from: CGRect, _ aspect: Double, zoom: Double) -> CGSize {
        let across = hypot(Double(from.width), Double(from.height)), diagonal = clamp(across * zoom * 0.72, 120, 250), height: Double = diagonal / hypot(aspect, 1)
        return CGSize(width: height * aspect, height: height)
    }

    /// Near the edge of the window the space moves along, in points per second.
    static func push(at point: CGPoint, _ size: CGSize, _ kind: ViewKind) -> CGSize? {
        if point.x > size.width { return nil }  // still over the side bar it comes from
        let edge = 64.0
        func speed(_ x: Double, _ length: Double) -> Double { x < edge ? -pow((edge - x) / edge, 1.5) * 1000 : x > length - edge ? pow((x - length + edge) / edge, 1.5) * 1000 : 0 }
        let push = CGSize(width: kind == .canvas ? speed(point.x, size.width) : 0, height: kind == .canvas || kind == .flow ? speed(point.y, size.height) : 0)
        return push == .zero ? nil : push
    }

    /// The scene with the changed pages as they would be. Pages stay where they are, so nothing slips away under the pointer.
    /// With `leavesUnseen` the photos of pages that are not to be seen stay where the view has them.
    func laid(over scene: StageScene, leavesUnseen: Bool = false) -> StageScene {
        guard let preview else { return scene }
        var scene = scene
        if let after = preview.cover {
            if goal == .cover(.back) {
                guard let at = scene.pages.firstIndex(where: { $0.id == Tools.backID }) else { return scene }
                let new = after.boardSpots(.back, at: scene.pages[at].place, spread: scene.pages[at].spread)
                scene.pages[at] = new.page
                scene.photos.removeAll { $0.home == .cover(.back) }
                if let photo = new.photo { scene.photos.append(photo) }
                return scene
            }
            guard let at = scene.pages.firstIndex(where: { $0.month == nil }) else { return scene }
            let old = scene.pages[at].place, new = after.coverSpots(at: old.rect, isFitted: true)
            scene.pages[at] = new.page
            scene.pages[at].place = old
            scene.photos.removeAll { $0.home == .cover(.front) }
            scene.photos += new.photos.map { var photo = $0; photo.place.opacity = old.opacity; photo.place.depth = old.depth; return photo }
            return scene
        }
        let changed = base.shown(with: Dictionary(uniqueKeysWithValues: preview.pages.map { ($0.id, $0) }))
        // A photo keeps its name, wherever it goes.
        var names: [String: PhotoID] = [photo.id: id], old: [PhotoID: PhotoSpot] = [:]
        for spot in scene.photos {
            if case .page(let page) = spot.home, changed[page] != nil { names[spot.photo.id] = names[spot.photo.id] ?? spot.id }
            old[spot.id] = spot
        }
        var placed: [PhotoID: PhotoSpot] = [:]
        for page in scene.pages {
            guard page.place.opacity > 0 || !leavesUnseen, let after = changed[page.id], let month = page.month else { continue }
            var unused = PhotoNames()
            // Flow's card shows one page alone, and of a photo across both only that half.
            let mine = page.place.rect, beside = scene.pages.first { $0.spread == page.spread && $0.id != page.id }?.place.rect
            let isAlone = after.isAcross && beside.map { abs(abs($0.minX - mine.minX) - mine.width) > 1 || abs($0.minY - mine.minY) > 1 } ?? true
            for spot in after.spots(at: page.place.rect, side: page.side, month: month, spread: page.spread, number: nil, isHalf: isAlone, names: &unused).photos {
                guard let id = names[spot.photo.id] else { continue }
                var place = spot.place
                place.opacity = page.place.opacity; place.depth = page.place.depth; place.isInWindow = page.place.isInWindow
                placed[id] = PhotoSpot(id: id, photo: spot.photo, home: spot.home, place: place, crop: spot.crop, edge: spot.edge)
            }
        }
        for i in scene.photos.indices {
            let spot = scene.photos[i]
            if let new = placed[spot.id] { scene.photos[i] = new }
            else if case .page(let page) = spot.home, let after = changed[page], !after.placed.contains(where: { $0.id == spot.photo.id }), spot.id != id, let mine = old[id] {
                // Its place was taken: it goes to where the dragged photo came from.
                scene.photos[i] = PhotoSpot(id: spot.id, photo: spot.photo, home: from, place: old[.inGrid(spot.photo.id)]?.place ?? mine.place, crop: from.isLoose ? Crop() : spot.crop)
            }
        }
        return scene
    }
}
