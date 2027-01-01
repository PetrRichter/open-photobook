import CoreGraphics
import Foundation

/// The box around what matters in a photo, in parts of its width and height from the top left. It is kept with the photo's place in the book,
/// so that nothing has to be looked at again.
public struct PhotoSubject: Codable, Hashable, Sendable {
    public let x, y, width, height: Double
    /// Faces, or else only the part of the photo that draws the eye.
    public let hasFaces: Bool

    public init(x: Double, y: Double, width: Double, height: Double, hasFaces: Bool) {
        // Four digits are enough, and keep the files small.
        func short(_ value: Double) -> Double { (min(max(value, 0), 1) * 10_000).rounded() / 10_000 }
        self.x = short(x); self.y = short(y); self.hasFaces = hasFaces
        self.width = short(min(width, 1 - x)); self.height = short(min(height, 1 - y))
    }

    /// Around all faces but the small ones, which are strangers further away; without faces, around what draws the eye. nil when there is neither.
    public init?(faces: [CGRect], salient: [CGRect] = []) {
        let largest = faces.map(\.height).max() ?? 0, whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        let boxes = (faces.isEmpty ? salient : faces.filter { $0.height >= largest * 0.4 }).map { $0.intersection(whole) }.filter { !$0.isEmpty }
        guard let first = boxes.first else { return nil }
        let all = boxes.dropFirst().reduce(first) { $0.union($1) }
        self.init(x: all.minX, y: all.minY, width: all.width, height: all.height, hasFaces: !faces.isEmpty)
    }
}

extension Slot {
    /// The visible part of a photo of this shape that has its subject in the middle, or as near to it as the photo's edges allow.
    /// `clear` is what is left of the slot when the paper is cut.
    func focus(on subject: PhotoSubject?, aspect: Double, zoom: Double = 1, clear: Slot? = nil) -> Focus {
        guard let subject, width > 0, height > 0 else { return Focus(x: 0.5, y: 0.5, zoom: zoom) }
        let whole = covered(byAspect: aspect, focus: Focus(x: 0.5, y: 0.5, zoom: zoom)), clear = clear ?? self
        func part(_ middle: Double, _ length: Double, _ frame: Double, _ goal: Double) -> Double {
            let room = length - frame
            return room > 0.01 ? (middle * length - goal) / room : 0.5
        }
        return Focus(x: part(subject.x + subject.width / 2, whole.width, width, clear.x - x + clear.width / 2),
                     y: part(subject.y + subject.height / 2, whole.height, height, clear.y - y + clear.height / 2), zoom: zoom)
    }
    /// The same for a photo that lies across both pages: the subject comes to the middle of one of them, the one with the shorter way. nil when
    /// the photo has no room to move it off the fold. `paper` is what is left when it is cut.
    func focus(besideFoldFor subject: PhotoSubject, aspect: Double, zoom: Double = 1, on paper: Slot? = nil) -> Focus? {
        guard isAcross else { return nil }
        let clear = paper.map(inside) ?? self
        return [clear.x, fold].map { focus(on: subject, aspect: aspect, zoom: zoom, clear: Slot(x: $0, y: clear.y, width: clear.width / 2, height: clear.height)) }.filter { new in
            let box = box(of: subject, aspect: aspect, focus: new)
            return !box.isOver(fold) && box.x > clear.x - 0.5 && box.x + box.width < clear.x + clear.width + 0.5
        }.min { abs($0.x - 0.5) < abs($1.x - 0.5) }
    }
    /// Where the subject of a photo in this place lies.
    fileprivate func box(of subject: PhotoSubject, aspect: Double, focus: Focus?) -> Slot {
        let whole = covered(byAspect: aspect, focus: focus)
        return Slot(x: whole.x + subject.x * whole.width, y: whole.y + subject.y * whole.height, width: subject.width * whole.width, height: subject.height * whole.height)
    }
    fileprivate func isOver(_ fold: Double) -> Bool { x < fold - 0.5 && x + width > fold + 0.5 }
    fileprivate func inside(_ s: Slot) -> Slot {
        let left = max(x, s.x), top = max(y, s.y)
        return Slot(x: left, y: top, width: min(x + width, s.x + s.width) - left, height: min(y + height, s.y + s.height) - top)
    }
}

extension Placed {
    /// The part that shows: chosen by hand, or else the one around the photo's subject. nil shows the middle. Draw this one, never `focus`.
    public var shown: Focus? { focus ?? subject.map { slot.focus(besideFoldFor: $0, aspect: photo.aspect) ?? slot.focus(on: $0, aspect: photo.aspect) } }

    /// A face goes over the edge of its place, or of the paper once that is cut.
    func cutsFace(on paper: Slot) -> Bool {
        guard let subject, subject.hasFaces, slot != .none else { return false }
        let whole = slot.covered(byAspect: photo.aspect, focus: shown), clear = slot.inside(paper), little = 0.5
        let left = whole.x + subject.x * whole.width, top = whole.y + subject.y * whole.height
        return left < clear.x - little || left + subject.width * whole.width > clear.x + clear.width + little
            || top < clear.y - little || top + subject.height * whole.height > clear.y + clear.height + little
    }
    /// A face lies under what is drawn over the photo there, such as the title of a cover.
    func hasFace(under area: Slot) -> Bool {
        guard let subject, subject.hasFaces, slot != .none else { return false }
        return slot.box(of: subject, aspect: photo.aspect, focus: shown).grown(-0.5).touches(area)
    }
    /// The visible part that shows the faces whole, zoomed in as far as now or, if need be, less. nil when there is none.
    func showingFaces(on paper: Slot) -> Focus? {
        var new = self
        for zoom in Array(stride(from: focus?.zoom ?? 1, to: 1, by: -0.1)) + [1] {
            new.focus = slot.focus(on: subject, aspect: photo.aspect, zoom: zoom, clear: slot.inside(paper))
            if !new.cutsFace(on: paper) { return new.focus }
        }
        return nil
    }

    /// A photo across both pages has a face in the fold, or else the one thing that draws the eye. What is wider than a page has to be there.
    var liesOnFold: Bool {
        guard slot.isAcross, let subject else { return false }
        let box = slot.box(of: subject, aspect: photo.aspect, focus: shown)
        return box.isOver(slot.fold) && (subject.hasFaces || box.width < slot.width / 2)
    }
    /// The visible part that has it on one page: zoomed in as far as now, or less, or else a little more as long as `least` dpi are left. nil when there is none.
    func besideFold(on paper: Slot, least: Double) -> Focus? {
        guard let subject else { return nil }
        let now = focus?.zoom ?? 1, more = stride(from: now + 0.1, through: now + 0.5, by: 0.1).filter { $0 <= 4 && dpi * now / $0 >= least }
        for zoom in Array(stride(from: now, to: 1, by: -0.1)) + [1] + more {
            var new = self
            new.focus = slot.focus(besideFoldFor: subject, aspect: photo.aspect, zoom: zoom, on: paper)
            if new.focus != nil, !new.cutsFace(on: paper) { return new.focus }
        }
        return nil
    }
}

extension Page {
    /// Tells a photo without a subject what it shows.
    public mutating func see(_ subject: PhotoSubject, in photoID: String) {
        for i in placed.indices where placed[i].id == photoID && placed[i].subject == nil { placed[i].subject = subject }
    }
}

extension Cover {
    func picture(on side: Side) -> Picture? { switch side { case .front: front; case .back: back; case .spine: nil } }
    public mutating func see(_ subject: PhotoSubject, on side: Side) {
        switch side {
        case .front: if front?.subject == nil { front?.subject = subject }
        case .back: if back?.subject == nil { back?.subject = subject }
        case .spine: break
        }
    }
}

extension YearBook {
    /// Where a photo lies that may be cropped.
    public enum Seat: Hashable, Sendable {
        case page(Photo), cover(Cover.Side, Photo)
        public var photo: Photo { switch self { case .page(let photo), .cover(_, let photo): photo } }
    }

    /// Photos whose subject is not known here and that an edit put where they may be cropped, or whose crop it changed. An automatic page shows them
    /// whole. All others stay as they are: a book from before there were subjects does not change by itself.
    public func unseen(since old: YearBook) -> Set<Seat> {
        var found: Set<Seat> = []
        let changed = months.filter { month in month != old.month(month.month) && month.pages.contains { $0.placed.contains { $0.subject == nil } } }.flatMap(\.pages)
        if !changed.isEmpty {
            let before = old.places
            for page in changed {
                for placed in page.placed where placed.subject == nil && (page.template != nil || page.across != nil || placed.isCropped) {
                    if let was = before[placed.id], was.placed.subject == nil, placed.lies(on: page, as: was) { continue }
                    found.insert(.page(placed.photo))
                }
            }
        }
        if cover == old.cover || unreadable.contains(.cover) { return found }
        for side in [Cover.Side.front, .back] {
            guard let picture = cover.picture(on: side), picture.subject == nil else { continue }
            if let was = old.cover.picture(on: side), was.subject == nil, coverIsCropped(as: old, on: side) { continue }
            found.insert(.cover(side, picture.photo))
        }
        return found
    }

    private var places: [String: (page: Page, placed: Placed)] {
        var all: [String: (page: Page, placed: Placed)] = [:]
        for page in months.flatMap(\.pages) { for placed in page.placed { all[placed.id] = (page, placed) } }
        return all
    }
    private func coverIsCropped(as old: YearBook, on side: Cover.Side) -> Bool {
        let a = cover.picture(on: side), b = old.cover.picture(on: side)
        return a?.photo.id == b?.photo.id && a?.focus == b?.focus && old.tall == tall && (side == .back || (old.cover.design, old.cover.titlePlace) == (cover.design, cover.titlePlace))
    }

    /// Those of them that are cropped now and whose subject is still not known. Ask when the pages have their layout. One across both pages always counts:
    /// its place on its own page says nothing of how it shows, and even an uncropped one may have a face in the fold.
    public func cropped(_ seats: Set<Seat>) -> Set<Seat> {
        if seats.isEmpty { return [] }
        let places = places, sheet = sheet
        return seats.filter { seat in
            switch seat {
            case .page(let photo): places[photo.id].map { $0.placed.subject == nil && ($0.placed.slot != .none && $0.placed.isCropped || $0.page.across != nil && isAcross($0.page.id)) } ?? false
            case .cover(let side, let photo): cover.placed(side, on: sheet).map { $0.id == photo.id && $0.subject == nil && $0.isCropped } ?? false
            }
        }
    }

    /// An undo brings back an older book, but not that a photo had not been looked at yet: those that lie as they do in `now` keep their subject.
    public mutating func keepSubjects(of now: YearBook) {
        let places = now.places
        for m in months.indices where months[m] != now.month(months[m].month) {
            for p in months[m].pages.indices {
                let page = months[m].pages[p]
                for (i, placed) in page.placed.enumerated() where placed.subject == nil {
                    if let known = places[placed.id], let subject = known.placed.subject, placed.lies(on: page, as: known) { months[m].pages[p].placed[i].subject = subject }
                }
            }
        }
        for side in [Cover.Side.front, .back] { if let subject = now.cover.picture(on: side)?.subject, coverIsCropped(as: now, on: side) { cover.see(subject, on: side) } }
    }

    /// Whether this is still the book `old` was. What was found out about its photos meanwhile, in the background, changes nothing a person did.
    public func isLike(_ old: YearBook) -> Bool {
        var old = old
        old.keepSubjects(of: self)
        return old == self
    }

    /// Tells these photos what they show, and returns what has to be saved. A visible part chosen by hand stays.
    @discardableResult
    public mutating func see(_ subjects: [Seat: PhotoSubject]) -> Set<YearPart> {
        let old = self
        var onPages: [String: PhotoSubject] = [:]
        for (seat, subject) in subjects {
            switch seat {
            case .page(let photo): onPages[photo.id] = subject
            case .cover(let side, let photo): if cover.picture(on: side)?.photo.id == photo.id, !unreadable.contains(.cover) { cover.see(subject, on: side) }
            }
        }
        if !onPages.isEmpty {
            for m in months.indices {
                for p in months[m].pages.indices {
                    for i in months[m].pages[p].placed.indices where months[m].pages[p].placed[i].subject == nil {
                        if let subject = onPages[months[m].pages[p].placed[i].id] { months[m].pages[p].placed[i].subject = subject }
                    }
                }
            }
        }
        return subjects.isEmpty ? [] : changes(since: old)
    }

    /// What the book already knows of a photo.
    public func subject(of photoID: String) -> PhotoSubject? {
        for book in months { for page in book.pages { for placed in page.placed where placed.id == photoID { if let subject = placed.subject { return subject } } } }
        return [cover.front, cover.back].compactMap { $0 }.first(where: { $0.photo.id == photoID && $0.subject != nil })?.subject
    }
}

private extension Placed {
    /// Cropped in the same way as there.
    func lies(on page: Page, as other: (page: Page, placed: Placed)) -> Bool {
        other.placed.focus == focus && other.page.template == page.template && other.page.border == page.border && other.page.height == page.height && other.page.across == page.across && other.placed.slot.isShaped(like: slot)
    }
}

private extension Slot {
    /// One that waits for its first layout has no shape yet.
    func isShaped(like other: Slot) -> Bool {
        if self == .none || other == .none { return true }
        return abs(width * other.height - other.width * height) <= 0.02 * width * other.height
    }
}
