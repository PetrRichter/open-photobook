import Foundation

/// A book that a printer makes. Every number is the printer's own; docs/research.md says from which page and day.
/// What a printer does not publish is never estimated: such a product has no `side` and no `covers`, and the app asks for `TemplateSizes`.
public struct PrintProduct: Hashable, Identifiable, Sendable {
    /// Saved with the book, so it never changes.
    public let id: String
    public let printer, name: String
    /// What to choose at the printer, and what to know about it.
    public let choice, note: String
    /// A finished page is this many mm wide, a square one also high; nil when the printer does not say.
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
    /// False: the edge of a single page that goes into the binding ends where the page ends, and only the other three have bleed.
    /// Page 1 of the file, a right page, then has its bleed on the right, page 2 on the left.
    let bleedsAtFold: Bool
    /// In points.
    let smallestSans, smallestSerif: Double
    let covers: CoverTable?
    /// By region; "" is for all others.
    let shops: [String: Shop]
    /// How high a page is that is not square, and how high its name says; nil for a square one.
    var high: Double? = nil, nominalHigh: Double? = nil

    public enum Shape: String, CaseIterable, Sendable { case square, landscape, portrait }
    public var shape: Shape { nominalHigh.map { $0 < nominal ? .landscape : .portrait } ?? .square }
    /// The same printer's first book of this shape.
    public func other(_ shape: Shape) -> PrintProduct? { shape == self.shape ? self : Self.all.first { $0.printer == printer && $0.shape == shape } }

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
        let s = sizes.side, h = sizes.height ?? s
        return (nominal * 0.9...nominal * 1.1).contains(s) && (nominalHigh.map { ($0 * 0.9...$0 * 1.1).contains(h) } ?? (sizes.height == nil)) && (3...100).contains(sizes.spine) && Self.coverBleeds.contains(sizes.coverBleed)
            && (s * 1.9...s * 2.2).contains(sizes.coverWidth - sizes.spine) && (h * 0.95...h * 1.1).contains(sizes.coverHeight)
    }
    /// "10 bis 15 Millimeter", says CEWE's guide, depending on the product.
    static let coverBleeds = 10.0...15.0
}

/// What the printer's own template shows for a book of this many pages, in mm, without bleed.
public struct TemplateSizes: Codable, Hashable, Sendable {
    /// As the app counts. With other pages the spine is another one.
    public var pages: Int
    public var side, coverWidth, coverHeight, spine, coverBleed: Double
    /// Of a page that is not square; `side` is its width.
    public var height: Double?
    public init(pages: Int, side: Double, height: Double? = nil, coverWidth: Double, coverHeight: Double, spine: Double, coverBleed: Double) {
        self.pages = pages; self.side = side; self.height = height; self.coverWidth = coverWidth; self.coverHeight = coverHeight; self.spine = spine; self.coverBleed = coverBleed
    }
}

/// The product a book is made for, with everything known about its sizes. In the app every page is `PageSize.trim` wide, whatever is printed;
/// only the files are `scale` times as large. How high a page is follows the product's shape.
public struct PrintFormat: Hashable, Sendable {
    public let product: PrintProduct
    public let sizes: TemplateSizes?
    public init(_ product: PrintProduct, sizes: TemplateSizes? = nil) { self.product = product; self.sizes = sizes }

    public var scale: Double { (product.side ?? sizes?.side ?? product.nominal) / PageSize.trim }
    /// In the app's mm; nil for a square page.
    public var pageHeight: Double? {
        guard let named = product.nominalHigh else { return nil }
        if let wide = product.side, let high = product.high { return high / wide * PageSize.trim }
        if let sizes, let high = sizes.height { return high / sizes.side * PageSize.trim }
        return named / product.nominal * PageSize.trim
    }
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
    public static let all = [saal28, saal19, saal28x19, saal21x28, ceweXL, ceweSquare, ceweLandscape, cewePortrait]

    private static let saal = ["": Shop(upload: URL(string: "https://www.saal-digital.eu/photo-book/professional-zone/")!)]
    private static let saalNote = String(localized: "HighEnd print, padded and special covers differ.")
    private static func saalChoice(_ size: String) -> String { String(localized: "hardcover \(size), unpadded, photo cover, glossy, matte or silk photo paper") }

    /// The size the app was made for. Pixels at 300 dpi.
    public static let saal28 = PrintProduct(
        id: "saal-28x28", printer: "Saal", name: "28 x 28 cm",
        choice: saalChoice("28x28"), note: saalNote,
        side: PageSize.trim, nominal: 280, bleed: PageSize.bleed, pageCounts: 26...160, step: 2, hasSpreads: true, bleedsAtFold: true, smallestSans: 8, smallestSerif: 10,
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
        choice: saalChoice("19x19"), note: saalNote,
        side: 188, nominal: 190, bleed: 3, pageCounts: 26...130, step: 2, hasSpreads: true, bleedsAtFold: true, smallestSans: 8, smallestSerif: 10,
        covers: CoverTable(mm: 0.1, height: 2060, bleedX: 102, bleedY: 70, rows: [
            [26, 4144, 120, 90], [32, 4144, 130, 90], [34, 4158, 130, 90], [38, 4158, 140, 90], [42, 4164, 140, 90], [44, 4164, 150, 90],
            [46, 4171, 150, 90], [50, 4181, 160, 90], [56, 4194, 170, 110], [62, 4194, 180, 110], [64, 4204, 180, 110], [68, 4204, 190, 110],
            [70, 4214, 190, 110], [74, 4214, 200, 110], [76, 4224, 200, 110], [80, 4224, 210, 110], [82, 4234, 210, 110], [86, 4234, 240, 130],
            [88, 4240, 240, 130], [92, 4240, 250, 130], [94, 4251, 250, 130], [98, 4258, 260, 130], [104, 4265, 270, 130], [110, 4272, 280, 130],
            [116, 4279, 290, 150], [122, 4286, 300, 150], [128, 4293, 310, 150]]),
        shops: saal)

    public static let saal28x19 = PrintProduct(
        id: "saal-28x19", printer: "Saal", name: "28 x 19 cm",
        choice: saalChoice("28x19"), note: saalNote,
        side: 280, nominal: 280, bleed: 3, pageCounts: 26...160, step: 2, hasSpreads: true, bleedsAtFold: true, smallestSans: 8, smallestSerif: 10,
        covers: CoverTable(mm: 0.1, height: 2060, bleedX: 102, bleedY: 70, rows: [
            [26, 5984, 120, 90], [32, 5986, 130, 90], [34, 5998, 130, 90], [38, 5998, 140, 90], [42, 6004, 140, 90], [44, 6004, 150, 90],
            [46, 6011, 150, 90], [50, 6021, 160, 90], [56, 6034, 180, 110], [62, 6034, 190, 110], [64, 6044, 190, 110], [68, 6044, 200, 110],
            [70, 6054, 200, 110], [74, 6054, 210, 110], [76, 6067, 210, 110], [80, 6067, 220, 110], [82, 6074, 220, 110], [86, 6074, 240, 130],
            [88, 6080, 240, 130], [92, 6080, 250, 130], [94, 6091, 250, 130], [98, 6098, 260, 130], [104, 6105, 270, 130], [110, 6112, 280, 130],
            [116, 6119, 290, 150], [122, 6126, 300, 150], [128, 6133, 310, 150], [134, 6140, 320, 150], [140, 6167, 330, 150], [142, 6171, 330, 150],
            [144, 6175, 330, 150], [146, 6186, 340, 170], [148, 6190, 340, 170], [150, 6194, 340, 170], [152, 6205, 350, 170], [154, 6209, 350, 170],
            [156, 6213, 350, 170], [158, 6224, 360, 170], [160, 6228, 360, 170]]),
        shops: saal, high: 188, nominalHigh: 190)

    public static let saal21x28 = PrintProduct(
        id: "saal-21x28", printer: "Saal", name: "21 x 28 cm",
        choice: saalChoice("21x28"), note: saalNote,
        side: 210, nominal: 210, bleed: 3, pageCounts: 26...160, step: 2, hasSpreads: true, bleedsAtFold: true, smallestSans: 8, smallestSerif: 10,
        covers: CoverTable(mm: 0.1, height: 2880, bleedX: 93, bleedY: 70, rows: [
            [26, 4585, 120, 90], [30, 4585, 130, 90], [34, 4598, 130, 90], [36, 4598, 140, 90], [42, 4615, 150, 90], [48, 4615, 160, 90],
            [52, 4625, 160, 90], [54, 4625, 180, 90], [56, 4625, 180, 110], [58, 4635, 180, 110], [60, 4635, 190, 110], [64, 4644, 190, 110],
            [66, 4644, 200, 110], [70, 4654, 200, 110], [72, 4654, 210, 110], [76, 4664, 210, 110], [78, 4664, 220, 110], [82, 4674, 220, 110],
            [84, 4674, 240, 110], [86, 4674, 240, 130], [88, 4681, 240, 130], [90, 4681, 250, 130], [92, 4691, 250, 130], [96, 4691, 260, 130],
            [98, 4698, 260, 130], [102, 4698, 270, 130], [104, 4705, 270, 130], [108, 4705, 280, 130], [110, 4712, 280, 130], [114, 4712, 290, 130],
            [116, 4719, 290, 150], [120, 4719, 300, 150], [122, 4726, 300, 150], [126, 4726, 310, 150], [128, 4733, 310, 150], [132, 4733, 320, 150],
            [134, 4740, 320, 150], [138, 4740, 330, 150], [140, 4767, 330, 150], [142, 4771, 330, 150], [144, 4775, 340, 150], [146, 4786, 340, 170],
            [148, 4790, 340, 170], [150, 4794, 350, 170], [152, 4805, 350, 170], [154, 4809, 350, 170], [156, 4813, 360, 170], [158, 4824, 360, 170],
            [160, 4828, 360, 170]]),
        shops: saal, high: 270, nominalHigh: 280)

    /// What CEWE says about all its hardcovers. The largest book depends on the paper; 202 pages is the most.
    private static func cewe(_ id: String, _ name: String, _ product: String, _ nominal: Double, _ nominalHigh: Double? = nil) -> PrintProduct {
        PrintProduct(
            id: id, printer: "CEWE", name: name,
            choice: String(localized: "CEWE PHOTOBOOK \(product), hardcover, with the paper and the number of pages of your template"),
            note: String(localized: "The file has an empty page at the start and at the end, so your double pages stay together."),
            side: nil, nominal: nominal, bleed: 3, pageCounts: 26...202, step: 8, hasSpreads: false, bleedsAtFold: false, smallestSans: 6, smallestSerif: 6, covers: nil,
            shops: ["": Shop(upload: URL(string: "https://www.cewe.de/cewe-fotobuch-von-pdf-konfigurator.html")!,
                             template: URL(string: "https://www.cewe.de/cewe-fotobuch-von-pdf-bestellen.html")!),
                    "CH": Shop(upload: URL(string: "https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-konfigurator.html")!,
                               template: URL(string: "https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-bestellen.html")!),
                    "GB": Shop(upload: URL(string: "https://www.cewe.co.uk/photo-books/photobook-from-pdf.html")!,
                               template: URL(string: "https://www.cewe.co.uk/pdf2book.html")!)], nominalHigh: nominalHigh)
    }
    public static let ceweXL = cewe("cewe-xl", "30 x 30 cm", String(localized: "XL Square"), 300)
    public static let ceweSquare = cewe("cewe-square", "21 x 21 cm", String(localized: "CEWE Square", defaultValue: "Square"), 210)
    public static let ceweLandscape = cewe("cewe-landscape", "28 x 21 cm", String(localized: "Large Landscape"), 280, 210)
    public static let cewePortrait = cewe("cewe-portrait", "21 x 28 cm", String(localized: "Large Portrait"), 210, 280)
}
