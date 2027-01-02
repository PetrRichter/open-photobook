import AppKit
import BookCore
import SwiftUI

// The contract between the stage and the views. A view (`Placement`) says where everything lies in its own space; the stage draws it,
// moves it there, and finds what is under the pointer.

/// One photo in the space. `copy` tells apart photos that old files hold twice; the cover's photos have copies of their own.
struct PhotoID: Hashable {
    let photo: String; var copy = 0
    /// Live's grid shows a photo that is on a page once more.
    static func inGrid(_ photo: String) -> PhotoID { PhotoID(photo: photo, copy: 1000) }
    var isInGrid: Bool { copy == 1000 }
}

enum Home: Hashable { case page(UUID), loose(Int), cover(Cover.Side) }

/// Where something lies in the space, y pointing down.
struct Place: Equatable {
    var rect: CGRect
    /// Around its middle, in radians.
    var turn = 0.0
    var opacity = 1.0
    var corner = 0.0
    /// 0 lies on the table, 1 is held above it and throws a shadow.
    var lift = 0.0
    /// Things with a higher depth cover the others.
    var depth = 0.0
    /// It keeps its place in the window while the camera moves, as the book does beside Live's grid.
    var isInWindow = false
}

/// Which part of a photo shows: like `Focus`, but relative to the rectangle that is left inside the page.
struct Crop: Equatable {
    var x = 0.5, y = 0.5, zoom = 1.0

    /// The visible part in fractions of the picture.
    func part(of aspect: Double, in size: CGSize) -> CGRect {
        let w = max(size.width, size.height * aspect) * zoom, h = w / aspect
        return CGRect(x: (w - size.width) * x / w, y: (h - size.height) * y / h, width: size.width / w, height: size.height / h)
    }
}

/// What Live's grid draws on a photo; the numbers are opacities. All of it grows with the photo.
struct Mark: Equatable {
    /// A small book: it is in the book.
    var book = 0.0
    /// A frame: it is on the open pages.
    var ring = 0.0
    /// The number of its page, or a plus.
    var badge = 0.0, page: Int?
}

struct PhotoSpot: Equatable, Identifiable {
    let id: PhotoID
    let photo: Photo
    let home: Home
    var place: Place
    var crop = Crop()
    var mark = Mark()
    var edge: Edge?
    /// Paper around a photo that lies over others of its page, as wide as `width` where the photo is.
    struct Edge: Equatable { var width: Double; let paper: Look.Ink, order: Int }
}

struct PageSpot: Equatable, Identifiable {
    enum Side { case left, right, front }
    let id: UUID
    let side: Side
    let paper, ink: Look.Ink
    /// Title, text, notes and the cover's bands, in mm from the page's top left.
    let words: [Cover.Item]
    /// Millimetres across.
    let width: Double
    /// nil is the cover.
    let month: Int?
    /// The spread's id.
    let spread: UUID
    var place: Place
    /// Lies in a book that a turner draws, which throws the shadow for it.
    var isBound = false
    /// The number among its words; nil in a book without them.
    var number: PageNumber?
    var notes: [Note.Drawn] { words.compactMap { if case .note(let note) = $0 { note } else { nil } } }
}

struct LabelSpot: Equatable, Identifiable {
    enum Goal: Equatable { case month(Int), spread(UUID), nothing }
    let id: String
    let text: String
    /// Follows the text, lighter.
    var detail = ""
    var weight = NSFont.Weight.semibold
    /// What a click flies to.
    var goal = Goal.nothing
    /// White, with a soft shadow.
    var isOnPhoto = false
    /// The rectangle's height is the font size; its width is worked out from the text.
    var place: Place
}

/// A round piece of glass over photos that are being looked at.
struct LensSpot: Equatable, Identifiable { let id: Int; var place: Place }

struct StageScene: Equatable {
    var photos: [PhotoSpot] = []
    var pages: [PageSpot] = []
    var labels: [LabelSpot] = []
    var lenses: [LensSpot] = []
    /// How far everything below it fades into the background, 0 to 1.
    var veil = 0.0
    /// Things with a lower depth than this fade under the veil.
    var veilDepth = 2.0
    /// The page a click would use.
    var outline: CGRect?
    /// The colours of this photo, very soft, behind everything in this area.
    var glow: Glow?
    struct Glow: Equatable { let photo: Photo; var rect: CGRect }
    /// Everything there is; the camera stays near it.
    var content = CGRect.zero
    /// How far what passes under the names at the top of the window fades there, 0 to 1.
    var edge = 0.0
    /// The note in the hand: a little above its page.
    var heldNote: UUID?
}

/// What the user looks at and points at. It stays the same when the view changes.
struct Focused: Equatable {
    /// The spread under the eye; its page the tools work on.
    var spread: UUID?
    var page: UUID?
    /// The selected photo.
    var photo: PhotoID?
    /// The spread fills the window, so its tools fit.
    var isClose = false
    var hoveredSpread: UUID?
    /// Book is turned past its last page: closed, with the back up. `spread` is still the last one, but nobody sees it.
    var isAtBack = false
}

/// `around` shows a spread among its neighbours; that is where a view with more overview arrives.
enum Goal: Equatable { case all, month(Int), spread(UUID), around(UUID) }

enum Hit: Equatable { case photo(PhotoSpot), page(PageSpot), label(LabelSpot) }

/// Something on the stage that controls can stick to.
enum Anchor: Hashable { case photo(PhotoID), page(UUID), spread(UUID), loose(Int), label(String)
    /// Something only the view knows: `Placement.rect(of:size:)`.
    case own(String)
}

/// A SwiftUI control that travels with something on the stage.
struct Pin: Identifiable {
    /// `inside` lies on its lower edge and never leaves the window, `top` the same on its upper edge, `end` at its right end, `hint` under what lies there.
    enum Side { case middle, above, below, trailing, inside, top, end, hint }
    let id: String
    let anchor: Anchor
    var side = Side.middle
    var staysInDrag = false
    /// Clicks go through to the stage.
    var isTouchable = true
    /// How far one at the `end` may reach over the right edge of its place, where there is something of its own beside it.
    var room: Anchor?
    /// Called with true while there is only room for an icon.
    let view: (_ isSmall: Bool) -> AnyView
    /// With fewer words, for those at the `end`: all of them have the same form, or some would look like another control.
    var short: (() -> AnyView)?
    var isAtPhoto: Bool { if case .photo = anchor { true } else { false } }
    enum Form { case whole, short, icon }
    func view(_ form: Form) -> AnyView { form == .short ? short?() ?? view(true) : view(form == .icon) }
}

/// Decides where things are, and adds the view's own gestures. `scene` is pure: the same input gives the same answer.
/// It is called for every frame while the camera moves, so whatever does not depend on the camera must be kept from the last call.
@MainActor protocol Placement: AnyObject {
    func scene(_ year: YearBook, loose: [Int: [Photo]], camera: Camera, size: CGSize, focus: Focused) -> StageScene
    /// Where the camera stands to show this; what the goal does not decide stays as it is now.
    func camera(for goal: Goal, _ year: YearBook, loose: [Int: [Photo]], size: CGSize, from now: Camera) -> Camera
    /// The spread in the middle, and whether it fills the window.
    func underTheEye(_ year: YearBook, loose: [Int: [Photo]], camera: Camera, size: CGSize) -> (spread: UUID, isClose: Bool)?
    /// Pulls the camera back to where it may rest, and moves what the view animates itself. Called for every frame until it changes nothing. `isFree` is false while fingers or the pointer hold it.
    func settle(_ camera: Camera, content: CGRect, size: CGSize, isFree: Bool, dt: Double) -> Camera
    /// The spread at this point of the space, if pointing at it should show more of it.
    func spread(at point: CGPoint, camera: Camera) -> UUID?
    /// Where an empty month's "Make Pages" button goes: beside the month's name, never on its photos.
    func makePages(_ month: Int) -> (at: Anchor, side: Pin.Side)
    /// Photos can be picked up here.
    func canDrag(_ camera: Camera, size: CGSize) -> Bool

    func scroll(_ event: NSEvent, at point: CGPoint, stage: Stage)
    func pinch(_ amount: Double, _ phase: NSEvent.Phase, at point: CGPoint, stage: Stage)
    func click(_ hit: Hit?, stage: Stage)
    /// Escape, when nothing is selected or dragged.
    func back(stage: Stage)
    /// The view's own controls, bottom centre next to the view switch.
    func controls(stage: Stage) -> AnyView

    /// The view comes, or goes.
    func appear(on stage: Stage)
    func leave(_ stage: Stage)
    /// The book is another one now; the new scene is about to be made.
    func bookChanged(on stage: Stage)
    /// Where one of the view's own `Anchor.own` is in the window.
    func rect(of own: String, size: CGSize) -> CGRect?
    /// The photo to carry when this one is picked up.
    func pickedUp(_ photo: PhotoSpot, on stage: Stage) -> PhotoSpot
    /// Whether a photo dropped here, beside the pages, leaves its page.
    func takesOff(at point: CGPoint) -> Bool
    /// What a drop here would do, where the view shows no page to drop on.
    func target(of drag: Drag, at point: CGPoint, stage: Stage) -> DropTarget?
    /// Zooming with keys, for views that do not zoom the camera; true when the view has done it.
    func zoomStep(_ amount: Double, stage: Stage) -> Bool
    /// More things for VoiceOver than the book itself, which `VoiceOver` reads in every view.
    func elements(on stage: Stage) -> [(id: String, name: String, rect: CGRect, press: () -> Void)]
    /// A row of its own above the view switch.
    func shelf(stage: Stage) -> AnyView

    /// Called once, before anything shows.
    func join(_ stage: Stage)
    /// Another way than the camera's to show a goal, or to go on by some spreads; true when the view has one.
    func go(to goal: Goal, stage: Stage) -> Bool
    func step(_ step: Int, stage: Stage) -> Bool
    /// A press the view wants for itself, like a page's corner or a divider: true at `.began` takes it, and the rest of it comes here too.
    func press(_ phase: NSEvent.Phase, at point: CGPoint, time: Double, stage: Stage) -> Bool

    // For views that show more than their scene. Views without these need nothing of it.

    /// Moves on what the view plays by itself, for every frame; true while there is more. Also called with 0 when the book has changed, before the
    /// new scene is made. Ask for a new scene with `stage.redraw`.
    func play(_ dt: Double, stage: Stage) -> Bool
    /// The scene with what the view holds back, lifts or carries right now.
    func staged(_ scene: StageScene, stage: Stage) -> StageScene
    /// A click or key ends what plays; true if that was all it was for.
    func skip(_ hit: Hit?, stage: Stage) -> Bool
    /// A drag began. True when the view carries this itself; otherwise a photo or the space is dragged.
    func pickUp(_ hit: Hit?, at point: CGPoint, stage: Stage) -> Bool
    func carry(to point: CGPoint, stage: Stage)
    func putDown(isDropped: Bool, stage: Stage)
    var isCarrying: Bool { get }
    /// The second of two quick clicks; the first one was a `click`.
    func doubleClick(_ hit: Hit?, stage: Stage)
    /// The view's own controls anywhere else in the window.
    func overlay(stage: Stage) -> AnyView
}

extension Placement {
    func spread(at point: CGPoint, camera: Camera) -> UUID? { nil }
    func makePages(_ month: Int) -> (at: Anchor, side: Pin.Side) { (.label("month \(month)"), .trailing) }
    func controls(stage: Stage) -> AnyView { AnyView(EmptyView()) }
    func appear(on stage: Stage) {}
    func leave(_ stage: Stage) {}
    func bookChanged(on stage: Stage) {}
    func rect(of own: String, size: CGSize) -> CGRect? { nil }
    func pickedUp(_ photo: PhotoSpot, on stage: Stage) -> PhotoSpot { photo }
    func takesOff(at point: CGPoint) -> Bool { true }
    func target(of drag: Drag, at point: CGPoint, stage: Stage) -> DropTarget? { nil }
    func zoomStep(_ amount: Double, stage: Stage) -> Bool { false }
    func elements(on stage: Stage) -> [(id: String, name: String, rect: CGRect, press: () -> Void)] { [] }
    func shelf(stage: Stage) -> AnyView { AnyView(EmptyView()) }
    func join(_ stage: Stage) {}
    func go(to goal: Goal, stage: Stage) -> Bool { false }
    func step(_ step: Int, stage: Stage) -> Bool { false }
    func press(_ phase: NSEvent.Phase, at point: CGPoint, time: Double, stage: Stage) -> Bool { false }
    func play(_ dt: Double, stage: Stage) -> Bool { false }
    func staged(_ scene: StageScene, stage: Stage) -> StageScene { scene }
    func skip(_ hit: Hit?, stage: Stage) -> Bool { false }
    func pickUp(_ hit: Hit?, at point: CGPoint, stage: Stage) -> Bool { false }
    func carry(to point: CGPoint, stage: Stage) {}
    func putDown(isDropped: Bool, stage: Stage) {}
    var isCarrying: Bool { false }
    func doubleClick(_ hit: Hit?, stage: Stage) { click(hit, stage: stage) }
    func overlay(stage: Stage) -> AnyView { AnyView(EmptyView()) }
}

/// The four views, from most to least overview.
enum ViewKind: Int, CaseIterable, Identifiable {
    case canvas, flow, live, book
    var id: Int { rawValue }
    var name: String { ["Canvas", "Flow", "Live", "Book"][rawValue] }
    /// What the view is for, in plain words.
    var words: String {
        switch self {
        case .canvas: String(localized: "See everything at once")
        case .flow: String(localized: "One row after the other, to tell the story")
        case .live: String(localized: "All photos beside the open book, to choose from")
        case .book: String(localized: "Turn the pages as in the printed book")
        }
    }
    @MainActor func makePlacement() -> Placement {
        switch self {
        case .canvas: CanvasPlacement()
        case .flow: FlowPlacement()
        case .live: LivePlacement()
        case .book: BookPlacement()
        }
    }
}

// MARK: Building blocks for placements

/// Names photos, and counts those that old files hold twice. Every placement goes through the year in the same order:
/// month by month, its pages, then its loose photos.
struct PhotoNames {
    private var seen: [String: Int] = [:]
    mutating func next(_ id: String) -> PhotoID {
        let copy = seen[id, default: 0]
        seen[id] = copy + 1
        return PhotoID(photo: id, copy: copy)
    }
    static func cover(_ side: Cover.Side, _ id: String) -> PhotoID { PhotoID(photo: id, copy: side == .front ? -1 : -2) }
}

/// The part of a photo that lies inside an area of `inside` mm, drawn into `rect`. Book rounds the height of its pages to whole points, so a photo that goes
/// to the lower edge of the paper ends where `rect` does: no hair of paper shows there.
func placedPhoto(_ placed: Placed, inside: Slot, rect: CGRect) -> (rect: CGRect, crop: Crop) {
    let k = rect.width / inside.width, s = placed.slot
    let x0 = max(s.x, inside.x), y0 = max(s.y, inside.y)
    let w = max(min(s.x + s.width, inside.x + inside.width) - x0, 0), h = max(min(s.y + s.height, inside.y + inside.height) - y0, 0)
    let whole = s.covered(byAspect: placed.photo.aspect, focus: placed.shown)
    let crop = Crop(x: whole.width - w > 0.001 ? (x0 - whole.x) / (whole.width - w) : 0.5,
                    y: whole.height - h > 0.001 ? (y0 - whole.y) / (whole.height - h) : 0.5,
                    zoom: w > 0 && h > 0 ? whole.width / max(w, h * placed.photo.aspect) : 1)
    let top = rect.minY + (y0 - inside.y) * k, isToTheEdge = h > 0 && y0 + h > inside.y + inside.height - 0.001
    return (CGRect(x: rect.minX + (x0 - inside.x) * k, y: top, width: w * k, height: isToTheEdge ? rect.maxY - top : h * k), crop)
}

extension Page {
    /// All of the page, in mm.
    var trimmed: Slot { Slot(x: 0, y: 0, width: PageSize.trim, height: tall) }
    /// This page and its photos at `rect`, which has the page's shape. Photos that wait for their first layout are left out. Ask `Spread.shown` for the page.
    /// A photo across both pages is one spot, the left page's, and reaches over the page beside it. `isHalf`: each page has its part of it, for a picture of one page.
    func spots(at rect: CGRect, side: PageSpot.Side, month: Int, spread: UUID, number: PageNumber?, isHalf: Bool = false, names: inout PhotoNames) -> (page: PageSpot, photos: [PhotoSpot]) {
        let k = rect.width / PageSize.trim, isWhole = isAcross && !isHalf, paper = isWhole ? ground : trimmed
        let room = CGRect(x: rect.minX, y: rect.minY, width: paper.width * k, height: rect.height), mine = isWhole && paper.x < 0 ? [] : placed
        let photos = mine.enumerated().compactMap { i, placed -> PhotoSpot? in
            let id = names.next(placed.id)
            guard placed.slot != .none else { return nil }
            let (inner, crop) = placedPhoto(placed, inside: paper, rect: room)
            return PhotoSpot(id: id, photo: placed.photo, home: .page(self.id), place: Place(rect: inner), crop: crop, edge: edge(of: i) > 0 ? .init(width: edge(of: i) * k, paper: appearance.paper, order: i) : nil)
        }
        return (PageSpot(id: id, side: side, paper: appearance.paper, ink: appearance.ink, words: words(with: number), width: PageSize.trim, month: month, spread: spread, place: Place(rect: rect), number: number), photos)
    }
}

extension YearBook {
    /// The front of the cover at `rect`, which gets the cover's own shape. `isFitted`: it has that shape already, but for a rounding that has to stay.
    func coverSpots(at rect: CGRect, isFitted: Bool = false) -> (page: PageSpot, photos: [PhotoSpot]) {
        let sheet = self.sheet, front = sheet.trimmedFront
        let rect = isFitted ? rect : CGRect(x: rect.minX, y: rect.minY, width: rect.height * front.width / front.height, height: rect.height)
        let words = cover.items(on: sheet).dropFirst().compactMap { item -> Cover.Item? in
            func moved(_ s: Slot) -> Slot { Slot(x: s.x - front.x, y: s.y - front.y, width: s.width, height: s.height) }
            switch item {
            case .paper(let slot): guard slot.x >= sheet.front.x else { return nil }
                let s = moved(slot), x = max(s.x, 0), y = max(s.y, 0)  // without what is trimmed off
                return .paper(Slot(x: x, y: y, width: min(s.x + s.width, front.width) - x, height: min(s.y + s.height, front.height) - y))
            case .text(let string, let font, let size, let slot, let turned):
                return slot.x >= sheet.front.x ? .text(string, font: font, size: size, moved(slot), turned: turned) : nil
            case .line(let slot, let ink): return .line(moved(slot), ink: ink)
            case .photo, .note: return nil
            }
        }
        let id = spreads[0].id
        var photos: [PhotoSpot] = []
        if let placed = cover.placed(.front, on: sheet) {
            let (inner, crop) = placedPhoto(placed, inside: front, rect: rect)
            photos = [PhotoSpot(id: PhotoNames.cover(.front, placed.id), photo: placed.photo, home: .cover(.front), place: Place(rect: inner), crop: crop)]
        }
        return (PageSpot(id: id, side: .front, paper: cover.look.paper, ink: cover.look.ink, words: Array(words), width: front.width, month: nil, spread: id, place: Place(rect: rect)), photos)
    }
}

extension Spread {
    /// The time between this photo and the nearest one on these pages.
    func gap(to photo: Photo) -> TimeInterval {
        [left, right].compactMap { $0 }.flatMap(\.placed).map { abs($0.photo.date.timeIntervalSince(photo.date)) }.min() ?? .infinity
    }
    /// The ids of the photos taken closest to those on these pages, at most `count`.
    func nearest(_ count: Int, of photos: [Photo]) -> Set<String> {
        if photos.count <= count { return Set(photos.map(\.id)) }
        let gaps = photos.map { (id: $0.id, gap: gap(to: $0)) }
        return Set(gaps.sorted { ($0.gap, $0.id) < ($1.gap, $1.id) }.prefix(count).map(\.id))
    }
}

/// Always the same number between 0 and 1 for the same text, so loose photos keep their places.
func steady(_ text: String, _ salt: UInt64 = 0) -> Double {
    var hash: UInt64 = 0xcbf29ce484222325 ^ (salt &* 0x9E3779B97F4A7C15)
    for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
    hash ^= hash >> 31; hash &*= 0xBF58476D1CE4E5B9; hash ^= hash >> 29
    return Double(hash >> 11) / Double(1 << 53)
}

func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
func smooth(_ t: Double) -> Double { let t = min(max(t, 0), 1); return t * t * (3 - 2 * t) }
func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { max(lo, min(hi, x)) }
extension CGRect {
    var middle: CGPoint { CGPoint(x: midX, y: midY) }
    func scaled(_ k: Double) -> CGRect { insetBy(dx: width * (1 - k) / 2, dy: height * (1 - k) / 2) }
}
