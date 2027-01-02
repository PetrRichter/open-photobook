import Foundation

/// Something that would go wrong in print, and where.
public struct PrintProblem: Hashable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// `wrongStep`: the printer has smaller and larger books, but none of this many pages.
        case tooFewPages(missing: Int), tooManyPages(extra: Int), wrongStep(missing: Int)
        /// The printer does not publish the sizes for this many pages, somebody has to look them up.
        case sizesNeeded
        /// As the app counts. The printer's shop in this region may stop there; it is not certain.
        case manyPagesHere(most: Int)
        /// The photo is no longer where the books take their photos from, and so the files cannot be made.
        case missingPhoto(String, page: UUID), missingCover(Cover.Side)
        /// Most of the book's photos are not there: rather another place was chosen for photos, or its disk is away, than that somebody deleted them all.
        case missingPhotos(count: Int)
        case unreadable(YearPart)
        case titleIsCut(UUID), textIsCut(UUID), captionIsCut(String, page: UUID), noteIsCut(UUID, page: UUID), coverTextIsCut(Cover.Side)
        case softPhoto(String, page: UUID), softCover(Cover.Side)
        /// A face goes over the edge of its place, or into what is cut off the paper.
        case cutFace(String, page: UUID), cutCoverFace(Cover.Side)
        /// It is under the cover's title, or under the strip of paper with it.
        case faceUnderTitle
        /// A photo across both pages has a face in the fold, or whatever else draws the eye.
        case onFold(String, page: UUID, isFace: Bool)
        case emptyPage(UUID), coverWithoutPhoto
        /// The pages' texts, smaller than the printer advises.
        case smallText(points: Double, least: Double)
        /// Words in nearly the same colour as the paper they stand on, after another look or colour was chosen.
        case faintText, faintCoverText(Cover.Side)
        /// Title and text of this double page stay in the book, but a photo across both pages leaves them no paper.
        case wordsWait(UUID)
    }
    public let kind: Kind
    /// The month and the page number it is in; both nil for the cover and the whole book.
    public var month: Int?, page: Int?
    /// What that month or chapter is called.
    public var place: String?
    /// The double page to look at.
    public var spread: UUID?
    /// The photo it is about, as large as it is now.
    public var photo: Photo?
    /// On how many pages it is, where one problem stands for all of them.
    public var pages: Int?
    /// Which texts are too small, where all of them are of one kind.
    public var words: Words?
    /// Somebody said that it is fine as it is.
    public internal(set) var isAccepted = false
    /// How it is just now, for `accepted`: when a photo is cropped anew later, that is another problem.
    var state: String?
    /// What the cover could show.
    var candidate: Photo?
    public var id: Kind { kind }

    public enum Words: Hashable, Sendable { case title, text, captions, notes }

    /// The printer would refuse it, or something would be missing in the book. The others are only worth a look.
    public var isMustFix: Bool {
        switch kind {
        case .tooFewPages, .tooManyPages, .wrongStep, .sizesNeeded, .unreadable, .titleIsCut, .textIsCut, .captionIsCut, .noteIsCut, .coverTextIsCut, .missingPhoto, .missingCover, .missingPhotos: true
        case .manyPagesHere, .softPhoto, .softCover, .cutFace, .cutCoverFace, .faceUnderTitle, .onFold, .emptyPage, .coverWithoutPhoto, .smallText, .faintText, .faintCoverText, .wordsWait: false
        }
    }
}

/// A problem that is no mistake to whoever makes the book, as it is kept in the cover's file. The words never change.
struct AcceptedProblem: Codable, Hashable, Sendable {
    let what: String
    var photo: String?
    let page: UUID?
    let state: String?

    /// nil for what must be fixed.
    init?(_ problem: PrintProblem) {
        if problem.isMustFix { return nil }
        var page: UUID?, state = problem.state
        switch problem.kind {
        case .manyPagesHere(let most): what = "manyPagesHere"; state = "\(most)"
        case .softPhoto(_, let id): what = "softPhoto"; page = id
        case .softCover(let side): what = "softCover " + side.rawValue
        case .cutFace(_, let id): what = "cutFace"; page = id
        case .cutCoverFace(let side): what = "cutCoverFace " + side.rawValue
        case .faceUnderTitle: what = "faceUnderTitle"
        case .onFold(_, let id, _): what = "onFold"; page = id
        case .emptyPage(let id): what = "emptyPage"; page = id
        case .coverWithoutPhoto: what = "coverWithoutPhoto"
        case .smallText(let points, let least): what = "smallText"; state = "\(points) \(least)"
        case .faintText: what = "faintText"; state = "\(problem.pages ?? 1)"
        case .faintCoverText(let side): what = "faintCoverText " + side.rawValue
        case .wordsWait(let id): what = "wordsWait"; page = id
        case .tooFewPages, .tooManyPages, .wrongStep, .sizesNeeded, .unreadable, .titleIsCut, .textIsCut, .captionIsCut, .noteIsCut, .coverTextIsCut, .missingPhoto, .missingCover, .missingPhotos: return nil
        }
        photo = problem.photo?.id; self.page = page; self.state = state
    }
}

/// `addPages`: so many empty ones.
public enum PrintFix: Hashable, Sendable { case addPages(Int), makeSmaller, takeOff, shorten, removePage, useFirstPhoto, showFace, moveOffFold, framePhoto, makeLarger, automaticColour }

public enum PrintCheck {
    /// What must be fixed first, then what is worth a look, each from the cover to the last page. `known` are photos as the library has
    /// them now: one that was cropped there since has fewer pixels than the book remembers. `gone` are the ids of those that it says are no longer there.
    /// `region` is where the book is ordered.
    ///
    /// A photo is soft under 150 dpi, or what the printer asks for (`PrintFormat.sharpness`): the print files have 300, so each of its pixels would cover two by two printed ones.
    /// Books have an even number of pages, which `YearBook.pages` always gives; the empty page at the end of an odd month is meant to be there.
    public static func problems(in year: YearBook, known: [String: Photo] = [:], gone: Set<String> = [], region: String? = nil) -> [PrintProblem] {
        var found = year.unreadable.sorted { $0.order < $1.order }.map { part in
            PrintProblem(kind: .unreadable(part), month: part == .cover ? nil : part.order, place: part == .cover ? nil : year.name(part.order))
        }
        let spreads = year.spreads, count = (spreads.count - 1) * 2, format = year.cover.format, product = format.product, range = format.ownPages
        if count == 0 { return found }
        let over = (count - range.lowerBound) % product.step, mostHere = region.flatMap { product.mostIn[$0] }.map { $0 - product.emptyPages }
        if count < range.lowerBound { found.append(PrintProblem(kind: .tooFewPages(missing: range.lowerBound - count))) }
        else if count > range.upperBound { found.append(PrintProblem(kind: .tooManyPages(extra: count - range.upperBound))) }
        else if over > 0 { found.append(PrintProblem(kind: .wrongStep(missing: product.step - over))) }
        else if format.lacksSizes(pages: count) { found.append(PrintProblem(kind: .sizesNeeded)) }
        if let mostHere, count > mostHere, count <= range.upperBound { found.append(PrintProblem(kind: .manyPagesHere(most: mostHere))) }

        let all = year.photoIDs, lost = all.intersection(gone), isAway = all.count > 1 && lost.count * 2 > all.count
        if isAway { found.append(PrintProblem(kind: .missingPhotos(count: lost.count))) }
        func isGone(_ photo: Photo) -> Bool { gone.contains(photo.id) }
        /// As large as it is now. In a smaller book its pixels lie closer together, as if it had more of them.
        let sharpness = format.sharpness
        func now(_ photo: Photo) -> Photo {
            let photo = known[photo.id] ?? photo
            return sharpness == 1 ? photo : Photo(id: photo.id, width: Int(Double(photo.width) / sharpness), height: Int(Double(photo.height) / sharpness), date: photo.date)
        }

        /// Cropped in Apple Photos since, its faces are somewhere else.
        func isAsSeen(_ placed: Placed) -> Bool { known[placed.id].map { abs($0.aspect / placed.photo.aspect - 1) < 0.02 } ?? true }
        func crop(_ placed: Placed) -> String {
            let focus = placed.focus ?? .middle, slot = placed.slot
            return [slot.x, slot.y, slot.width, slot.height, focus.x * 100, focus.y * 100, focus.zoom * 100].map { "\(Int($0.rounded()))" }.joined(separator: " ")
        }
        /// A title somewhere else is another problem. Where titles always were it says nothing, as in books saved before there was a choice.
        func titleState(_ cover: Cover) -> String { cover.design == .full && cover.titlePlace == .bottom ? "" : " \(cover.design) \(cover.titlePlace?.rawValue ?? "")" }
        func softness(_ placed: Placed) -> String { "\(Int(min(placed.dpi / 10, 1000)))" }
        func cutsFace(_ placed: Placed, on paper: Slot) -> Bool { isAsSeen(placed) && placed.cutsFace(on: paper) }

        if !year.unreadable.contains(.cover) {
            let sheet = CoverSheet(pages: count, format), cut = year.cover.tooLong(on: sheet), spread = spreads[0].id
            for side in Cover.Side.allCases.reversed() {
                if cut.contains(side) { found.append(PrintProblem(kind: .coverTextIsCut(side), spread: spread)) }
                if year.cover.hasFaintText(on: side) { found.append(PrintProblem(kind: .faintCoverText(side), spread: spread)) }
                if var placed = year.cover.placed(side, on: sheet) {
                    if isGone(placed.photo) {
                        if !isAway { found.append(PrintProblem(kind: .missingCover(side), spread: spread, photo: placed.photo)) }
                        continue
                    }
                    let isCut = cutsFace(placed, on: sheet.board(of: side)), words = side == .front ? year.cover.covered(on: sheet) : nil
                    let isUnder = words.map { isAsSeen(placed) && placed.hasFace(under: $0) } ?? false
                    placed.photo = now(placed.photo)
                    if placed.isSoft { found.append(PrintProblem(kind: .softCover(side), spread: spread, photo: placed.photo, state: softness(placed))) }
                    if isUnder { found.append(PrintProblem(kind: .faceUnderTitle, spread: spread, photo: placed.photo, state: crop(placed) + titleState(year.cover))) }
                    else if isCut { found.append(PrintProblem(kind: .cutCoverFace(side), spread: spread, photo: placed.photo, state: crop(placed))) }
                }
            }
            if year.cover.front == nil {
                var problem = PrintProblem(kind: .coverWithoutPhoto, spread: spread)
                // Not one that would be reported as the next problem. As it is measured on "Framed" too, one that is sharp in the design of now comes first.
                let sharp = year.months.lazy.flatMap(\.pages).flatMap(\.placed).map(\.photo).filter { !isGone($0) }.compactMap { photo -> (photo: Photo, isSame: Bool)? in
                    var cover = year.cover
                    cover.setPhoto(photo, on: .front)
                    return cover.sharp(now(photo), on: .front, sheet).map { (photo, $0.design == cover.design) }
                }
                problem.candidate = (sharp.first(where: \.isSame) ?? sharp.first)?.photo
                found.append(problem)
            }
        }

        // The last page of a month with an even number of them: without it the month would get an empty page anyway.
        let fillers = Set(year.months.compactMap { $0.pages.count.isMultiple(of: 2) ? $0.pages.last?.id : $0.blankEnd?.id })
        // Nor are those a mistake that a book needs to have as many pages as its printer prints: taking them out would only bring that problem back.
        let blanks = year.months.map { book in shownPages(yearPages([book])).reversed().prefix { $0.isBlank }.map(\.id) }
        let without = zip(year.months, blanks).reduce(0) { sum, month in let left = yearPages([month.0]).count - month.1.count; return sum + left + left % 2 }
        let needed: Set<UUID> = format.takes(pages: count) && !format.takes(pages: without) ? Set(blanks.joined()) : []
        /// The first page with small and with faint words, and how many pages have some.
        var small: (at: Int, pages: Int)?, faint: (at: Int, pages: Int)?, smallKinds: Set<PrintProblem.Words> = []
        for spread in spreads.dropFirst() {
            for (page, number) in [(spread.left, spread.leftNumber), (spread.right, spread.rightNumber)] {
                // As it is printed: over a photo across both pages no title can be too long.
                guard let stored = page else { continue }
                let page = spread.shown(stored)
                func add(_ kind: PrintProblem.Kind, _ photo: Photo? = nil, _ state: String? = nil) {
                    found.append(PrintProblem(kind: kind, month: spread.month, page: number, place: spread.month.map(year.name), spread: spread.id, photo: photo, state: state))
                }
                if spread.isAcross, !(stored.title + stored.text).isEmpty, !found.contains(where: { $0.kind == .wordsWait(spread.id) }) { add(.wordsWait(spread.id)) }
                if page.titleIsCut { add(.titleIsCut(page.id)) } else if !page.text.isEmpty, page.textIsCut { add(.textIsCut(page.id)) }
                for (i, placed) in page.placed.enumerated() where page.captionIsCut(i) { add(.captionIsCut(placed.id, page: page.id)) }
                // `drawn` keeps them clear of the edges, so only their words can get lost.
                for note in page.notes ?? [] where page.drawn(note).isCut { add(.noteIsCut(note.id, page: page.id)) }
                let allSmall = page.smallWords(in: format)
                if let words = allSmall.first {
                    smallKinds.formUnion(allSmall.map(\.words.kind))
                    if small == nil { small = (found.count, 0); add(.smallText(points: (words.points * 10).rounded() / 10, least: words.least)) }
                    small?.pages += 1
                }
                if !page.faintWords.isEmpty {
                    if faint == nil { faint = (found.count, 0); add(.faintText) }
                    faint?.pages += 1
                }
                if !isAway, page.ground.x == 0 { for placed in page.placed where isGone(placed.photo) { add(.missingPhoto(placed.id, page: page.id), placed.photo) } }
                if page.placed.isEmpty {
                    if page.isBlank, !fillers.contains(page.id), !needed.contains(page.id) { add(.emptyPage(page.id)) }
                } else if !page.needsLayout, page.ground.x == 0 {  // a photo across both pages is the left one's
                    for var placed in page.placed where !isGone(placed.photo) {
                        let isCut = cutsFace(placed, on: page.ground), isOnFold = isAsSeen(placed) && placed.liesOnFold
                        placed.photo = now(placed.photo)
                        if placed.isSoft { add(.softPhoto(placed.id, page: page.id), placed.photo, softness(placed)) }
                        if isCut { add(.cutFace(placed.id, page: page.id), placed.photo, crop(placed)) }
                        else if isOnFold { add(.onFold(placed.id, page: page.id, isFace: placed.subject?.hasFaces == true), placed.photo, crop(placed)) }
                    }
                }
            }
        }
        for (at, pages) in [small, faint].compactMap({ $0 }) { found[at].pages = pages }
        if let small, smallKinds.count == 1 { found[small.at].words = smallKinds.first }
        if let accepted = year.cover.accepted {
            for i in found.indices { found[i].isAccepted = AcceptedProblem(found[i]).map(accepted.contains) ?? false }
        }
        return found.filter(\.isMustFix) + found.filter { !$0.isMustFix }
    }
}

private extension YearPart {
    /// 0 is the cover.
    var order: Int { switch self { case .cover, .name: 0; case .month(let month): month } }
}

extension YearBook {
    /// Of all photos that are printed.
    public var photoIDs: Set<String> { Set(months.flatMap { $0.pages.flatMap { $0.placed.map(\.id) } } + [cover.front, cover.back].compactMap { $0?.photo.id }) }

    /// Whether files made of `old` would still be right for this book. The trays are not printed, and neither is what was found out about a photo.
    public func printsLike(_ old: YearBook) -> Bool {
        func printed(_ year: YearBook) -> YearBook {
            var year = year
            year.months.removeAll { $0.pages.isEmpty }; year.own = nil; year.cover.isChosen = nil; year.cover.accepted = nil; year.cover.length = nil  // the files are the same
            for i in year.months.indices { year.months[i].aside = []; year.months[i].length = nil; year.months[i].byHand = nil }
            return year
        }
        return printed(self).isLike(printed(old))
    }

    /// So many missing pages may be empty ones. With more, it is no book yet.
    static let fewPages = 6

    /// It is fine as it is, and is not counted any more. Nothing happens for what must be fixed, or while the cover cannot be read.
    public mutating func accept(_ problem: PrintProblem) {
        guard !unreadable.contains(.cover), let one = AcceptedProblem(problem), cover.accepted?.contains(one) != true else { return }
        cover.accepted = (cover.accepted ?? []) + [one]
    }
    public mutating func forgetAccepted() { if !unreadable.contains(.cover) { cover.accepted = nil } }

    /// The book with this problem solved, and the pages that need a new layout then; nil when only the user can solve it.
    public func fixing(_ problem: PrintProblem) -> (fix: PrintFix, year: YearBook, pages: Set<UUID>)? {
        var new = self
        func done(_ fix: PrintFix, _ pages: [UUID] = []) -> (PrintFix, YearBook, Set<UUID>)? {
            new == self ? nil : (fix, new, Set(pages.filter { new.page($0)?.needsLayout == true }))
        }
        let sheet = self.sheet

        switch problem.kind {
        case .tooManyPages, .sizesNeeded, .unreadable, .manyPagesHere, .missingPhotos, .wordsWait: return nil
        case .tooFewPages(let missing), .wrongStep(let missing):
            guard missing <= Self.fewPages, let last = months.last(where: { !$0.pages.isEmpty })?.month else { return nil }
            for _ in 0..<missing { new.addPage(in: last) }
            return done(.addPages(missing))
        case .missingPhoto(let id, let pageID):
            new.edit(monthOf: pageID) { $0.remove(id) }
            return done(.takeOff, [pageID])
        case .missingCover(let side):
            new.cover.setPhoto(nil, on: side)
            return done(.takeOff)
        case .smallText:
            // On all pages in one step: that these sizes are too small for the book is nobody's choice, they are the app's own.
            let changed = change({ $0.smallWords(in: cover.format) }, in: &new) { page, words in
                var style = page[style: words.words] ?? TextStyle()
                style.size = (words.least / cover.format.scale * 10).rounded(.up) / 10
                page[style: words.words] = style
            }
            return done(.makeLarger, changed)
        case .faintText:
            let changed = change({ $0.faintWords }, in: &new) { page, words in page[style: words] = page[style: words]?.plainColour }
            return done(.automaticColour, changed)
        case .faintCoverText(let side):
            for (_, style) in side.words where cover[keyPath: style] != nil { new.cover[keyPath: style] = cover[keyPath: style]?.plainColour }
            return done(.automaticColour)
        case .titleIsCut(let id):
            new.change(id) { page in page.title = shortened(page.title) { title in var short = page; short.title = title; return !short.titleIsCut } }
            return done(.shorten, [id])
        case .textIsCut(let id):
            new.change(id) { page in page.text = shortened(page.text) { text in var short = page; short.text = text; return !short.textIsCut } }
            return done(.shorten, [id])
        case .captionIsCut(let id, let pageID):
            new.change(pageID) { page in
                guard let at = page.placed.firstIndex(where: { $0.id == id }) else { return }
                func with(_ caption: String) -> Page { var new = page; new.placed[at].caption = caption; new.fitAtOnce(); return new }
                func shown(_ page: Page) -> Page { isAcross(pageID) ? laidAcross(page, Page())?.left ?? page : page }
                page = with(shortened(page.placed[at].caption ?? "") { !shown(with($0)).captionIsCut(at) })
            }
            return done(.shorten, [pageID])
        case .noteIsCut(let id, let pageID):
            new.change(pageID) { page in
                guard var note = page.note(id) else { return }
                note.text = shortened(note.text) { text in var short = note; short.text = text; return !page.drawn(short).isCut }
                page.put(note)
            }
            return done(.shorten)
        case .coverTextIsCut(let side):
            for field in side.texts {
                new.cover[keyPath: field] = shortened(cover[keyPath: field]) { text in
                    var alone = cover
                    for other in side.texts { alone[keyPath: other] = "" }
                    alone[keyPath: field] = text
                    return !alone.tooLong(on: sheet).contains(side)
                }
            }
            return done(.shorten)
        case .softPhoto(let id, let pageID):
            guard let photo = problem.photo, let page = page(pageID) else { return nil }
            if isAcross(pageID), var mine = shownPage(pageID)?.placed.first {
                mine.photo = photo; mine = mine.zoomedOut
                if !mine.isSoft, let focus = mine.focus { new.edit(monthOf: pageID) { $0.setFocus(id, focus) }; return done(.makeSmaller) }
                // On one page it is half as large.
                new.endAcross(pageID)
                if let single = new.page(pageID), let slot = single.placed.first?.slot, slot != .none {
                    mine.slot = slot; mine.focus = nil
                    if !mine.isSoft { return done(.makeSmaller, [pageID]) }
                    if let sharp = single.sharp(photo, scale: cover.format.sharpness) { new.change(pageID) { $0 = sharp }; return done(.makeSmaller) }
                }
                new = self
            } else if let sharp = page.sharp(photo, scale: cover.format.sharpness) { new.change(pageID) { $0 = sharp }; return done(.makeSmaller) }
            new.edit(monthOf: pageID) { $0.remove(id) }
            return done(.takeOff, [pageID])
        case .softCover(let side):
            guard let photo = problem.photo else { return nil }
            if let sharp = cover.sharp(photo, on: side, sheet) { new.cover = sharp; return done(.makeSmaller) }
            new.cover.setPhoto(nil, on: side)
            return done(.takeOff)
        case .cutFace(let id, let pageID):
            guard let page = shownPage(pageID), let placed = page.placed.first(where: { $0.id == id }),
                  let focus = placed.besideFold(on: page.ground, least: PrintProduct.softDpi * cover.format.sharpness) ?? placed.showingFaces(on: page.ground) else { return nil }
            new.edit(monthOf: pageID) { $0.setFocus(id, focus) }
            return done(.showFace)
        case .onFold(let id, let pageID, _):
            guard let page = shownPage(pageID), let focus = page.placed.first(where: { $0.id == id })?.besideFold(on: page.ground, least: PrintProduct.softDpi * cover.format.sharpness) else { return nil }
            new.edit(monthOf: pageID) { $0.setFocus(id, focus) }
            return done(.moveOffFold)
        case .cutCoverFace(let side):
            if side == .front, let (fix, better) = cover.showingFront(on: sheet) { new.cover = better; return done(fix) }
            guard let focus = cover.placed(side, on: sheet)?.showingFaces(on: sheet.board(of: side)) else { return nil }
            if side == .front { new.cover.front?.focus = focus } else { new.cover.back?.focus = focus }
            return done(.showFace)
        case .faceUnderTitle:
            guard let (fix, better) = cover.showingFront(on: sheet) else { return nil }
            new.cover = better
            return done(fix)
        case .emptyPage(let id):
            new.edit(monthOf: id) { $0.deletePage(id) }
            // With one page less the printer would not take the book.
            if cover.format.takes(pages: pages.count), !cover.format.takes(pages: new.pages.count) { return nil }
            return done(.removePage)
        case .coverWithoutPhoto:
            guard let photo = problem.candidate else { return nil }
            new.cover.setPhoto(photo, on: .front)
            // Too few pixels for the whole front: smaller, with paper around it.
            if cover.design.hasWords, new.cover.placed(.front, on: sheet).map({ $0.dpi < PrintProduct.softDpi * cover.format.sharpness }) == true { new.cover.design = .framed }
            return done(.useFirstPhoto)
        }
    }

    /// Changes what `find` finds on the pages as they are printed, and returns those pages.
    private func change<Found>(_ find: (Page) -> [Found], in new: inout YearBook, _ mend: (inout Page, Found) -> Void) -> [UUID] {
        var changed: [UUID] = []
        for spread in spreads.dropFirst() {
            for page in [spread.left, spread.right].compactMap({ $0 }) {
                let found = find(spread.shown(page))
                if found.isEmpty { continue }
                new.change(page.id) { mine in
                    for one in found { mend(&mine, one) }
                    mine.fitAtOnce()
                }
                changed.append(page.id)
            }
        }
        return changed
    }
}

/// The longest beginning that fits, up to the end of a word. A text that fits stays as it is.
private func shortened(_ string: String, fits: (String) -> Bool) -> String {
    if fits(string) { return string }
    let letters = Array(string)
    var low = 0, high = letters.count
    while high - low > 1 { let middle = (low + high) / 2; if fits(String(letters[..<middle]) + "…") { low = middle } else { high = middle } }
    let end = letters[...low].lastIndex(where: \.isWhitespace) ?? low
    let short = String(letters[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    return short.isEmpty ? "" : short + "…"
}

private extension CoverSheet {
    func board(of side: Cover.Side) -> Slot { switch side { case .front: trimmedFront; case .spine: trimmedSpine; case .back: trimmedBack } }
}

private extension Cover.Side {
    var texts: [WritableKeyPath<Cover, String>] { switch self { case .front: [\.title, \.subtitle]; case .spine: [\.spine]; case .back: [\.text] } }
    /// Its texts, and how each is set.
    var words: [(text: KeyPath<Cover, String>, style: WritableKeyPath<Cover, TextStyle?>)] {
        switch self { case .front: [(\.title, \.titleStyle), (\.subtitle, \.subtitleStyle)]; case .spine: [(\.spine, \.spineStyle)]; case .back: [(\.text, \.textStyle)] }
    }
}

private extension TextStyle {
    /// In the colour of the look again.
    var plainColour: TextStyle? {
        var new = self
        new.colour = nil
        return new == TextStyle() ? nil : new
    }
    /// So near to this paper that it can hardly be read: navy on the dark looks, white on the light ones. Every colour of a look has far more.
    func isFaint(on paper: Look.Ink) -> Bool { colour.map { $0.ink.contrast(to: paper) < 1.8 } ?? false }
}

private extension Placed {
    /// Zoomed in only as far as the photo stays sharp.
    var zoomedOut: Placed {
        guard isSoft, let focus, focus.zoom > 1 else { return self }
        var new = self
        new.focus = Focus(x: focus.x, y: focus.y, zoom: focus.zoom * dpi / PrintProduct.softDpi * 0.99)
        return new
    }
}

private extension Cover {
    func hasFaintText(on side: Side) -> Bool { (side != .front || design.hasWords && !(design == .over && front != nil)) && side.words.contains { !self[keyPath: $0.text].isEmpty && self[keyPath: $0.style]?.isFaint(on: look.paper) == true } }

    /// The front with its faces whole and clear of the title: another part of the photo, or else a smaller photo with the title under it. nil when neither helps.
    /// "Only the Photo" never gets a title this way: its front may be somebody's own design.
    func showingFront(on sheet: CoverSheet) -> (fix: PrintFix, cover: Cover)? {
        guard let placed = placed(.front, on: sheet) else { return nil }
        var new = self, clear = sheet.trimmedFront
        if let words = covered(on: sheet) {  // the larger part, over or under the words
            let above = words.y - clear.y, below = clear.y + clear.height - words.y - words.height
            if below > above { clear.y = words.y + words.height }
            clear.height = max(above, below)
        }
        if let focus = placed.showingFaces(on: clear) { new.front?.focus = focus; return (.showFace, new) }
        new.design = .framed
        guard design != .framed, design.hasWords, let framed = new.placed(.front, on: sheet) else { return nil }
        if framed.cutsFace(on: sheet.trimmedFront) {
            guard let focus = framed.showingFaces(on: sheet.trimmedFront) else { return nil }
            new.front?.focus = focus
        }
        return (.framePhoto, new)
    }

    func sharp(_ photo: Photo, on side: Side, _ sheet: CoverSheet) -> Cover? {
        for design in side == .front && design.hasWords ? [design, .framed] : [design] {
            var new = self
            new.design = design
            guard var placed = new.placed(side, on: sheet) else { return nil }
            placed.photo = photo; placed = placed.zoomedOut
            if side == .front { new.front?.focus = placed.focus } else { new.back?.focus = placed.focus }
            if !placed.isSoft { return new }
        }
        return nil
    }
}

extension Page {
    /// Nothing at all is on it.
    var isBlank: Bool { placed.isEmpty && title.isEmpty && text.isEmpty && notes == nil }
    /// The title leaves no room for what is below it: photos get at least 40 mm, a text needs a line. Or it leaves the photos it stands on.
    public var titleIsCut: Bool {
        titleLeavesPhotos || !title.isEmpty && PageSize.margin + titleArea.height + (placed.isEmpty ? 0 : 45) + (text.isEmpty ? 0 : 10) > tall - PageSize.margin
    }
}

private extension Page {
    enum Words: Hashable {
        case title, text, captions, note(UUID)
        var kind: PrintProblem.Words { switch self { case .title: .title; case .text: .text; case .captions: .captions; case .note: .notes } }
    }
    subscript(style words: Words) -> TextStyle? {
        get { switch words { case .title: titleStyle; case .text: textStyle; case .captions: captionStyle; case .note(let id): self[styleOfNote: id] } }
        set { switch words { case .title: titleStyle = newValue; case .text: textStyle = newValue; case .captions: captionStyle = newValue; case .note(let id): self[styleOfNote: id] = newValue } }
    }
    /// What is there to read, and how large it is on the app's page.
    var allWords: [(words: Words, points: Double)] {
        var all: [(words: Words, points: Double)] = []
        if !title.isEmpty { all.append((.title, titlePoints)) }
        if !text.isEmpty { all.append((.text, textPoints)) }
        if placed.contains(where: { $0.caption?.isEmpty == false }) { all.append((.captions, captionPoints)) }
        for note in notes ?? [] { all.append((.note(note.id), note.points)) }
        return all
    }
    /// Those smaller in print than the printer advises: how large they are there, and how large they should be.
    func smallWords(in format: PrintFormat) -> [(words: Words, points: Double, least: Double)] {
        allWords.compactMap { words, size in
            let hasSerifs: Bool
            if case .note(let id) = words { hasSerifs = note(id)?.hasSerifs(appearance) ?? false } else { hasSerifs = self[style: words]?.face?.hasSerifs ?? appearance.hasSerifs }
            guard let least = hasSerifs ? format.product.smallestSerif : format.product.smallestSans else { return nil }
            let points = size * format.scale
            return points < least - 0.001 ? (words, points, least) : nil
        }
    }
    /// Those that can hardly be told from the paper under them. On a photo nobody can say.
    var faintWords: [Words] {
        allWords.map(\.words).filter { words in
            guard let style = self[style: words] else { return false }
            switch words {
            case .title: return !titleIsOnPhotos && style.isFaint(on: appearance.paper)
            case .captions: return !isAcross && style.isFaint(on: appearance.paper)
            case .text: return style.isFaint(on: appearance.paper)
            case .note(let id):
                guard let note = note(id) else { return false }
                let around = drawn(note).around
                if note.kind.ownPaper == nil, placed.contains(where: { $0.slot.touches(around) }) { return false }
                return style.isFaint(on: note.kind.ownPaper ?? appearance.paper)
            }
        }
    }

    /// This page with the photo small enough to be sharp: zoomed in less, or else in a smaller place of the ready-made layout that crops
    /// the photos least, or with a wider border. No other photo gets soft by it. nil when nothing helps.
    /// `photo` is already as large as in print, the others are not: `scale` is `PrintFormat.sharpness`, for them.
    func sharp(_ photo: Photo, scale: Double) -> Page? {
        guard let at = placed.firstIndex(where: { $0.id == photo.id }) else { return nil }
        var page = self, mine = placed[at]
        mine.photo = photo; mine = mine.zoomedOut
        page.placed[at].focus = mine.focus
        if !mine.isSoft { return page }

        let others = placed.indices.filter { $0 != at }.sorted { placed[$0].photo.aspect < placed[$1].photo.aspect }
        for wider in Border.allCases.drop(while: { $0 != border }) {
            page.border = wider
            let area = page.photoArea
            var best: (template: String?, order: [Int], slots: [Slot], cost: Double)?
            if others.isEmpty {  // alone it is not cropped, as in the automatic layout
                let w = min(area.width, area.height * photo.aspect), h = w / photo.aspect
                mine.slot = Slot(x: area.x + (area.width - w) / 2, y: area.y + (area.height - h) / 2, width: w, height: h)
                if !mine.isSoft { best = (nil, [at], [mine.slot], 0) }
            }
            for template in others.isEmpty ? [] : LayoutTemplate.plain(for: placed.count) {
                let slots = template.slots(in: area, gap: PageSize.gap)
                guard slots.allSatisfy({ $0.width > 0 && $0.height > 0 }) else { continue }
                let cells = slots.indices.sorted { slots[$0].width / slots[$0].height < slots[$1].width / slots[$1].height }
                for cell in cells {
                    mine.slot = slots[cell]
                    if mine.isSoft { continue }
                    var order = Array(repeating: at, count: slots.count)
                    for (photo, place) in zip(others, cells.filter { $0 != cell }) { order[place] = photo }
                    let seated = zip(order, slots).map { Placed(photo: placed[$0].photo, slot: $1, focus: placed[$0].focus) }
                    if zip(order, seated).contains(where: { $0 != at && $1.dpi < PrintProduct.softDpi * scale && placed[$0].dpi >= PrintProduct.softDpi * scale }) { continue }
                    let cost = seated.reduce(0) { $0 + abs(log($1.photo.aspect * $1.slot.height / $1.slot.width)) }
                    if cost < best?.cost ?? .infinity { best = (template.id, order, slots, cost) }
                }
            }
            guard let best else { continue }
            page.placed = best.order.map { page.placed[$0] }
            page.template = best.template
            page.set(best.slots, in: area)
            return page
        }
        return nil
    }
}
