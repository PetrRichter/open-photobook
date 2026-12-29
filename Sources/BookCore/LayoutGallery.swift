#if DEBUG || CHECKS
import Foundation

/// The same pages every time, for looking at what the automatic layout makes of them (`./check.sh Gallery`) and for the test of what always
/// holds for them. Laid out by the calls a book makes. The app itself is built without this file.
public struct GalleryPage: Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case plain
        /// With a title, a text and one photo that has a caption.
        case words
        /// The last photo is one: without that it would rarely get a large place.
        case favourite
    }
    public typealias Size = (width: Int, height: Int)

    public let product: PrintProduct
    public let mix: String, kind: Kind
    /// Not laid out yet.
    public let page: Page
    public var count: Int { page.placed.count }
    public var favourite: Int? { kind == .favourite ? count - 1 : nil }
    /// Then only the cuts decide how large each one gets, not its shape.
    public var isAlike: Bool { Set(page.placed.map(\.photo.aspect)).count == 1 }

    /// One product for each shape of a page, in the order of their names.
    public static let products: [PrintProduct] = [.saal28x19, .saal21x28, .saal28]
    public static let counts = 1...12

    /// What is on the page, by how many photos it has.
    public struct Mix: Sendable {
        public let name: String
        public let sizes: @Sendable (Int) -> [Size]
    }
    private static let across = (4000, 3000), upright = (3000, 4000)
    /// Phone photos, across and upright, with one of another shape in the middle.
    private static func one(_ size: Size) -> @Sendable (Int) -> [Size] {
        { count in (0..<count).map { $0 == (count - 1) / 2 ? size : [across, upright, upright][$0 % 3] } }
    }
    public static let mixes = [
        Mix(name: "4:3") { count in (0..<count).map { _ in across } },
        Mix(name: "3:4") { count in (0..<count).map { _ in upright } },
        Mix(name: "3:2 and 2:3") { count in (0..<count).map { [(3000, 2000), (2000, 3000), (2000, 3000), (3000, 2000), (3000, 2000), (2000, 3000)][$0 % 6] } },
        Mix(name: "one panorama", sizes: one((8000, 2000))),
        Mix(name: "squares") { count in (0..<count).map { [(3000, 3000), across, (3000, 3000), upright][$0 % 4] } },
        Mix(name: "one 16:9", sizes: one((3840, 2160))),
    ]
    /// Photos in the order they were taken, page after page: a page of one, the next two, the next three and so on, from two places in the row.
    public static func real(_ photos: [Size]) -> [Mix] {
        if photos.isEmpty { return [] }
        return (0..<2).map { part in
            Mix(name: "real \(part + 1)") { count in (0..<count).map { photos[(part * photos.count / 2 + count * (count - 1) / 2 + $0) % photos.count] } }
        }
    }

    /// nil for one favourite alone, which is a page like any other.
    public init?(_ product: PrintProduct, _ mix: Mix, _ kind: Kind, count: Int) {
        if kind == .favourite, count < 2 { return nil }
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        var page = Page(photos: mix.sizes(count).enumerated().map { Photo(id: "\($0.offset)", width: $0.element.width, height: $0.element.height, date: start + Double($0.offset) * 60) })
        page.height = PrintFormat(product).pageHeight
        if kind == .words {
            page.title = "Three Days by the Sea"
            page.text = "We came for one night and stayed for three. In the mornings the harbour was ours alone, in the evenings we shared it with the whole town."
            page.placed[min(1, count - 1)].caption = "The last boat of the day"
        }
        self.product = product; self.mix = mix.name; self.kind = kind; self.page = page
    }

    public func laidOut(by layouter: PageLayouter) async throws -> Page {
        try await page.laidOut(by: layouter, favourites: Set(favourite.map { [page.placed[$0].id] } ?? []))
    }
}

/// What can be measured on a page with its layout.
extension Page {
    /// How much paper each photo takes, in mm².
    public var sizes: [Double] { placed.map { $0.slot.width * $0.slot.height } }
    /// The part of the paper that photos cover.
    public var covered: Double { sizes.reduce(0, +) / (PageSize.trim * tall) }
    /// How many times larger the largest photo is than the smallest.
    public var unevenness: Double { sizes.isEmpty ? 1 : sizes.max()! / sizes.min()! }
    /// The shortest side of a photo, in mm.
    public var shortestSide: Double { placed.map { min($0.slot.width, $0.slot.height) }.min() ?? 0 }
    public var isInsidePaper: Bool {
        let e = 1e-6
        return placed.allSatisfy { $0.slot.x > -e && $0.slot.y > -e && $0.slot.x + $0.slot.width < PageSize.trim + e && $0.slot.y + $0.slot.height < tall + e }
    }
    public var hasOverlaps: Bool { placed.indices.contains { i in placed[..<i].contains { $0.slot.touches(placed[i].slot) } } }
    /// Seven times between the photos of a full page is what `AutomaticLayout` in the tests allows. Under a text, or with very few photos, one that
    /// is of another shape than the others may be smaller, but nowhere so small that it looks like a mistake; measured on some 9000 pages.
    public var hasTinyPhotos: Bool { shortestSide < 15 || unevenness > (placed.count >= 5 && text.isEmpty ? 7 : 12) }
    /// Every other photo is larger.
    public func isSmallest(_ i: Int) -> Bool { sizes.enumerated().allSatisfy { $0.offset == i || $0.element > sizes[i] * 1.001 } }
}
#endif
