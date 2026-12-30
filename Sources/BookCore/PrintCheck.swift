import Foundation

/// Something that would go wrong in print, and where.
public struct PrintProblem: Hashable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// `wrongStep`: the printer has smaller and larger books, but none of this many pages.
        case tooFewPages(missing: Int), tooManyPages(extra: Int), wrongStep(missing: Int)
        /// The printer does not publish the sizes for this many pages, somebody has to look them up.
        case sizesNeeded
        case unreadable(YearPart)
        case titleIsCut(UUID), textIsCut(UUID), captionIsCut(String, page: UUID), noteIsCut(UUID, page: UUID), coverTextIsCut(Cover.Side)
        case softPhoto(String, page: UUID), softCover(Cover.Side)
        /// A face goes over the edge of its place, or into what is cut off the paper.
        case cutFace(String, page: UUID), cutCoverFace(Cover.Side)
        /// A photo across both pages has a face in the fold, or whatever else draws the eye.
        case onFold(String, page: UUID, isFace: Bool)
        case emptyPage(UUID), coverWithoutPhoto
        /// The pages' texts, smaller than the printer advises.
        case smallText(points: Double, least: Double)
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
    public var id: Kind { kind }

    /// The printer would refuse it, or something would be missing in the book. The others are only worth a look.
    public var isMustFix: Bool {
        switch kind {
        case .tooFewPages, .tooManyPages, .wrongStep, .sizesNeeded, .unreadable, .titleIsCut, .textIsCut, .captionIsCut, .noteIsCut, .coverTextIsCut: true
        case .softPhoto, .softCover, .cutFace, .cutCoverFace, .onFold, .emptyPage, .coverWithoutPhoto, .smallText: false
        }
    }
}

public enum PrintFix: Hashable, Sendable { case makeSmaller, takeOff, shorten, removePage, useFirstPhoto, showFace, moveOffFold }

public enum PrintCheck {
    /// What must be fixed first, then what is worth a look, each from the cover to the last page. `known` are photos as the library has
    /// them now: one that was cropped there since has fewer pixels than the book remembers.
    ///
    /// A photo is soft under 150 dpi (`Placed.isSoft`): the print files have 300, so each of its pixels would cover two by two printed ones.
    /// Books have an even number of pages, which `YearBook.pages` always gives; the empty page at the end of an odd month is meant to be there.
    public static func problems(in year: YearBook, known: [String: Photo] = [:]) -> [PrintProblem] {
        var found = year.unreadable.sorted { $0.order < $1.order }.map { part in
            PrintProblem(kind: .unreadable(part), month: part == .cover ? nil : part.order, place: part == .cover ? nil : year.name(part.order))
        }
        let spreads = year.spreads, count = (spreads.count - 1) * 2, format = year.cover.format, product = format.product, range = format.ownPages
        if count == 0 { return found }
        let over = (count - range.lowerBound) % product.step
        if count < range.lowerBound { found.append(PrintProblem(kind: .tooFewPages(missing: range.lowerBound - count))) }
        else if count > range.upperBound { found.append(PrintProblem(kind: .tooManyPages(extra: count - range.upperBound))) }
        else if over > 0 { found.append(PrintProblem(kind: .wrongStep(missing: product.step - over))) }
        else if format.lacksSizes(pages: count) { found.append(PrintProblem(kind: .sizesNeeded)) }
        /// As large as it is now. In a smaller book its pixels lie closer together, as if it had more of them.
        func now(_ photo: Photo) -> Photo {
            let photo = known[photo.id] ?? photo
            return format.scale == 1 ? photo : Photo(id: photo.id, width: Int(Double(photo.width) / format.scale), height: Int(Double(photo.height) / format.scale), date: photo.date)
        }

        /// Cropped in Apple Photos since, its faces are somewhere else.
        func isAsSeen(_ placed: Placed) -> Bool { known[placed.id].map { abs($0.aspect / placed.photo.aspect - 1) < 0.02 } ?? true }
        func cutsFace(_ placed: Placed, on paper: Slot) -> Bool { isAsSeen(placed) && placed.cutsFace(on: paper) }

        if !year.unreadable.contains(.cover) {
            let sheet = CoverSheet(pages: count, format), cut = year.cover.tooLong(on: sheet), spread = spreads[0].id
            for side in Cover.Side.allCases.reversed() {
                if cut.contains(side) { found.append(PrintProblem(kind: .coverTextIsCut(side), spread: spread)) }
                if var placed = year.cover.placed(side, on: sheet) {
                    let isCut = cutsFace(placed, on: sheet.board(of: side))
                    placed.photo = now(placed.photo)
                    if placed.isSoft { found.append(PrintProblem(kind: .softCover(side), spread: spread, photo: placed.photo)) }
                    if isCut { found.append(PrintProblem(kind: .cutCoverFace(side), spread: spread, photo: placed.photo)) }
                }
            }
            if year.cover.front == nil { found.append(PrintProblem(kind: .coverWithoutPhoto, spread: spread)) }
        }

        // The last page of a month with an even number of them: without it the month would get an empty page anyway.
        let fillers = Set(year.months.compactMap { $0.pages.count.isMultiple(of: 2) ? $0.pages.last?.id : $0.blankEnd?.id })
        var hasSmallText = false
        for spread in spreads.dropFirst() {
            for (page, number) in [(spread.left, spread.leftNumber), (spread.right, spread.rightNumber)] {
                // As it is printed: over a photo across both pages no title can be too long.
                guard let page = page.map(spread.shown) else { continue }
                func add(_ kind: PrintProblem.Kind, _ photo: Photo? = nil) {
                    found.append(PrintProblem(kind: kind, month: spread.month, page: number, place: spread.month.map(year.name), spread: spread.id, photo: photo))
                }
                if page.titleIsCut { add(.titleIsCut(page.id)) } else if !page.text.isEmpty, page.textIsCut { add(.textIsCut(page.id)) }
                for (i, placed) in page.placed.enumerated() where page.captionIsCut(i) { add(.captionIsCut(placed.id, page: page.id)) }
                // `drawn` keeps them clear of the edges, so only their words can get lost.
                for note in page.notes ?? [] where page.drawn(note).isCut { add(.noteIsCut(note.id, page: page.id)) }
                func serifs(_ style: TextStyle?) -> Bool { style?.face?.hasSerifs ?? page.appearance.hasSerifs }
                let sizes = [(!page.title.isEmpty, page.titlePoints, serifs(page.titleStyle)), (!page.text.isEmpty, page.textPoints, serifs(page.textStyle)), (page.placed.contains { $0.caption != nil }, page.captionPoints, serifs(page.captionStyle))]
                for (isThere, size, hasSerifs) in sizes + (page.notes ?? []).map({ (true, $0.points, $0.hasSerifs(page.appearance)) }) where isThere && !hasSmallText {
                    let points = size * format.scale, least = hasSerifs ? product.smallestSerif : product.smallestSans
                    if let least, points < least { hasSmallText = true; add(.smallText(points: (points * 10).rounded() / 10, least: least)) }
                }
                if page.placed.isEmpty {
                    if page.title.isEmpty, page.text.isEmpty, page.notes == nil, !fillers.contains(page.id) { add(.emptyPage(page.id)) }
                } else if !page.needsLayout, page.ground.x == 0 {  // a photo across both pages is the left one's
                    for var placed in page.placed {
                        let isCut = cutsFace(placed, on: page.ground), isOnFold = isAsSeen(placed) && placed.liesOnFold
                        placed.photo = now(placed.photo)
                        if placed.isSoft { add(.softPhoto(placed.id, page: page.id), placed.photo) }
                        if isCut { add(.cutFace(placed.id, page: page.id), placed.photo) }
                        else if isOnFold { add(.onFold(placed.id, page: page.id, isFace: placed.subject?.hasFaces == true), placed.photo) }
                    }
                }
            }
        }
        return found.filter(\.isMustFix) + found.filter { !$0.isMustFix }
    }
}

private extension YearPart {
    /// 0 is the cover.
    var order: Int { switch self { case .cover, .name: 0; case .month(let month): month } }
}

extension YearBook {
    /// The book with this problem solved, and the pages that need a new layout then; nil when only the user can solve it.
    public func fixing(_ problem: PrintProblem) -> (fix: PrintFix, year: YearBook, pages: Set<UUID>)? {
        var new = self
        func done(_ fix: PrintFix, _ pages: [UUID] = []) -> (PrintFix, YearBook, Set<UUID>)? {
            new == self ? nil : (fix, new, Set(pages.filter { new.page($0)?.needsLayout == true }))
        }
        let sheet = self.sheet

        switch problem.kind {
        case .tooFewPages, .tooManyPages, .wrongStep, .sizesNeeded, .unreadable, .smallText: return nil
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
                    if let sharp = single.sharp(photo, scale: cover.format.scale) { new.change(pageID) { $0 = sharp }; return done(.makeSmaller) }
                }
                new = self
            } else if let sharp = page.sharp(photo, scale: cover.format.scale) { new.change(pageID) { $0 = sharp }; return done(.makeSmaller) }
            new.edit(monthOf: pageID) { $0.remove(id) }
            return done(.takeOff, [pageID])
        case .softCover(let side):
            guard let photo = problem.photo else { return nil }
            if let sharp = cover.sharp(photo, on: side, sheet) { new.cover = sharp; return done(.makeSmaller) }
            new.cover.setPhoto(nil, on: side)
            return done(.takeOff)
        case .cutFace(let id, let pageID):
            guard let page = shownPage(pageID), let placed = page.placed.first(where: { $0.id == id }),
                  let focus = placed.besideFold(on: page.ground, least: 150 * cover.format.scale) ?? placed.showingFaces(on: page.ground) else { return nil }
            new.edit(monthOf: pageID) { $0.setFocus(id, focus) }
            return done(.showFace)
        case .onFold(let id, let pageID, _):
            guard let page = shownPage(pageID), let focus = page.placed.first(where: { $0.id == id })?.besideFold(on: page.ground, least: 150 * cover.format.scale) else { return nil }
            new.edit(monthOf: pageID) { $0.setFocus(id, focus) }
            return done(.moveOffFold)
        case .cutCoverFace(let side):
            guard let focus = cover.placed(side, on: sheet)?.showingFaces(on: sheet.board(of: side)) else { return nil }
            if side == .front { new.cover.front?.focus = focus } else { new.cover.back?.focus = focus }
            return done(.showFace)
        case .emptyPage(let id):
            new.edit(monthOf: id) { $0.deletePage(id) }
            return done(.removePage)
        case .coverWithoutPhoto:
            new.cover.setPhoto(months.lazy.flatMap(\.pages).flatMap(\.placed).first?.photo, on: .front)
            return done(.useFirstPhoto)
        }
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
}

private extension Placed {
    /// Zoomed in only as far as the photo stays sharp.
    var zoomedOut: Placed {
        guard isSoft, let focus, focus.zoom > 1 else { return self }
        var new = self
        new.focus = Focus(x: focus.x, y: focus.y, zoom: focus.zoom * dpi / 150 * 0.99)
        return new
    }
}

private extension Cover {
    func sharp(_ photo: Photo, on side: Side, _ sheet: CoverSheet) -> Cover? {
        for design in side == .front ? [design, .framed] : [design] {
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
    /// The title leaves no room for what is below it: photos get at least 40 mm, a text needs a line.
    public var titleIsCut: Bool {
        !title.isEmpty && PageSize.margin + titleArea.height + (placed.isEmpty ? 0 : 45) + (text.isEmpty ? 0 : 10) > tall - PageSize.margin
    }
}

private extension Page {
    /// This page with the photo small enough to be sharp: zoomed in less, or else in a smaller place of the ready-made layout that crops
    /// the photos least, or with a wider border. No other photo gets soft by it. nil when nothing helps.
    /// `photo` is already as large as in print, the others are not: `scale` is for them.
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
                    if zip(order, seated).contains(where: { $0 != at && $1.dpi < 150 * scale && placed[$0].dpi >= 150 * scale }) { continue }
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
