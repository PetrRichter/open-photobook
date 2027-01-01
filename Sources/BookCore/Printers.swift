import Foundation

/// A book that a printer makes. Every number is the printer's own; docs/research.md and docs/printers-to-add.md say from which page and day.
/// What a printer does not publish is never estimated: such a product has no `side` and no `covers`, and the app asks for `TemplateSizes`.
public struct PrintProduct: Hashable, Identifiable, Sendable {
    /// Saved with the book, so it never changes.
    public let id: String
    /// `name` is short, and the printer's own.
    public let printer, name: String
    /// What to choose at the printer, and what to know about it.
    public let choice, note: String
    /// What to know before this printer is chosen, short: its paper, and what nobody has tried yet. The same for all its books.
    public let about: String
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
    /// In points; nil when the printer names no size. We do not invent one.
    let smallestSans, smallestSerif: Double?
    let covers: CoverTable?
    /// By region, "FR", or by language and region where a country has more than one, "fr-CH"; "" is for all others.
    let shops: [String: Shop]
    /// How high a page is that is not square, and how high its name says; nil for a square one.
    var high: Double? = nil, nominalHigh: Double? = nil
    /// The name with its size, where the short one has only one of them.
    var fullName: String? = nil
    var reach = Reach.europe
    /// Regions whose own shop of this printer has other numbers for this book.
    var notIn: Set<String> = []
    var asked: Asked? = nil
    /// Regions whose own shop of this printer may print fewer pages, and how many at most, as the printer counts. It is not certain, so it is only worth a look.
    var mostIn: [String: Int] = [:]
    /// Fewer pixels on an inch than this and the printer warns, or advises against it; nil when it names no number.
    var leastDpi: Double? = nil
    /// Its page for PDF files is the German one, wherever there is none in `shops`.
    var isGerman = false

    /// Where a printer sells its books, as far as its own pages say. It only decides who is offered first.
    public enum Reach: Hashable, Sendable { case europe, world, only(String) }
    /// For a book the app once had no sizes for. Books from then keep the numbers somebody typed in, which may be those of another paper.
    struct Asked: Hashable, Sendable { let pageCounts: ClosedRange<Int>, choice: String }

    public enum Shape: String, CaseIterable, Sendable { case square, landscape, portrait }
    /// 30 x 29.4 cm is square to the eye.
    public var shape: Shape {
        guard let nominalHigh, !(0.95...1.05).contains(nominalHigh / nominal) else { return .square }
        return nominalHigh < nominal ? .landscape : .portrait
    }
    /// What the printer calls it, with the size where that says more.
    public var called: String { fullName ?? name }
    /// A finished page in mm; nil when the printer does not say.
    public var page: (width: Double, height: Double)? { side.map { ($0, high ?? $0) } }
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
        /// From this many pages on, as the printer counts: width, spine and fold.
        let rows: [[Int]]

        init(mm: Double, height: Int, bleedX: Int, bleedY: Int, rows: [[Int]]) { self.mm = mm; self.height = height; self.bleedX = bleedX; self.bleedY = bleedY; self.rows = rows }
        /// From the sizes of one side of the cover, without bleed and without the spine, and the spines: from this many pages on, so wide.
        init(mm: Double = 0.1, half: Int, high: Int, bleedX: Int, bleedY: Int, fold: Int, spines: [[Int]]) {
            self.init(mm: mm, height: high + 2 * bleedY, bleedX: bleedX, bleedY: bleedY, rows: spines.map { [$0[0], 2 * half + $0[1] + 2 * bleedX, $0[1], fold] })
        }
    }

    /// In a book of single pages the first is on the right. An empty one before and one after ours keeps our double pages together.
    public var emptyPages: Int { hasSpreads ? 0 : 2 }
    /// As the app counts.
    public var ownPages: ClosedRange<Int> { own(pageCounts) }
    fileprivate func own(_ counts: ClosedRange<Int>) -> ClosedRange<Int> { counts.lowerBound - emptyPages...counts.upperBound - emptyPages }
    public func shop(in region: String?, language: String = appLanguage) -> Shop { region.flatMap { shops["\(language)-\($0)"] ?? shops[$0] } ?? shops[""]! }
    /// Whether somebody in this region is sent to the German shop because the printer has no page for PDF files there. Whether that one delivers is not known.
    public func opensGermanShop(in region: String?) -> Bool { isGerman && region.map { shops[$0] == nil } ?? false }
    /// What to know when ordering from there.
    public func notes(in region: String?) -> String {
        opensGermanShop(in: region) ? [note, String(localized: "\(printer) has no page of its own for PDF files in your country: the German one opens. See there first whether it delivers to you.")].joined(separator: " ") : note
    }
    /// Whether the numbers can be this product's: typed in mm, without bleed, each in its field.
    public func takes(_ sizes: TemplateSizes) -> Bool {
        let s = sizes.side, h = sizes.height ?? s
        return (nominal * 0.9...nominal * 1.1).contains(s) && (nominalHigh.map { ($0 * 0.9...$0 * 1.1).contains(h) } ?? (sizes.height == nil)) && (3...100).contains(sizes.spine) && Self.coverBleeds.contains(sizes.coverBleed)
            && (s * 1.9...s * 2.2).contains(sizes.coverWidth - sizes.spine) && (h * 0.95...h * 1.1).contains(sizes.coverHeight)
    }
    /// Under this a photo is likely to look soft. Our rule of thumb, where a printer names no number.
    public static let softDpi = 150.0
    /// "10 bis 15 Millimeter", says CEWE's guide, depending on the product.
    static let coverBleeds = 10.0...15.0
}

/// What the printer's own template shows for a book of this many pages, in mm, without bleed.
public struct TemplateSizes: Codable, Hashable, Sendable {
    /// As the app counts. With other pages the spine is another one. 0: what was typed since cannot be right, so nothing is printed with these.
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
    /// Typed in from the printer's template.
    public let sizes: TemplateSizes?
    /// An older book whose pages have the height of the product's name, not the printer's own, and nobody has typed in better.
    let isNamed: Bool
    public init(_ product: PrintProduct, sizes: TemplateSizes? = nil, isNamed: Bool = false) { self.product = product; self.sizes = sizes; self.isNamed = isNamed }

    /// nil until it is known how large a page is.
    private var side: Double? { sizes?.side ?? (isNamed ? nil : product.side) }
    public var knowsPage: Bool { side != nil }
    public var scale: Double { (side ?? product.nominal) / PageSize.trim }
    /// How many pixels a photo needs to be sharp, in parts of what it needs on the app's own page: more in a larger book, and at a printer that asks for more than our 150 dpi.
    public var sharpness: Double { scale * max(product.leastDpi ?? 0, PrintProduct.softDpi) / PrintProduct.softDpi }
    /// In the app's mm; nil for a square page.
    public var pageHeight: Double? {
        guard let named = product.nominalHigh else { return nil }
        if let sizes { if let high = sizes.height { return high / sizes.side * PageSize.trim } }
        else if !isNamed, let wide = product.side, let high = product.high { return high / wide * PageSize.trim }
        return named / product.nominal * PageSize.trim
    }
    /// The sizes come, or have to come, out of the printer's template by hand. A book begun now never needs that where the printer publishes them.
    public var isTyped: Bool { sizes != nil || isNamed || product.side == nil }
    /// They are not there for this many pages yet.
    public func lacksSizes(pages: Int) -> Bool { isTyped && sizes?.pages != pages }
    /// As the app counts.
    public var ownPages: ClosedRange<Int> { isTyped ? product.own(product.asked?.pageCounts ?? product.pageCounts) : product.ownPages }
    /// Whether the printer makes a book of this many pages, as the app counts.
    public func takes(pages: Int) -> Bool { ownPages.contains(pages) && (pages - ownPages.lowerBound).isMultiple(of: product.step) }
    /// What to choose at the printer.
    public var choice: String { isTyped ? product.asked?.choice ?? product.choice : product.choice }
}

extension Cover {
    public var format: PrintFormat {
        let product = PrintProduct.all.first { $0.id == self.product } ?? .saal28
        guard product.side == nil || product.asked != nil && knowsHeight != true else { return PrintFormat(product) }
        if let template, product.takes(template) { return PrintFormat(product, sizes: template) }
        // A square page looks the same with the printer's own numbers. In the others all photos would move, so that waits until a size is chosen again.
        return PrintFormat(product, isNamed: product.side != nil && product.nominalHigh != nil)
    }
    /// From now on with the printer's own numbers, where it publishes them. Saal's 28 x 28 is not written down, so books that never had a choice keep their file as it is.
    /// `forNow`: only the shape is meant, and the printer stays open.
    public mutating func choose(_ product: PrintProduct, forNow: Bool = false) {
        isChosen = forNow ? nil : true
        self.product = product == .saal28 ? nil : product.id
        template = nil
        knowsHeight = product.asked != nil && product.nominalHigh != nil ? true : nil
    }
    /// Nobody has chosen a printer yet: the book is counted and saved as for Saal's first one of its shape.
    public var leavesPrinterOpen: Bool {
        let now = format.product
        return isChosen != true && (product == nil || product == now.id && PrintProduct.saal28.other(now.shape) == now)
    }
}

// MARK: Which one to choose

extension PrintProduct {
    /// Who prints, for a new book: a printer of this region alone, then those with a shop of their own for it, then the others of this part of the world.
    /// Last who does not deliver there. Otherwise as in `all`.
    public static func printers(in region: String?) -> [String] {
        // "150" is Europe in the UN's list of regions.
        let isEurope = region.map { Locale.Region($0).continent?.identifier == "150" } ?? true
        func place(_ product: PrintProduct) -> Int {
            if case .only(let home) = product.reach { return home == region ? 0 : 4 }
            if let region, product.shops[region] != nil { return 1 }
            return (product.reach == .europe) == isEurope ? 2 : 3
        }
        var first: [PrintProduct] = []
        for product in all where !first.contains(where: { $0.printer == product.printer }) { first.append(product) }
        return first.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element.printer)
    }
    /// This printer's books of a shape, the smallest first.
    public static func sizes(of printer: String, _ shape: Shape, in region: String?) -> [PrintProduct] {
        all.filter { $0.printer == printer && $0.shape == shape && !$0.notIn.contains(region ?? "") }.sorted { $0.nominal * ($0.nominalHigh ?? $0.nominal) < $1.nominal * ($1.nominalHigh ?? $1.nominal) }
    }
    /// The only region this printer delivers to; nil when there are others.
    public static func onlyRegion(of printer: String) -> String? {
        if case .only(let region)? = all.first(where: { $0.printer == printer })?.reach { region } else { nil }
    }
}

// MARK: The printers

extension PrintProduct {
    /// `other` takes a printer's first one of a shape.
    public static let all = [saal28, saal19, saal28x19, saal21x28,
                             ceweXL, ceweSquare, ceweLandscape, cewePortrait, ceweCompact, ceweXXLLandscape, ceweXXLPortrait,
                             bookfactoryCarre, bookfactoryMaxi, bookfactoryWide, bookfactoryA4Quer, bookfactoryPanorama, bookfactoryJumbo, bookfactoryStandard, bookfactoryA4Hoch,
                             whiteWallStorySquare, whiteWallGallerySquare, whiteWallExhibitionLandscape, whiteWallPortfolioLandscape, whiteWallExhibitionPortrait, whiteWallPortfolioPortrait,
                             luluSquare, luluLandscape, luluPortrait]

    private static let samePaper = String(localized: "Choose exactly this paper: with another one the spine is different and the cover does not fit.")
    /// Until somebody has uploaded a book there.
    private static let untried = String(localized: "It is not known yet whether it takes this app’s files.")

    private static let saal = ["": Shop(upload: URL(string: "https://www.saal-digital.eu/photo-book/professional-zone/")!), "FR": Shop(upload: URL(string: "https://www.saal-digital.fr/album-photo/infos-pro/")!),
                               "IT": Shop(upload: URL(string: "https://www.saal-digital.it/fotolibro/area-professionisti/")!), "ES": Shop(upload: URL(string: "https://www.saal-digital.es/album-de-fotos/zona-pro/")!)]
    private static let saalNote = [String(localized: "Do not choose HighEnd print, a padded or a special cover: the cover file does not fit them."),
                                    String(localized: "Saal prints a small barcode on the back; it can be left out when ordering.")].joined(separator: " ")
    private static let saalAbout = String(localized: "Photo paper, and the pages lie flat.")
    private static func saalChoice(_ size: String) -> String { String(localized: "hardcover \(size), unpadded, photo cover, glossy, matte or silk photo paper") }

    /// The size the app was made for. Pixels at 300 dpi.
    public static let saal28 = PrintProduct(
        id: "saal-28x28", printer: "Saal", name: "28 x 28 cm",
        choice: saalChoice("28 × 28 cm"), note: saalNote, about: saalAbout,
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
        choice: saalChoice("19 × 19 cm"), note: saalNote, about: saalAbout,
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
        choice: saalChoice("28 × 19 cm"), note: saalNote, about: saalAbout,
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
        choice: saalChoice("21 × 28 cm"), note: saalNote, about: saalAbout,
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

    // CEWE: sizes and spines from its template generator of 6 Sep 2023, unpacked and read; docs/printers-to-add.md. All in tenths of a mm.

    /// Digital printing on standard paper. Photo papers have wider spines.
    private static let ceweSpines = [
        [26, 70], [42, 83], [58, 96], [74, 109], [90, 122], [106, 135], [122, 148], [138, 161], [154, 174], [170, 187], [186, 200], [202, 213]]
    /// The Swiss, the Belgian and the Italian generator have others for this book, from 8.6 mm.
    private static let ceweXXLSpines = [
        [26, 90], [42, 103], [58, 116], [74, 129], [90, 142], [106, 155], [122, 168], [138, 181], [154, 194], [170, 207], [186, 220], [202, 223]]

    /// `half` and `coverHigh` are one side of the cover in tenths of a mm. Steps of 8 are right in all countries (4 in Germany).
    private static func cewe(_ id: String, _ name: String, _ product: String, _ nominal: Double, _ nominalHigh: Double? = nil, side: Double, high: Double? = nil,
                             half: Int, coverHigh: Int, bleedX: Int = 100, spines: [[Int]] = ceweSpines, most: Int, swissMost: Int? = nil, isOld: Bool = false, notIn: Set<String> = []) -> PrintProduct {
        let source = String(localized: "The sizes are from 2023: order only when the cover fits in CEWE’s preview.")
        let german = Shop(upload: URL(string: "https://www.cewe.de/cewe-fotobuch-von-pdf-konfigurator.html")!, template: URL(string: "https://www.cewe.de/cewe-fotobuch-von-pdf-bestellen.html")!)
        return PrintProduct(
            id: id, printer: "CEWE", name: name,
            choice: String(localized: "CEWE PHOTOBOOK \(product), hardcover, digital printing on standard paper"),
            note: [samePaper, source].joined(separator: " "), about: String(localized: "Digital printing on standard paper."),
            side: side, nominal: nominal, bleed: 3, pageCounts: 26...most, step: 8, hasSpreads: false, bleedsAtFold: false, smallestSans: 6, smallestSerif: 6,
            covers: CoverTable(half: half, high: coverHigh, bleedX: bleedX, bleedY: 100, fold: 90, spines: spines),
            shops: ["": german, "DE": german,
                    "CH": Shop(upload: URL(string: "https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-konfigurator.html")!,
                               template: URL(string: "https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-bestellen.html")!),
                    "BE": Shop(upload: URL(string: "https://www.cewe.be/nl/cewe-fotoboeken/indesign.html")!, template: URL(string: "https://www.cewe.be/nl/cewe-fotoboeken/indesign.html")!),
                    "fr-BE": Shop(upload: URL(string: "https://www.cewe.be/fr/livre-photo-cewe/indesign.html")!, template: URL(string: "https://www.cewe.be/fr/livre-photo-cewe/indesign.html")!),
                    "IT": Shop(upload: URL(string: "https://www.cewe.it/fotolibro-cewe-da-pdf-configuratore.html")!, template: URL(string: "https://www.cewe.it/creare-un-fotolibro-cewe-da-file-pdf.html")!),
                    "CZ": Shop(upload: URL(string: "https://www.cewe.cz/cewe-fotosvet-profi.html")!, template: URL(string: "https://www.cewe.cz/cewe-fotosvet-profi.html")!),
                    "GB": Shop(upload: URL(string: "https://www.cewe.co.uk/photo-books/photobook-from-pdf.html")!,
                               template: URL(string: "https://www.cewe.co.uk/pdf2book.html")!)],
            high: high, nominalHigh: nominalHigh, fullName: "\(product) · \(name)", notIn: notIn,
            asked: isOld ? Asked(pageCounts: 26...202, choice: String(localized: "CEWE PHOTOBOOK \(product), hardcover, with the paper and the number of pages of your template")) : nil,
            // The Belgian and the Italian generator have the same table as the Swiss one.
            mostIn: swissMost.map { ["CH": $0, "BE": $0, "IT": $0] } ?? [:], isGerman: true)
    }
    public static let ceweXL = cewe("cewe-xl", "30 x 30 cm", String(localized: "XL Square"), 300, side: 290, half: 2960, coverHigh: 2960, most: 202, swissMost: 178, isOld: true)
    public static let ceweSquare = cewe("cewe-square", "21 x 21 cm", String(localized: "CEWE Square", defaultValue: "Square"), 210, side: 205, half: 2100, coverHigh: 2100, most: 202, swissMost: 154, isOld: true)
    // With 202 pages the generator has two different spines for these two: 18.7 and 21.3 mm.
    public static let ceweLandscape = cewe("cewe-landscape", "28 x 21 cm", String(localized: "Large Landscape"), 280, 210, side: 270, high: 205, half: 2750, coverHigh: 2100, most: 194, swissMost: 178, isOld: true)
    public static let cewePortrait = cewe("cewe-portrait", "21 x 28 cm", String(localized: "Large Portrait"), 210, 280, side: 205, high: 270, half: 2100, coverHigh: 2750, most: 194, swissMost: 178, isOld: true)
    // The most pages that all countries take: 74 at the small one (Switzerland, UK), 178 at the two large ones.
    public static let ceweCompact = cewe("cewe-compact", "19 x 15 cm", String(localized: "Small Landscape"), 190, 150, side: 190, high: 148, half: 1950, coverHigh: 1530, bleedX: 150, most: 74)
    public static let ceweXXLLandscape = cewe("cewe-xxl-landscape", "38 x 29 cm", String(localized: "XXL Landscape"), 380, 290, side: 382, high: 290, half: 3890, coverHigh: 2960, bleedX: 150, spines: ceweXXLSpines, most: 178, notIn: ["CH", "BE", "IT"])
    public static let ceweXXLPortrait = cewe("cewe-xxl-portrait", "28 x 36 cm", String(localized: "XXL Portrait"), 280, 360, side: 270, high: 356, half: 2760, coverHigh: 3620, most: 178)

    // Bookfactory (Switzerland): sizes and cover from its own sample PDFs, 29 Dec 2026; docs/printers-to-add.md. All in tenths of a mm, half-matt photo paper Profibulk 1.1, 170 g.

    /// For Carré, Panorama and Standard.
    private static let bookfactoryA = [
        [16, 60], [28, 61], [30, 63], [32, 65], [34, 67], [36, 69], [38, 71], [40, 72], [42, 74], [44, 76], [46, 78], [48, 80], [50, 82], [52, 84], [54, 86], [56, 87],
        [58, 89], [60, 91], [62, 93], [64, 95], [66, 97], [68, 99], [70, 101], [72, 103], [74, 104], [76, 106], [78, 108], [80, 110], [82, 112], [84, 114], [86, 116],
        [88, 118], [90, 119], [92, 121], [94, 123], [96, 125], [98, 127], [100, 129], [102, 131], [104, 133], [106, 134], [108, 136], [110, 138], [112, 140], [114, 142],
        [116, 144], [118, 146], [120, 148], [122, 150], [124, 151], [126, 153], [128, 155], [130, 157], [132, 159], [134, 161], [136, 163], [138, 165], [140, 166],
        [142, 168], [144, 170], [146, 172], [148, 174], [150, 176], [152, 178], [154, 180], [156, 181], [158, 183], [160, 185], [162, 187], [164, 189], [166, 191],
        [168, 193], [170, 195], [172, 197], [174, 198], [176, 200], [178, 202], [180, 204], [182, 206], [184, 208], [186, 210], [188, 212], [190, 213], [192, 215],
        [194, 217], [196, 219], [198, 221], [200, 223], [202, 225], [204, 227], [206, 228], [208, 230], [210, 232], [212, 234], [214, 236], [216, 238], [218, 240],
        [220, 242], [222, 244], [224, 245], [226, 247], [228, 249], [230, 251], [232, 253], [234, 255], [236, 257], [238, 259], [240, 260], [242, 262], [244, 264],
        [246, 266], [248, 268], [250, 270], [252, 272], [254, 274], [256, 275], [258, 277], [260, 279], [262, 281], [264, 283], [266, 285], [268, 287], [270, 289],
        [272, 291], [274, 292], [276, 294], [278, 296], [280, 298], [282, 300], [284, 302], [286, 304], [288, 306], [290, 307], [292, 309], [294, 311], [296, 313],
        [298, 315], [300, 317], [302, 319], [304, 321], [306, 322], [308, 324], [310, 326], [312, 328], [314, 330], [316, 332], [318, 334]]
    /// For all others.
    private static let bookfactoryB = [
        [16, 60], [26, 61], [28, 63], [30, 65], [32, 67], [34, 69], [36, 70], [38, 72], [40, 74], [42, 76], [44, 78], [46, 80], [48, 82], [50, 84], [52, 85], [54, 87],
        [56, 89], [58, 91], [60, 93], [62, 95], [64, 97], [66, 99], [68, 101], [70, 102], [72, 104], [74, 106], [76, 108], [78, 110], [80, 112], [82, 114], [84, 116],
        [86, 117], [88, 119], [90, 121], [92, 123], [94, 125], [96, 127], [98, 129], [100, 131], [102, 132], [104, 134], [106, 136], [108, 138], [110, 140], [112, 142],
        [114, 144], [116, 146], [118, 148], [120, 149], [122, 151], [124, 153], [126, 155], [128, 157], [130, 159], [132, 161], [134, 163], [136, 164], [138, 166],
        [140, 168], [142, 170], [144, 172], [146, 174], [148, 176], [150, 178], [152, 179], [154, 181], [156, 183], [158, 185], [160, 187], [162, 189], [164, 191],
        [166, 193], [168, 195], [170, 196], [172, 198], [174, 200], [176, 202], [178, 204], [180, 206], [182, 208], [184, 210], [186, 211], [188, 213], [190, 215],
        [192, 217], [194, 219], [196, 221], [198, 223], [200, 225], [202, 226], [204, 228], [206, 230], [208, 232], [210, 234], [212, 236], [214, 238], [216, 240],
        [218, 242], [220, 243], [222, 245], [224, 247], [226, 249], [228, 251], [230, 253], [232, 255], [234, 257], [236, 258], [238, 260], [240, 262], [242, 264],
        [244, 266], [246, 268], [248, 270], [250, 272], [252, 273], [254, 275], [256, 277], [258, 279], [260, 281], [262, 283], [264, 285], [266, 287], [268, 289],
        [270, 290], [272, 292], [274, 294], [276, 296], [278, 298], [280, 300], [282, 302], [284, 304], [286, 305], [288, 307], [290, 309], [292, 311], [294, 313],
        [296, 315], [298, 317], [300, 319], [302, 320], [304, 322], [306, 324], [308, 326], [310, 328], [312, 330], [314, 332], [316, 334], [318, 336]]

    private static func bookfactory(_ id: String, _ name: String, _ width: Double, _ height: Double, spines: [[Int]]) -> PrintProduct {
        let isSquare = width == height
        return PrintProduct(
            id: "bookfactory-" + id, printer: "Bookfactory", name: name,
            choice: String(localized: "hardcover \(name), glued binding, paper Profibulk 1.1 with 170 g/m², “PDF mit 3mm Beschnitt”"),
            note: [samePaper, String(localized: "Bookfactory delivers inside Switzerland only."), String(localized: "It asks for PDF/X-4, and this app makes plain PDFs: see first whether the upload takes them.")].joined(separator: " "),
            about: [String(localized: "Half-matt photo paper."), untried].joined(separator: " "),
            side: width, nominal: width, bleed: 3, pageCounts: 16...318, step: 2, hasSpreads: false, bleedsAtFold: true, smallestSans: nil, smallestSerif: nil,
            // Every cover is 4 mm wider than the page, and 5 mm higher.
            covers: CoverTable(half: Int(width * 10) + 40, high: Int(height * 10) + 50, bleedX: 170, bleedY: 170, fold: 100, spines: spines),
            shops: ["": Shop(upload: URL(string: "https://pdf-to-book.bookfactory.ch/de-CH/konfigurator/start")!, template: URL(string: "https://pdf-to-book.bookfactory.ch/de/gelungener-projektstart")!)],
            high: isSquare ? nil : height, nominalHigh: isSquare ? nil : height, reach: .only("CH"), leastDpi: 220)
    }
    public static let bookfactoryCarre = bookfactory("carre", "Carré", 205, 205, spines: bookfactoryA)
    public static let bookfactoryMaxi = bookfactory("maxi", "Maxi", 300, 294, spines: bookfactoryB)
    public static let bookfactoryPanorama = bookfactory("panorama", "Panorama", 205, 150, spines: bookfactoryA)
    public static let bookfactoryWide = bookfactory("wide", "Wide", 270, 205, spines: bookfactoryB)
    public static let bookfactoryA4Quer = bookfactory("a4-quer", "A4 quer", 297, 210, spines: bookfactoryB)
    public static let bookfactoryJumbo = bookfactory("jumbo-quer", "Jumbo quer", 400, 294, spines: bookfactoryB)
    // Not A5 hoch (148 x 210): on such a small page captions come out as 4.9 pt and texts as 6.0. Saal's 15 x 15 is missing for the same reason.
    public static let bookfactoryStandard = bookfactory("standard", "Standard", 205, 270, spines: bookfactoryA)
    public static let bookfactoryA4Hoch = bookfactory("a4-hoch", "A4 hoch", 210, 297, spines: bookfactoryB)

    // WhiteWall, coffee table book: from the page of its PDF upload and its InDesign templates, 29 Dec 2026; docs/printers-to-add.md. All in tenths of a mm.

    /// Inkjet silk-matt (Sappi Magno Volume 170 g). Its other papers have other spines.
    private static let whiteWallSpines = [
        [28, 84], [44, 99], [60, 114], [76, 129], [92, 144], [108, 159], [124, 174], [140, 189], [156, 204], [172, 219], [188, 234]]

    private static func whiteWall(_ id: String, _ name: String, _ width: Double, _ height: Double, half: Int, coverHigh: Int, bleedX: Int = 100) -> PrintProduct {
        let isSquare = width == height, upload = URL(string: "https://www.whitewall.com/eu/coffee-table-book/pdf-upload")!
        return PrintProduct(
            id: "whitewall-" + id, printer: "WhiteWall", name: name,
            choice: String(localized: "Coffee Table Book \(name), hardcover, silk-matt inkjet paper"),
            note: [samePaper, String(localized: "WhiteWall recommends texts of 11 pt or larger."), String(localized: "It asks for PDF 1.4 or newer, and this app often makes PDF 1.3: see first whether the upload takes them.")].joined(separator: " "),
            about: [String(localized: "Silk-matt inkjet paper."), untried].joined(separator: " "),
            side: width, nominal: width, bleed: 3, pageCounts: 28...200, step: 4, hasSpreads: false, bleedsAtFold: false, smallestSans: nil, smallestSerif: nil,
            // "10 to 12 mm from the spine onto the cover" bends.
            covers: CoverTable(half: half, high: coverHigh, bleedX: bleedX, bleedY: 100, fold: 120, spines: whiteWallSpines),
            shops: ["": Shop(upload: upload), "CH": Shop(upload: URL(string: "https://www.whitewall.com/ch/bildband/pdf-upload")!),
                    "FR": Shop(upload: URL(string: "https://www.whitewall.com/fr/beau-livre/telechargement-pdf")!), "fr-CH": Shop(upload: URL(string: "https://www.whitewall.com/ch-fr/beau-livre/telechargement-pdf")!),
                    "BE": Shop(upload: URL(string: "https://www.whitewall.com/be/koffietafelboek/pdf-upload")!), "fr-BE": Shop(upload: URL(string: "https://www.whitewall.com/be-fr/beau-livre/telechargement-pdf")!),
                    "IT": Shop(upload: URL(string: "https://www.whitewall.com/it/libro-di-foto/pdf-upload")!), "ES": Shop(upload: URL(string: "https://www.whitewall.com/es/libro-fotografico/pdf-upload")!)],
            high: isSquare ? nil : height, nominalHigh: isSquare ? nil : height, leastDpi: 180)
    }
    public static let whiteWallStorySquare = whiteWall("story-square", "Story Square", 205, 205, half: 2100, coverHigh: 2100)
    public static let whiteWallGallerySquare = whiteWall("gallery-square", "Gallery Square", 290, 290, half: 2960, coverHigh: 2960)
    public static let whiteWallExhibitionLandscape = whiteWall("exhibition-landscape", "Exhibition A4 Landscape", 270, 205, half: 2750, coverHigh: 2100)
    public static let whiteWallPortfolioLandscape = whiteWall("portfolio-landscape", "Portfolio A3 Landscape", 382, 290, half: 3890, coverHigh: 2960, bleedX: 150)
    public static let whiteWallExhibitionPortrait = whiteWall("exhibition-portrait", "Exhibition A4 Portrait", 205, 270, half: 2100, coverHigh: 2750)
    public static let whiteWallPortfolioPortrait = whiteWall("portfolio-portrait", "Portfolio A3 Portrait", 270, 356, half: 2760, coverHigh: 3620)

    // Lulu, hardcover casewrap: from its book creation guide and its cover templates, 29 Dec 2026; docs/printers-to-add.md. All in thousandths of an inch.

    private static let luluSpines = [
        [24, 250], [85, 500], [141, 625], [169, 688], [195, 750], [223, 813], [251, 875], [279, 938], [307, 1000], [335, 1063], [361, 1125], [389, 1188], [417, 1250],
        [445, 1313], [473, 1375], [501, 1438], [529, 1500], [557, 1563], [583, 1625], [611, 1688], [639, 1750], [667, 1813], [695, 1875], [723, 1938], [751, 2000],
        [779, 2063], [800, 2125]]

    private static let luluPaper = String(localized: "Lulu’s paper is plainer than that of a photo book.")

    /// In inches. The template adds a wrap of 0.625 in to a cover that is 0.25 in wider and 0.5 in higher than the page.
    private static func lulu(_ id: String, _ name: String, _ size: String, _ width: Double, _ height: Double) -> PrintProduct {
        let isSquare = width == height, inch = 25.4
        return PrintProduct(
            id: "lulu-" + id, printer: "Lulu", name: size,
            choice: String(localized: "Photo Book, \(name) \(size), Hardcover Case Wrap, Premium Color, 80# Coated"),
            note: luluPaper, about: luluPaper,
            side: width * inch, nominal: width * inch, bleed: 0.125 * inch, pageCounts: 24...800, step: 2, hasSpreads: false, bleedsAtFold: true, smallestSans: nil, smallestSerif: nil,
            covers: CoverTable(mm: inch / 1000, half: Int(width * 1000) + 250, high: Int(height * 1000) + 500, bleedX: 625, bleedY: 625, fold: 250, spines: luluSpines),
            shops: ["": Shop(upload: URL(string: "https://www.lulu.com/create")!, template: URL(string: "https://www.lulu.com/pricing")!)],
            high: isSquare ? nil : height * inch, nominalHigh: isSquare ? nil : height * inch, fullName: "\(name) · \(size)", reach: .world)
    }
    public static let luluSquare = lulu("square", "Square", "8.5 x 8.5 in", 8.5, 8.5)
    public static let luluLandscape = lulu("landscape", "US Letter Landscape", "11 x 8.5 in", 11, 8.5)
    public static let luluPortrait = lulu("portrait", "US Letter", "8.5 x 11 in", 8.5, 11)
}
