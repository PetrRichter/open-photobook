import Foundation

/// A book that a printer makes. Every number is the printer's own; docs/research.md says from which page and day.
/// What a printer does not publish is never estimated: such a product has no `side` and no `covers`, and the app asks for `TemplateSizes`.
public struct PrintProduct: Hashable, Identifiable, Sendable {
    /// Saved with the book, so it never changes.
    public let id: String
    public let printer, name: String
    /// What to choose at the printer, and what to know about it.
    public let choice, note: String
    /// A finished page is this many mm wide and high; nil when the printer does not say.
    public let side: Double?
    /// The size in the product's name, in mm. Only good for telling whether a number that was typed in can be right.
    let nominal: Double
    /// Around the pages.
    let bleed: Double
    /// As the printer counts, with `emptyPages`.
    public let pageCounts: ClosedRange<Int>, step: Int
    /// True: each sheet of the file is a double page, and page 1 is the inside of the front cover.
    /// False: each sheet is one page, the first is a right page and the last a left one.
    let hasSpreads: Bool
    /// In points.
    let smallestSans, smallestSerif: Double
    let covers: CoverTable?
    /// By region; "" is for all others.
    let shops: [String: Shop]

    public struct Shop: Hashable, Sendable {
        public let upload: URL
        /// Where the printer explains its own templates.
        public var template: URL?
    }
    /// How large the cover's file is for how many pages.
    struct CoverTable: Hashable, Sendable {
        /// Of one unit in the table.
        let mm: Double
        let height, bleedX, bleedY: Int
        /// From this many pages on: width, spine and fold.
        let rows: [[Int]]
    }

    /// In a book of single pages the first is on the right. An empty one before and one after ours keeps our double pages together.
    public var emptyPages: Int { hasSpreads ? 0 : 2 }
    /// As the app counts.
    public var ownPages: ClosedRange<Int> { pageCounts.lowerBound - emptyPages...pageCounts.upperBound - emptyPages }
    public func shop(in region: String?) -> Shop { shops[region ?? ""] ?? shops[""]! }
    /// Whether the numbers can be this product's: typed in mm, without bleed, each in its field.
    public func takes(_ sizes: TemplateSizes) -> Bool {
        let s = sizes.side
        return (nominal * 0.9...nominal * 1.1).contains(s) && (3...100).contains(sizes.spine) && Self.coverBleeds.contains(sizes.coverBleed)
            && (s * 1.9...s * 2.2).contains(sizes.coverWidth - sizes.spine) && (s * 0.95...s * 1.1).contains(sizes.coverHeight)
    }
    /// "10 bis 15 Millimeter", says CEWE's guide, depending on the product.
    static let coverBleeds = 10.0...15.0
}

/// What the printer's own template shows for a book of this many pages, in mm, without bleed.
public struct TemplateSizes: Codable, Hashable, Sendable {
    /// As the app counts. With other pages the spine is another one.
    public var pages: Int
    public var side, coverWidth, coverHeight, spine, coverBleed: Double
    public init(pages: Int, side: Double, coverWidth: Double, coverHeight: Double, spine: Double, coverBleed: Double) {
        self.pages = pages; self.side = side; self.coverWidth = coverWidth; self.coverHeight = coverHeight; self.spine = spine; self.coverBleed = coverBleed
    }
}

/// The product a book is made for, with everything known about its sizes. In the app every page is `PageSize.trim` wide, whatever is printed;
/// only the files are `scale` times as large.
public struct PrintFormat: Hashable, Sendable {
    public let product: PrintProduct
    public let sizes: TemplateSizes?
    public init(_ product: PrintProduct, sizes: TemplateSizes? = nil) { self.product = product; self.sizes = sizes }

    public var scale: Double { (product.side ?? sizes?.side ?? product.nominal) / PageSize.trim }
    /// The printer does not publish them, and nobody has typed them in for this many pages yet.
    public func lacksSizes(pages: Int) -> Bool { product.side == nil && sizes?.pages != pages }
}

extension Cover {
    public var format: PrintFormat {
        let product = PrintProduct.all.first { $0.id == self.product } ?? .saal28
        return PrintFormat(product, sizes: template.flatMap { product.side == nil && product.takes($0) ? $0 : nil })
    }
}

extension PrintProduct {
    public static let all = [saal28, saal19, ceweXL, ceweSquare]

    private static let saal = ["": Shop(upload: URL(string: "https://www.saal-digital.eu/photo-book/professional-zone/")!)]
    private static let saalNote = "HighEnd print, padded and special covers differ."

    /// The size the app was made for. Pixels at 300 dpi.
    public static let saal28 = PrintProduct(
        id: "saal-28x28", printer: "Saal", name: "28 x 28 cm",
        choice: "hardcover 28x28, unpadded, photo cover, glossy, matte or silk photo paper", note: saalNote,
        side: PageSize.trim, nominal: 280, bleed: PageSize.bleed, pageCounts: 26...160, step: 2, hasSpreads: true, smallestSans: 8, smallestSerif: 10,
        covers: CoverTable(mm: 25.4 / 300, height: 3402, bleedX: 110, bleedY: 83, rows: [
            [26, 6833, 142, 106], [32, 6833, 154, 106], [34, 6848, 154, 106], [38, 6848, 165, 106], [42, 6868, 165, 106], [44, 6868, 177, 106],
            [50, 6868, 189, 106], [52, 6880, 189, 106], [56, 6880, 213, 130], [58, 6891, 213, 130], [62, 6891, 224, 130], [64, 6902, 224, 130],
            [68, 6902, 236, 130], [70, 6914, 236, 130], [74, 6914, 248, 130], [76, 6926, 248, 130], [80, 6926, 260, 130], [82, 6938, 260, 130],
            [86, 6938, 283, 154], [88, 6946, 283, 154], [92, 6958, 295, 154], [98, 6966, 307, 154], [104, 6974, 319, 154], [110, 6983, 331, 154],
            [116, 6991, 343, 177], [122, 6999, 354, 177], [128, 7007, 366, 177], [134, 7016, 378, 177], [140, 7048, 390, 177], [142, 7052, 390, 177],
            [144, 7057, 390, 177], [146, 7070, 402, 201], [148, 7075, 402, 201], [150, 7080, 402, 201], [152, 7093, 413, 201], [154, 7097, 413, 201],
            [156, 7102, 413, 201], [158, 7115, 425, 201], [160, 7120, 425, 201]]),
        shops: saal)

    /// Tenths of a mm, as in the links to Saal's own templates in the same table.
    public static let saal19 = PrintProduct(
        id: "saal-19x19", printer: "Saal", name: "19 x 19 cm",
        choice: "hardcover 19x19, unpadded, photo cover, glossy, matte or silk photo paper", note: saalNote,
        side: 188, nominal: 190, bleed: 3, pageCounts: 26...130, step: 2, hasSpreads: true, smallestSans: 8, smallestSerif: 10,
        covers: CoverTable(mm: 0.1, height: 2060, bleedX: 102, bleedY: 70, rows: [
            [26, 4144, 120, 90], [32, 4144, 130, 90], [34, 4158, 130, 90], [38, 4158, 140, 90], [42, 4164, 140, 90], [44, 4164, 150, 90],
            [46, 4171, 150, 90], [50, 4181, 160, 90], [56, 4194, 170, 110], [62, 4194, 180, 110], [64, 4204, 180, 110], [68, 4204, 190, 110],
            [70, 4214, 190, 110], [74, 4214, 200, 110], [76, 4224, 200, 110], [80, 4224, 210, 110], [82, 4234, 210, 110], [86, 4234, 240, 130],
            [88, 4240, 240, 130], [92, 4240, 250, 130], [94, 4251, 250, 130], [98, 4258, 260, 130], [104, 4265, 270, 130], [110, 4272, 280, 130],
            [116, 4279, 290, 150], [122, 4286, 300, 150], [128, 4293, 310, 150]]),
        shops: saal)

    /// What CEWE says about all its hardcovers. The largest book depends on the paper; 202 pages is the most.
    private static func cewe(_ id: String, _ name: String, _ product: String, _ nominal: Double) -> PrintProduct {
        PrintProduct(
            id: id, printer: "CEWE", name: name,
            choice: "CEWE PHOTOBOOK \(product), hardcover, with the paper and the number of pages of your template",
            note: "The file has an empty page at the start and at the end, so your double pages stay together.",
            side: nil, nominal: nominal, bleed: 3, pageCounts: 26...202, step: 8, hasSpreads: false, smallestSans: 6, smallestSerif: 6, covers: nil,
            shops: ["": Shop(upload: URL(string: "https://www.cewe.de/cewe-fotobuch-von-pdf-konfigurator.html")!,
                             template: URL(string: "https://www.cewe.de/cewe-fotobuch-von-pdf-bestellen.html")!),
                    "CH": Shop(upload: URL(string: "https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-konfigurator.html")!,
                               template: URL(string: "https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-bestellen.html")!),
                    "GB": Shop(upload: URL(string: "https://www.cewe.co.uk/photo-books/photobook-from-pdf.html")!,
                               template: URL(string: "https://www.cewe.co.uk/pdf2book.html")!)])
    }
    public static let ceweXL = cewe("cewe-xl", "30 x 30 cm", "XL Square", 300)
    public static let ceweSquare = cewe("cewe-square", "21 x 21 cm", "Square", 210)
}
