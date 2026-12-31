import Foundation

/// The cover's file: back, spine and front on one sheet, from the top left of the untrimmed sheet. In mm of a page `PageSize.trim` wide, so that
/// a cover looks the same on the screen in all sizes; a real mm is `scale` times as much.
public struct CoverSheet: Hashable, Sendable {
    public let width, height, spine, bleedX, bleedY: Double
    /// The hinge on each side of the spine, where the cover bends.
    public let fold: Double
    public let scale: Double
    /// As high as the book's pages.
    let tall: Double
    /// The smallest words on a thin spine, in points as the app counts. Saal asks for at least 8 pt, or 10 pt in a serif font. For the others 8 pt is a rule of
    /// our own (CEWE allows 6, the rest name no size): their thinnest books have spines of 6 mm.
    let smallest: Double

    /// Other page counts get the nearest size the printer has. Until the sizes are known that a printer does not publish, it is Saal's 28 x 28,
    /// as high as this book needs it.
    public init(pages: Int, _ format: PrintFormat = PrintFormat(.saal28)) {
        tall = format.pageHeight ?? PageSize.trim
        let points = format.product.smallestSerif.map { min(max($0, 8), 10) } ?? 8
        if let sizes = format.sizes {
            let k = format.scale
            scale = k; smallest = points / k
            width = (sizes.coverWidth + 2 * sizes.coverBleed) / k; height = (sizes.coverHeight + 2 * sizes.coverBleed) / k
            spine = sizes.spine / k; bleedX = sizes.coverBleed / k; bleedY = bleedX
            fold = 17  // ours, as wide as Saal's widest: it only keeps texts away from the bend, and no file is measured by it
        } else {
            let isKnown = format.product.covers != nil && !format.isNamed
            let known = isKnown ? format : PrintFormat(.saal28), table = known.product.covers!, k = known.scale, count = pages + pages % 2 + known.product.emptyPages
            let row = table.rows.last { $0[0] <= count } ?? table.rows[0]
            func mm(_ units: Int) -> Double { Double(units) * table.mm / k }
            scale = k; smallest = points / k
            width = mm(row[1]); spine = mm(row[2]); fold = mm(row[3])
            height = mm(table.height) + (isKnown ? 0 : tall - PageSize.trim); bleedX = mm(table.bleedX); bleedY = mm(table.bleedY)
        }
    }

    /// 1, or how much lower the pages are than square ones.
    var low: Double { min(tall / PageSize.trim, 1) }

    // With bleed:
    public var back: Slot { Slot(x: 0, y: 0, width: (width - spine) / 2, height: height) }
    public var front: Slot { Slot(x: (width + spine) / 2, y: 0, width: (width - spine) / 2, height: height) }
    // As they look on the finished book:
    public var trimmed: Slot { Slot(x: bleedX, y: bleedY, width: width - 2 * bleedX, height: height - 2 * bleedY) }
    public var trimmedBack: Slot { Slot(x: bleedX, y: bleedY, width: back.width - bleedX, height: trimmed.height) }
    public var trimmedSpine: Slot { Slot(x: back.width, y: bleedY, width: spine, height: trimmed.height) }
    public var trimmedFront: Slot { Slot(x: front.x, y: bleedY, width: front.width - bleedX, height: trimmed.height) }
}

/// The cover of a year's book.
public struct Cover: Codable, Hashable, Sendable {
    public enum Side: String, CaseIterable, Sendable { case back, spine, front }
    public enum Design: String, Codable, CaseIterable, Sendable { case full, framed }
    public struct Picture: Codable, Hashable, Sendable {
        public let photo: Photo
        public var focus: Focus?
        /// As in `Placed`.
        public internal(set) var subject: PhotoSubject?
        public init(_ photo: Photo, subject: PhotoSubject? = nil) { self.photo = photo; self.subject = subject }
    }

    public let year: Int
    public var design = Design.full
    public var look = Look.white
    public var title: String
    public var subtitle = ""
    public var spine: String
    /// On the back.
    public var text = ""
    public var titleStyle: TextStyle?, subtitleStyle: TextStyle?, spineStyle: TextStyle?, textStyle: TextStyle?
    public var front: Picture?
    public var back: Picture?
    /// The `PrintProduct` the book is made for; nil is Saal's 28 x 28, as in books saved before there was a choice.
    public var product: String?
    /// For a product whose sizes are not published, or were not known to the app when the book was made. `choose` takes it out.
    public var template: TemplateSizes?
    /// True: the pages have the height CEWE's own templates give its two Large books. In a book from before that was known they are as high as the
    /// product's name says, or as somebody typed, until a size is chosen again.
    var knowsHeight: Bool?
    /// True: somebody chose this printer and size. nil: the printer is still open, or the book is from before this was written down. Ask `leavesPrinterOpen`.
    public internal(set) var isChosen: Bool?
    /// The pages have numbers; nil is no, as in books saved before there were any. Change it with `YearBook.setPageNumbers`.
    public internal(set) var pageNumbers: Bool?
    /// What the print check found and somebody said is fine as it is; nil when there is nothing. Change it with `YearBook.accept`.
    var accepted: [AcceptedProblem]?
    /// About how many pages somebody wished for the whole book, as the app counts; nil makes as many as the photos need, as in books saved before there was a choice.
    public var length: Int?

    /// The first photo of the year's first page. As long as nobody changes the cover it is chosen anew when pages are made, and only then. A book of its own has a `name`.
    public init(year: Int, name: String? = nil, months: [MonthBook] = []) {
        self.year = year
        title = name ?? String(year); spine = title
        front = months.lazy.flatMap(\.pages).flatMap(\.placed).first.map { Picture($0.photo, subject: $0.subject) }
    }

    /// The spine takes no photo. The photo it already has keeps its visible part.
    public mutating func setPhoto(_ photo: Photo?, on side: Side) {
        let picture = photo.map { Picture($0) }
        switch side {
        case .front: if front?.photo != photo { front = picture }
        case .back: if back?.photo != photo { back = picture }
        case .spine: break
        }
    }

    /// The largest size of each text, in points, until another one is chosen.
    public static let titleSize = 48.0, subtitleSize = 16.0, spineSize = 24.0, textSize = 12.0

    public enum Item: Hashable, Sendable {
        case paper(Slot)
        case photo(Placed)
        /// `turned` text runs down the spine: its lines are as long as the slot is high.
        case text(String, font: Lettering, size: Double, Slot, turned: Bool)
        /// Only on pages.
        case note(Note.Drawn)
    }

    /// Everything to draw, from back to front.
    public func items(on sheet: CoverSheet) -> [Item] { layout(sheet).items }
    /// The sides whose text has no room even in the smallest size; the end is not printed.
    public func tooLong(on sheet: CoverSheet) -> Set<Side> { layout(sheet).cut }

    public func placed(_ side: Side, on sheet: CoverSheet) -> Placed? {
        let picture = side == .front ? front : side == .back ? back : nil
        return picture.map { Placed(photo: $0.photo, slot: side == .front ? frontPhoto(sheet) : backPhoto(sheet), focus: $0.focus, subject: $0.subject) }
    }

    /// Where title and subtitle stand: on "Full Photo" a strip of paper over the photo, else the paper under it.
    private func titleBand(_ sheet: CoverSheet) -> Slot {
        let bottom = sheet.trimmedFront.y + sheet.trimmedFront.height, less = 1 - sheet.low  // a low cover has less room around the words
        return design == .full ? Slot(x: sheet.front.x, y: bottom - 80 + 48 * less, width: sheet.front.width, height: 50 - 18 * less)
                               : Slot(x: sheet.front.x, y: bottom - 69 + 36 * less, width: sheet.front.width, height: 54 - 18 * less)
    }
    /// The strip that covers a part of the front photo; nil when there is none.
    func strip(on sheet: CoverSheet) -> Slot? { design == .full && front != nil && !(title + subtitle).isEmpty ? titleBand(sheet) : nil }

    private func frontPhoto(_ sheet: CoverSheet) -> Slot {
        if design == .full { return sheet.front }
        let board = sheet.trimmedFront, k = sheet.low
        return Slot(x: board.x + sheet.fold + 25, y: board.y + 25 * k, width: board.width - sheet.fold - 50, height: 175 + sheet.tall - PageSize.trim + 61 * (1 - k))
    }
    private func backPhoto(_ sheet: CoverSheet) -> Slot {
        let side = 120 * sheet.low
        return Slot(x: sheet.bleedX + (sheet.trimmedBack.width - sheet.fold - side) / 2, y: sheet.bleedY + 60 * sheet.low + max(sheet.tall - PageSize.trim, 0) / 2, width: side, height: side)
    }

    /// The texts of the cover. Each is as large as was wished, or as there is room for.
    public enum Words: CaseIterable, Sendable { case title, subtitle, spine, back }

    /// In points: as large as this text is drawn.
    public func size(of words: Words, on sheet: CoverSheet) -> Double { fitted(words, on: sheet).size }
    /// The sizes this text can have with its words and its font, none larger than `most`: a larger wish than the last one changes nothing.
    public func sizes(of words: Words, on sheet: CoverSheet, upTo most: Double) -> ClosedRange<Double> {
        let least = fitted(words, on: sheet, upTo: 1).size
        return least...max(fitted(words, on: sheet, upTo: most).size, least + 1)
    }

    private typealias Fitted = (size: Double, height: Double, isCut: Bool)
    /// The largest size that fits.
    private static func fit(_ string: String, _ font: Lettering, upTo largest: Double, least: Double, width: Double, height: Double) -> Fitted {
        let size = stride(from: largest, to: least, by: -1).first { PageText.height(string, font: font, size: $0, width: width) <= height } ?? least
        let needed = PageText.height(string, font: font, size: size, width: width)
        return (size, min(needed, height), needed > height)
    }
    /// Saal asks for at least 8 pt, or 10 pt in a serif font.
    private static func leastSize(on sheet: CoverSheet) -> Double { 10 / sheet.scale }
    /// `most` is the wished size, or else the text's own one.
    private func fitted(_ words: Words, on sheet: CoverSheet, upTo most: Double? = nil) -> Fitted {
        let least = Self.leastSize(on: sheet)
        let width = sheet.trimmedFront.width - sheet.fold - 50
        switch words {
        case .title: return Self.fit(title, look.title(titleStyle), upTo: most ?? titleStyle?.size ?? Self.titleSize, least: least, width: width, height: 28)
        case .subtitle: return Self.fit(subtitle, look.text(subtitleStyle), upTo: most ?? subtitleStyle?.size ?? Self.subtitleSize, least: least, width: width, height: 14)
        case .spine:  // One line, clear of both edges.
            let length = sheet.trimmed.height - 50, font = look.title(spineStyle), largest = most ?? spineStyle?.size ?? Self.spineSize
            let line = Self.fit(spine, font, upTo: largest, least: least, width: length, height: sheet.spine * 0.75)
            // The room around the letters belongs to a line, so on a thin spine it may take nearly all of it.
            if !line.isCut || sheet.smallest >= least { return line }
            return Self.fit(spine, font, upTo: min(largest, least), least: sheet.smallest, width: length, height: sheet.spine * 0.9)
        case .back:
            let slot = backText(sheet)
            return Self.fit(text, look.text(textStyle), upTo: most ?? textStyle?.size ?? Self.textSize, least: least, width: slot.width, height: slot.height)
        }
    }
    /// It ends well above the corner where Saal may print its barcode. Where no photo is, a text that would be cut begins higher, only as far as it needs and never
    /// above the photo's place. One that fits stays where it always was.
    private func backText(_ sheet: CoverSheet) -> Slot {
        let photo = backPhoto(sheet), board = sheet.trimmedFront, bottom = board.y + board.height - 25, width = 120.0
        var y = photo.y + photo.height + 8
        if back == nil {
            let needed = PageText.height(text, font: look.text(textStyle), size: Self.leastSize(on: sheet), width: width)
            if needed > bottom - y { y = max(photo.y, bottom - needed - 0.01) }
        }
        return Slot(x: photo.x - (width - photo.width) / 2, y: y, width: width, height: bottom - y)
    }

    private func layout(_ sheet: CoverSheet) -> (items: [Item], cut: Set<Side>) {
        var items = [Item.paper(Slot(x: 0, y: 0, width: sheet.width, height: sheet.height))], cut: Set<Side> = []

        // Front: the photo, then title and subtitle, centred in the height they have.
        if let photo = placed(.front, on: sheet) { items.append(.photo(photo)) }
        let board = sheet.trimmedFront
        let band = titleBand(sheet)
        if let strip = strip(on: sheet) { items.append(.paper(strip)) }
        let x = board.x + sheet.fold + 25, width = board.width - sheet.fold - 50
        let big = fitted(.title, on: sheet), small = fitted(.subtitle, on: sheet)
        if big.isCut || small.isCut { cut.insert(.front) }
        let top = band.y + (band.height - big.height - small.height) / 2
        if !title.isEmpty { items.append(.text(title, font: look.title(titleStyle), size: big.size, Slot(x: x, y: top, width: width, height: big.height), turned: false)) }
        if !subtitle.isEmpty {
            items.append(.text(subtitle, font: look.text(subtitleStyle), size: small.size, Slot(x: x, y: top + big.height, width: width, height: small.height), turned: false))
        }

        if !spine.isEmpty {
            let line = fitted(.spine, on: sheet)
            if line.isCut { cut.insert(.spine) }
            items.append(.text(spine, font: look.title(spineStyle), size: line.size,
                               Slot(x: (sheet.width - line.height) / 2, y: sheet.bleedY + 25, width: line.height, height: sheet.trimmed.height - 50), turned: true))
        }

        if let photo = placed(.back, on: sheet) { items.append(.photo(photo)) }
        if !text.isEmpty {
            let slot = backText(sheet), block = fitted(.back, on: sheet)
            if block.isCut { cut.insert(.back) }
            items.append(.text(text, font: look.text(textStyle), size: block.size, Slot(x: slot.x, y: slot.y, width: slot.width, height: block.height), turned: false))
        }
        return (items, cut)
    }
}

/// All months one after another. Each starts on a left page, so its double pages stay as they were made.
public func yearPages(_ months: [MonthBook]) -> [Page] {
    months.flatMap { month in month.pages + (month.blankEnd.map { [$0] } ?? []) }
}

extension YearBook {
    /// The cover's file for as many pages as the book has.
    public var sheet: CoverSheet { CoverSheet(pages: pages.count, cover.format) }
}

extension MonthBook {
    /// The empty page that fills up a month with an odd number of pages. It is not saved, and always has the same id,
    /// which it keeps when something is put on it and it becomes a real page.
    var blankEnd: Page? {
        if pages.count.isMultiple(of: 2) { return nil }
        let used = Set(pages.map(\.id))
        let id = (0...pages.count).lazy.map { fixedID(year: year, month: month, $0) }.first { !used.contains($0) }!
        return Page(id: id, like: pages.last)
    }

    /// Takes that page out again if it was made a real one and nothing is on it.
    mutating func dropBlankEnd() {
        guard let last = pages.popLast() else { return }
        if blankEnd != last { pages.append(last) }
    }
}

/// Ids for things that are worked out instead of saved, so that they can be animated.
func fixedID(year: Int, month: Int, _ number: Int = 0) -> UUID {
    UUID(uuidString: String(format: "50420000-%04X-%04X-8000-%012X", year & 0xFFFF, month, number))!
}
