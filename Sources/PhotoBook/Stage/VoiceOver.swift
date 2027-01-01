import AppKit
import BookCore

// The book for people who cannot see it: what lies on the stage as a tree that VoiceOver reads, and everything a hand does there as an action.

/// The book, its chapters, their double pages, pages and what is on them, then the chapter's tray; the same tree in every view. It is made only when somebody
/// asks, and a branch only when somebody goes into it. An element stays the same one while its photo or page is in the book, so VoiceOver keeps its place.
@MainActor final class VoiceOver {
    enum Key: Hashable { case cover, side(Cover.Side), chapter(Int), spread(UUID), page(UUID), words(Field), photo(PhotoID), tray(Int), grid, own(String) }

    private weak var view: StageView?
    private var stage: Stage? { view?.stage }
    private var tools: Tools? { stage?.tools as? Tools }
    private var elements: [Key: Spoken] = [:]
    private var known: Facts?
    /// How often the tree had to be made anew.
    private(set) var made = 0
    /// The last announcement.
    fileprivate(set) var said: String?

    init(_ view: StageView) { self.view = view }

    // MARK: What the scene and the book say

    private struct State: Equatable { let scene: Int, kind: ViewKind, problems: [PrintProblem], favourites: Set<String> }
    private struct Facts {
        let state: State, year: YearBook, loose: [Int: [Photo]], spreads: [Spread]
        var numbers: [UUID: Int] = [:]
        /// Where pages and photos are in the lists of the scene, and what it calls the photos of a page, a tray or the cover.
        var pages: [UUID: Int] = [:], photos: [PhotoID: Int] = [:], names: [Home: [String: PhotoID]] = [:]

        func spread(of page: UUID) -> Spread? { spreads.first { $0.left?.id == page || $0.right?.id == page } }
        func page(_ id: UUID) -> Page? { spread(of: id).flatMap { $0.left?.id == id ? $0.left : $0.right } }
        /// The back's photo is in the scene only while the cover lies open.
        func id(_ photo: String, _ home: Home) -> PhotoID { if case .cover(let side) = home { PhotoNames.cover(side, photo) } else { names[home]?[photo] ?? PhotoID(photo: photo) } }
    }

    /// Made once for every scene that differs by more than the camera.
    private var facts: Facts? {
        guard let stage, !stage.scene.pages.isEmpty else { return nil }
        let state = State(scene: stage.sceneNumber, kind: stage.kind, problems: stage.desk.problems, favourites: stage.model.favourites)
        if let known, known.state == state { return known }
        var new = Facts(state: state, year: stage.year, loose: stage.loose, spreads: stage.year.spreads)
        for spread in new.spreads {
            if let left = spread.left { new.numbers[left.id] = spread.leftNumber }
            if let right = spread.right { new.numbers[right.id] = spread.rightNumber }
        }
        for (i, page) in stage.scene.pages.enumerated() { new.pages[page.id] = i }
        for (i, photo) in stage.scene.photos.enumerated() where !photo.id.isInGrid && photo.home != .loose(0) && photo.id.copy != -9 {  // the hidden part around a crop has -9
            new.photos[photo.id] = i; new.names[photo.home, default: [:]][photo.photo.id] = photo.id
        }
        known = new; made += 1
        elements = elements.filter { key, _ in
            switch key {
            case .page(let id): new.numbers[id] != nil
            case .photo(let id): new.photos[id] != nil
            case .words(let field): field.page.map { new.numbers[$0] != nil } ?? true
            case .spread(let id): new.spreads.contains { $0.id == id }
            case .own: false
            default: true
            }
        }
        return new
    }
    private func page(_ id: UUID) -> PageSpot? {
        guard let stage else { return nil }
        if let i = facts?.pages[id], stage.scene.pages.indices.contains(i), stage.scene.pages[i].id == id { return stage.scene.pages[i] }
        return stage.page(id)
    }
    private func photo(_ id: PhotoID) -> PhotoSpot? {
        guard let stage else { return nil }
        if let i = facts?.photos[id], stage.scene.photos.indices.contains(i), stage.scene.photos[i].id == id { return stage.scene.photos[i] }
        return stage.scene.photos.first { $0.id == id }
    }

    // MARK: Where things are, in the stage's points; nil when they are not in sight

    private func seen(_ rect: CGRect?) -> CGRect? {
        guard let rect, let stage else { return nil }
        let part = rect.intersection(CGRect(origin: .zero, size: stage.size))
        return part.isNull || part.width < 0.5 || part.height < 0.5 ? nil : part
    }
    private func seen(_ place: Place?) -> CGRect? { place.flatMap { place in place.opacity > 0.1 ? seen(stage.map { $0.camera.toScreen(place.rect, $0.size) }) : nil } }
    private func union(_ rects: [CGRect?]) -> CGRect? { rects.compactMap { $0 }.reduce(nil) { $0?.union($1) ?? $1 } }

    private func rect(page id: UUID) -> CGRect? {
        // In Flow's rows and wall no page is to be seen, only its photos.
        seen(page(id)?.place) ?? union((facts?.names[.page(id)] ?? [:]).values.map { seen(photo($0)?.place) })
    }
    private func rect(spread id: UUID) -> CGRect? {
        guard let facts, let spread = facts.spreads.first(where: { $0.id == id }) else { return nil }
        return union([spread.left?.id, spread.right?.id].map { id in id.flatMap { rect(page: $0) } })
    }
    private func rect(tray month: Int) -> CGRect? { union((facts?.names[.loose(month)] ?? [:]).values.map { seen(photo($0)?.place) }) }
    private func rect(chapter month: Int) -> CGRect? {
        guard let stage, let facts else { return nil }
        let labels = stage.scene.labels.filter { $0.goal == .month(month) }.map { label -> CGRect? in
            var place = label.place
            place.rect.size.width = stage.view.width(of: label)
            return seen(place)
        }
        return union(labels + facts.spreads.filter { $0.month == month }.map { rect(spread: $0.id) } + [rect(tray: month)])
    }
    private func rect(_ field: Field) -> CGRect? {
        guard let tools, let spot = tools.spot(of: field), spot.place.opacity > 0.1 else { return nil }
        if case .note(_, let id) = field { return seen(spot.notes.first { $0.id == id }.map { tools.onScreen($0.around, on: spot) }) }
        return seen(tools.box(field))
    }
    private func onScreen(_ rect: CGRect?) -> CGRect {
        guard let view, let stage else { return .zero }
        // What is out of sight still needs a place for VoiceOver's cursor.
        let rect = rect ?? CGRect(x: stage.size.width / 2, y: stage.size.height / 2, width: 1, height: 1)
        guard let window = view.window else { return rect }
        return window.convertToScreen(view.convert(rect, to: nil))
    }

    // MARK: The names. Every part is a phrase of its own, so it can be translated as a whole.

    private func listed(_ parts: [String?]) -> String { parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }

    private func name(chapter month: Int) -> String {
        guard let facts else { return "" }
        let pages = facts.spreads.filter { $0.month == month }.count * 2, loose = facts.loose[month]?.count ?? 0
        return listed([facts.year.name(month), facts.year.unreadable.contains(.month(month)) ? String(localized: "cannot be read") : nil,
                       pages > 0 ? String(localized: "\(pages) pages") : String(localized: "\(loose) photos"), pages > 0 && loose > 0 ? String(localized: "\(loose) in Tray") : nil])
    }
    private func name(spread id: UUID) -> String {
        guard let spread = facts?.spreads.first(where: { $0.id == id }) else { return "" }
        return listed([String(localized: "Pages \(spread.leftNumber) and \(spread.rightNumber)"), spread.trip])
    }
    private func name(page id: UUID) -> String {
        guard let facts, let page = facts.page(id), let number = facts.numbers[id] else { return "" }
        let isEmpty = page.placed.isEmpty && page.title.isEmpty && page.text.isEmpty && page.notes == nil
        let spread = facts.spread(of: id), side = spread?.left?.id == id ? String(localized: "Page \(number), left") : String(localized: "Page \(number), right")
        if spread?.isAcross == true { return listed([side, String(localized: "A photo lies across both pages")]) }
        return listed([side,
                       isEmpty ? String(localized: "This page is empty") : String(localized: "\(page.placed.count) photos"), page.title.isEmpty ? nil : name(.title(id))])
    }
    private func name(_ field: Field) -> String {
        guard let tools else { return "" }
        let words = tools.string(field).components(separatedBy: .newlines).joined(separator: " ")
        return switch field {
        case .title, .coverTitle: String(localized: "Title: \(words)")
        case .subtitle: String(localized: "Subtitle: \(words)")
        case .text: String(localized: "Text: \(words)")
        case .caption: String(localized: "Caption: \(words)")
        case .note: String(localized: "Note: \(words)")
        case .spine: String(localized: "Text on the spine: \(words)")
        case .back: String(localized: "Text on the back: \(words)")
        }
    }
    /// With what the print check says about it.
    private func name(whole field: Field) -> String {
        let problem = facts?.state.problems.first { problem in
            switch (problem.kind, field) {
            case (.titleIsCut(let a), .title(let b)), (.textIsCut(let a), .text(let b)): a == b
            case (.captionIsCut(let a, _), .caption(_, let b)): a == b
            case (.noteIsCut(let a, _), .note(_, let b)): a == b
            case (.coverTextIsCut(.front), .coverTitle), (.coverTextIsCut(.front), .subtitle), (.coverTextIsCut(.spine), .spine), (.coverTextIsCut(.back), .back): true
            default: false
            }
        }
        return listed([name(field), problem?.title])
    }
    private func name(_ photo: Photo, _ home: Home) -> String {
        guard let facts else { return "" }
        let shape = abs(photo.aspect - 1) < 0.02 ? String(localized: "Square") : photo.aspect > 1 ? String(localized: "Landscape") : String(localized: "Portrait")
        let caption: String? = if case .page(let page) = home, let words = tools?.string(.caption(page, photo.id)), !words.isEmpty { name(.caption(page, photo.id)) } else { nil }
        let problems = facts.state.problems.compactMap { problem -> String? in
            switch (problem.kind, home) {
            case (.softPhoto(let id, let page), .page(let here)) where id == photo.id && page == here: String(localized: "Too small for its place")
            case (.cutFace(let id, let page), .page(let here)) where id == photo.id && page == here: problem.title
            case (.onFold(let id, let page, _), .page(let here)) where id == photo.id && page == here: problem.title
            case (.missingPhoto(let id, let page), .page(let here)) where id == photo.id && page == here: problem.title
            case (.missingCover(let side), .cover(let here)) where side == here: problem.title
            case (.faceUnderTitle, .cover(.front)): problem.title
            case (.softCover(let side), .cover(let here)) where side == here: String(localized: "Too small for its place")
            case (.cutCoverFace(let side), .cover(let here)) where side == here: problem.title
            default: nil
            }
        }
        let isAcross = home.page.flatMap { facts.spread(of: $0) }?.isAcross == true
        let date = stage?.model.day(of: photo)
        return listed([String(localized: "Photo"), date, shape, facts.state.favourites.contains(photo.id) ? String(localized: "Favourite") : nil, isAcross ? String(localized: "Across both pages") : nil, caption, home.isLoose ? String(localized: "In the tray") : nil] + problems)
    }

    // MARK: The tree

    /// What the stage's children are: the cover, the chapters, what the view adds, and the controls that stick to something.
    func children(and controls: [NSView]) -> [Any] {
        guard let stage, let view, let facts else { return controls }
        let chapters = facts.year.numbers.filter { month in facts.loose[month]?.isEmpty == false || facts.year.unreadable.contains(.month(month)) || facts.spreads.contains { $0.month == month } }
        var all: [Any] = [cover(in: view)] + chapters.map { chapter($0, in: view) }
        if stage.kind == .live {
            // Its photos come and go while the grid scrolls, so they are asked for each time.
            let deeds: () -> [Spoken.Deed] = { [weak self] in self?.deedsOfGrid ?? [] }, kids: (Spoken) -> [Any] = { [weak self] grid in self?.own(in: grid) ?? [] }
            all.append(element(.grid, .group, in: view, name: { String(localized: "Photos") }, place: { [weak self] in self?.rectOfGrid }, deeds: deeds, lasts: false, kids: kids))
        } else { all += own(in: view) }
        // The words that are being typed.
        if let tools, tools.typing != nil { all += NSAccessibility.unignoredChildren(from: [tools.hands!]) }
        return all + controls
    }
    private var rectOfGrid: CGRect? {
        guard let stage else { return nil }
        return union(stage.placement.elements(on: stage).map { seen($0.rect) })
    }
    /// It holds only the photos that are in the window.
    private var deedsOfGrid: [Spoken.Deed] {
        guard let live = stage?.placement as? LivePlacement else { return [] }
        func deed(_ name: String, _ step: Double) -> Spoken.Deed? {
            guard let stage, live.canScroll(step, on: stage) else { return nil }
            return Spoken.Deed(name: name) { [weak self] in live.scroll(step, on: stage) { if let grid = self?.elements[.grid] { NSAccessibility.post(element: grid, notification: .layoutChanged) } } }
        }
        return [deed(String(localized: "Next Photos"), 1), deed(String(localized: "Previous Photos"), -1)].compactMap { $0 }
    }
    private func own(in parent: Any) -> [Any] {
        guard let stage else { return [] }
        return stage.placement.elements(on: stage).map { thing in element(.own(thing.id), .button, in: parent, name: { thing.name }, place: { [weak self] in self?.seen(thing.rect) }, press: thing.press) }
    }

    /// The element for this, the same one as before if there was one.
    private func element(_ key: Key, _ role: NSAccessibility.Role, in parent: Any, name: @escaping () -> String, place: @escaping () -> CGRect?, press: (() -> Void)? = nil, isSelected: @escaping () -> Bool = { false },
                         deeds: @escaping () -> [Spoken.Deed] = { [] }, lasts: Bool = true, kids: ((Spoken) -> [Any])? = nil) -> Spoken {
        let element = elements[key] ?? Spoken(key)
        elements[key] = element
        element.setAccessibilityRole(role); element.setAccessibilityParent(parent)
        element.name = name; element.place = place; element.press = press; element.isSelected = isSelected; element.deeds = deeds; element.kids = kids
        element.onScreen = { [weak self] in self?.onScreen($0) ?? .zero }
        element.version = { [weak self] in lasts ? self?.facts.map { _ in self?.made ?? 0 } : nil }
        return element
    }

    private func chapter(_ month: Int, in parent: Any) -> Spoken {
        element(.chapter(month), .group, in: parent, name: { [weak self] in self?.name(chapter: month) ?? "" }, place: { [weak self] in self?.rect(chapter: month) },
                press: { [weak self] in self?.stage?.fly(to: .month(month)) }, kids: { [weak self] chapter in
            guard let self, let facts else { return [] }
            return facts.spreads.filter { $0.month == month }.map { self.spread($0.id, in: chapter) } + (facts.loose[month]?.isEmpty == false ? [tray(month, in: chapter)] : [])
        })
    }
    private func spread(_ id: UUID, in parent: Any) -> Spoken {
        element(.spread(id), .group, in: parent, name: { [weak self] in self?.name(spread: id) ?? "" }, place: { [weak self] in self?.rect(spread: id) },
                press: { [weak self] in self?.stage?.fly(to: .spread(id)) }, deeds: { [weak self] in self?.deeds(spread: id) ?? [] }, kids: { [weak self] spread in
            guard let self, let now = facts?.spreads.first(where: { $0.id == id }) else { return [] }
            return [now.left, now.right].compactMap { $0 }.map { self.page($0.id, in: spread) }
        })
    }
    private func page(_ id: UUID, in parent: Any) -> Spoken {
        element(.page(id), .group, in: parent, name: { [weak self] in self?.name(page: id) ?? "" }, place: { [weak self] in self?.rect(page: id) },
                press: { [weak self] in self?.on(page: id) { $0.stage.select(nil, page: id) } },
                isSelected: { [weak self] in self?.stage.map { $0.focused.page == id && $0.focused.photo == nil } ?? false }, deeds: { [weak self] in self?.deeds(page: id) ?? [] }, kids: { [weak self] page in
            guard let self, let now = facts?.page(id) else { return [] }
            var all: [Spoken] = []
            let waits = facts?.spread(of: id)?.isAcross == true  // under a photo across both pages
            if !waits, !now.title.isEmpty { all.append(words(.title(id), in: page)) }
            if !waits, !now.text.isEmpty { all.append(words(.text(id), in: page)) }
            for placed in now.inOrder {
                all.append(photo(placed.photo, .page(id), in: page))
                if placed.caption?.isEmpty == false { all.append(words(.caption(id, placed.id), in: page)) }
            }
            return all + (now.notes ?? []).map { self.words(.note(id, $0.id), in: page) }
        })
    }
    private func words(_ field: Field, in parent: Any) -> Spoken {
        element(.words(field), .staticText, in: parent, name: { [weak self] in self?.name(whole: field) ?? "" }, place: { [weak self] in self?.rect(field) },
                // A click on a note takes it, one on other words puts the cursor there.
                press: { [weak self] in self?.on(field) { if field.part == .notes { $0.select(note: field) } else { $0.type(field) } } },
                isSelected: { [weak self] in self?.tools.map { $0.note == field || $0.typing == field } ?? false }, deeds: { [weak self] in
            guard let self, field.part == .notes else { return [] }
            return [.init(name: field.edit) { self.on(field) { $0.type(field) } }, .init(name: String(localized: "Remove Note")) { self.on(field) { $0.select(note: field); $0.removeNote() } }]
        })
    }
    private func photo(_ photo: Photo, _ home: Home, in parent: Any) -> Spoken {
        let id = facts?.id(photo.id, home) ?? PhotoID(photo: photo.id)
        return element(.photo(id), .image, in: parent, name: { [weak self] in self?.name(photo, home) ?? "" }, place: { [weak self] in self?.seen(self?.photo(id)?.place) },
                       press: { [weak self] in self?.on(photo, id, home, onPages: false) { _ in } },
                       isSelected: { [weak self] in self?.stage?.focused.photo == id }, deeds: { [weak self] in self?.deeds(photo, id, home) ?? [] })
    }
    private func tray(_ month: Int, in parent: Any) -> Spoken {
        element(.tray(month), .group, in: parent, name: { [weak self] in self.map { $0.listed([String(localized: "In the tray"), String(localized: "\($0.facts?.loose[month]?.count ?? 0) photos")]) } ?? "" },
                place: { [weak self] in self?.rect(tray: month) }, kids: { [weak self] tray in
            guard let self else { return [] }
            return (facts?.loose[month] ?? []).map { self.photo($0, .loose(month), in: tray) }
        })
    }

    private func cover(in parent: Any) -> Spoken {
        let front = facts?.spreads[0].id
        return element(.cover, .group, in: parent, name: { String(localized: "Cover") }, place: { [weak self] in self?.union([front, Tools.spineID, Tools.backID].map { $0.flatMap { self?.rect(page: $0) } }) },
                       press: { [weak self] in if let front { self?.stage?.fly(to: .spread(front)) } }, kids: { [weak self] cover in
            guard let self else { return [] }
            return [Cover.Side.front, .spine, .back].map { self.side($0, in: cover) }
        })
    }
    private func side(_ side: Cover.Side, in parent: Any) -> Spoken {
        element(.side(side), .group, in: parent, name: { side == .front ? String(localized: "Front of the cover") : side == .spine ? String(localized: "Spine") : String(localized: "Back of the cover") },
                place: { [weak self] in self?.tools?.id(of: side).flatMap { self?.seen(self?.page($0)?.place) } }, press: { [weak self] in self?.on(side) { _ in } },
                isSelected: { [weak self] in self?.tools.map { $0.side == side && $0.stage.focused.photo == nil } ?? false }, kids: { [weak self] board in
            guard let self, let cover = facts?.year.cover else { return [] }
            let fields: [Field] = switch side { case .front: cover.design.hasWords ? [.coverTitle, .subtitle] : []; case .spine: [.spine]; case .back: [.back] }
            let picture = side == .front ? cover.front : side == .back ? cover.back : nil
            return fields.filter { self.tools?.string($0).isEmpty == false }.map { self.words($0, in: board) } + (picture.map { [self.photo($0.photo, .cover(side), in: board)] } ?? [])
        })
    }

    // MARK: Doing things, with the functions the menus use

    /// Opens the page and does it there.
    private func on(page id: UUID, onPages: Bool = true, _ act: @escaping (Tools) -> Void) {
        guard let stage, let tools, let spread = facts?.spread(of: id)?.id else { return }
        stage.arrive(at: spread, onPages: onPages) { act(tools) }
    }
    /// The same for a part of the cover, which opens for the spine and the back.
    private func on(_ side: Cover.Side, _ act: @escaping (Tools) -> Void) {
        guard let stage, let tools, let cover = facts?.spreads[0].id else { return }
        stage.arrive(at: cover, onPages: true) {
            if side != .front, !tools.isCoverOpen { tools.openCover(true) }
            tools.select(side)
            act(tools)
        }
    }
    private func on(_ field: Field, _ act: @escaping (Tools) -> Void) {
        if let page = field.page { return on(page: page, act) }
        let side: Cover.Side = switch field { case .back: .back; case .spine: .spine; default: .front }
        on(side, act)
    }
    /// Selects the photo as a click does, then does it.
    private func on(_ photo: Photo, _ id: PhotoID, _ home: Home, onPages: Bool = true, _ act: @escaping (Tools) -> Void) {
        guard let stage, let tools, let facts else { return }
        switch home {
        case .page(let page): on(page: page, onPages: onPages) { $0.stage.select(id, page: page); act($0) }
        case .cover(let side): on(side) { $0.stage.select(id, page: $0.id(of: side)); act($0) }
        case .loose(let month):
            // The double page the tray lies under, or the one with the photos taken closest to it.
            func far(_ spread: Spread) -> Double { [spread.left, spread.right].compactMap { $0 }.flatMap(\.placed).map { abs($0.photo.date.timeIntervalSince(photo.date)) }.min() ?? .infinity }
            let mine = facts.spreads.filter { $0.month == month }
            guard let spread = mine.first(where: { $0.id == stage.focused.spread && stage.focused.isClose }) ?? mine.min(by: { far($0) < far($1) }) else {
                stage.fly(to: .month(month))
                stage.select(id, page: nil)
                return act(tools)
            }
            stage.arrive(at: spread.id) { stage.select(id, page: nil); act(tools) }
        }
    }

    private func deeds(spread id: UUID) -> [Spoken.Deed] {
        guard let tools else { return [] }
        func deed(_ name: String, _ act: @escaping (Tools) -> Void) -> Spoken.Deed { .init(name: name) { [weak self] in self?.stage?.arrive(at: id) { act(tools) } } }
        var all: [Spoken.Deed] = []
        if tools.canMoveSpread(id, -1) { all.append(deed(String(localized: "Move Double Page Back")) { $0.moveSpread(id, -1) }) }
        if tools.canMoveSpread(id, 1) { all.append(deed(String(localized: "Move Double Page Forward")) { $0.moveSpread(id, 1) }) }
        if tools.canChangeSpread(id) {
            all.append(deed(String(localized: "Add Empty Double Page")) { $0.addSpread(after: id) })
            all.append(deed(String(localized: "Remove Double Page")) { $0.removeSpread(id) })
        }
        return all
    }
    private func deeds(page id: UUID) -> [Spoken.Deed] {
        guard let tools, let page = facts?.page(id) else { return [] }
        func deed(_ name: String, _ act: @escaping (Tools) -> Void) -> Spoken.Deed { .init(name: name) { [weak self] in self?.on(page: id) { $0.stage.select(nil, page: id); act($0) } } }
        let isAcross = facts?.spread(of: id)?.isAcross == true
        var all = (isAcross ? [] : [Field.title(id), .text(id)]).map { field in deed(tools.string(field).isEmpty ? field.add : field.edit) { $0.type(field) } }
        all.append(deed(asExtra(String(localized: "Add Note"), tools.hasLockedWords)) { $0.addNote() })
        if !page.placed.isEmpty { all += [deed(String(localized: "Next Layout")) { $0.nextLayout(1) }, deed(String(localized: "Previous Layout")) { $0.nextLayout(-1) }] }
        if isAcross || page.placed.count == 1 { all.append(deed(acrossName(isAcross)) { $0.setAcross(!isAcross) }) }
        all.append(deed(String(localized: "Add Empty Page")) { $0.addPage() })
        let mine = facts?.year.months.first { $0.pages.contains { $0.id == id } }?.pages.map(\.id) ?? []
        if let first = mine.first, first != id { all.append(deed(String(localized: "Move Page Back")) { $0.movePage(-1) }) }
        if let last = mine.last, last != id { all.append(deed(String(localized: "Move Page Forward")) { $0.movePage(1) }) }
        if !mine.isEmpty { all.append(deed(String(localized: "Remove Page")) { $0.removePage() }) }
        return all
    }
    private func acrossName(_ isAcross: Bool) -> String { isAcross ? String(localized: "Put Back on One Page") : String(localized: "Lay across Both Pages") }
    private func deeds(_ photo: Photo, _ id: PhotoID, _ home: Home) -> [Spoken.Deed] {
        guard let tools else { return [] }
        func deed(_ name: String, onPages: Bool = true, _ act: @escaping (Tools) -> Void) -> Spoken.Deed { .init(name: name) { [weak self] in self?.on(photo, id, home, onPages: onPages, act) } }
        let crop = deed(String(localized: "Choose Visible Part")) { tools in
            tools.startCrop()
            if tools.cropping != nil { tools.stage.say(String(localized: "The arrow keys move the photo, plus and minus zoom it, Return keeps it.")) }
        }
        let replace = deed(String(localized: "Replace…")) { if $0.open != .photos { $0.show(.photos) } }
        let toCover = deed(String(localized: "Put Photo on Cover"), onPages: false) { $0.putOnCover() }
        switch home {
        case .loose(let month):
            var all: [Spoken.Deed] = []
            if facts?.spreads.contains(where: { $0.month == month }) == true { all.append(deed(String(localized: "Put on Page"), onPages: false) { $0.putOnPage(photo) }) }
            all.append(toCover)
            if tools.canRemoveFromBook(photo) { all.append(deed(String(localized: "Remove from Book"), onPages: false) { $0.removeFromBook(photo) }) }
            return all
        case .cover: return [crop, replace, deed(String(localized: "Take off the Cover")) { $0.removePhoto() }]
        case .page(let page):
            let caption = Field.caption(page, photo.id)
            var all = [deed(String(localized: "Take off the Page"), onPages: false) { $0.removePhoto() }]
            if tools.page(beside: page, -1) != nil { all.append(deed(String(localized: "Move Photo to Page Before"), onPages: false) { $0.movePhoto(-1) }) }
            if tools.page(beside: page, 1) != nil { all.append(deed(String(localized: "Move Photo to Next Page"), onPages: false) { $0.movePhoto(1) }) }
            if tools.photo(beside: photo.id, -1) != nil { all.append(deed(String(localized: "Swap with Photo Before"), onPages: false) { $0.swapPhoto(-1) }) }
            if tools.photo(beside: photo.id, 1) != nil { all.append(deed(String(localized: "Swap with Next Photo"), onPages: false) { $0.swapPhoto(1) }) }
            let isAcross = facts?.spread(of: page)?.isAcross == true
            all.append(deed(acrossName(isAcross)) { $0.setAcross(!isAcross) })
            return all + [deed(String(localized: "Next Layout")) { $0.nextLayout(1) }, deed(String(localized: "Previous Layout")) { $0.nextLayout(-1) }, crop,
                          deed(asExtra(tools.string(caption).isEmpty ? caption.add : caption.edit, tools.isLocked(caption))) { $0.type(caption) },
                          deed(asExtra(String(localized: "Add Note on Photo"), tools.hasLockedWords)) { $0.addWordsOnPhoto() }, replace, toCover]
        }
    }

    // MARK: Telling that something changed

    private var told: (year: YearBook, kind: ViewKind, spread: UUID?)?  // no spread behind the closed back
    /// VoiceOver looks at the stage again when the book, the view or the open pages are others, but only if it ever did.
    func sceneChanged() {
        guard made > 0, let view, view.window != nil, let stage, tools?.typing == nil else { return }
        let now = (stage.year, stage.kind, stage.focused.isAtBack ? nil : stage.focused.spread)
        if let told, told.kind == now.1, told.spread == now.2, told.year == now.0 { return }
        told = now
        NSAccessibility.post(element: view, notification: .layoutChanged)
    }
}

/// One thing VoiceOver can stop at. It looks up its name and its place whenever it is asked, so nothing has to be done for it while the camera moves.
final class Spoken: NSAccessibilityElement {
    struct Deed { let name: String, act: () -> Void }
    let key: VoiceOver.Key
    fileprivate var name: () -> String = { "" }, place: () -> CGRect? = { nil }, onScreen: (CGRect?) -> CGRect = { _ in .zero }
    fileprivate var press: (() -> Void)?, isSelected: () -> Bool = { false }, deeds: () -> [Deed] = { [] }, kids: ((Spoken) -> [Any])?
    /// The tree the children belong to; nil when they are not to be kept.
    fileprivate var version: () -> Int? = { nil }
    private var made: (version: Int, kids: [Any])?

    init(_ key: VoiceOver.Key) { self.key = key; super.init() }

    var isInSight: Bool { place() != nil }
    override func accessibilityLabel() -> String? { name() }
    override func accessibilityFrame() -> NSRect { onScreen(place()) }
    override func accessibilityHelp() -> String? { isInSight ? nil : String(localized: "Out of sight. Press to go there.") }
    override func isAccessibilitySelected() -> Bool { isSelected() }
    override func accessibilityChildren() -> [Any]? {
        guard let kids else { return nil }
        guard let version = version() else { return kids(self) }
        if let made, made.version == version { return made.kids }
        let new = kids(self)
        made = (version, new)
        return new
    }
    override func accessibilityPerformPress() -> Bool { guard let press else { return false }; press(); return true }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        deeds().map { deed in NSAccessibilityCustomAction(name: deed.name) { deed.act(); return true } }
    }
}

extension Page {
    /// Its photos as one reads: row by row, each row from the left. A photo whose middle is beside the first one of a row belongs to it.
    var inOrder: [Placed] {
        var rows: [[Placed]] = []
        for (_, placed) in placed.enumerated().sorted(by: { ($0.element.slot.y, $0.offset) < ($1.element.slot.y, $1.offset) }) {
            if let first = rows.last?.first, placed.slot.y + placed.slot.height / 2 < first.slot.y + first.slot.height || placed.slot == .none { rows[rows.count - 1].append(placed) } else { rows.append([placed]) }
        }
        return rows.flatMap { row in row.enumerated().sorted { ($0.element.slot.x, $0.element.slot.y, $0.offset) < ($1.element.slot.x, $1.element.slot.y, $1.offset) }.map(\.element) }
    }
}

// MARK: The stage's part

extension Stage {
    /// Flow shows several double pages at once; in the other views it is asked about the open one.
    func isInSight(_ spread: UUID) -> Bool {
        if kind != .flow { return true }
        let pages = scene.pages.filter { $0.spread == spread }, homes = Set(pages.map { $0.month == nil ? Home.cover(.front) : .page($0.id) })
        let rects = camera.morph == 1 ? pages.map(\.place.rect) : scene.photos.filter { homes.contains($0.home) }.map(\.place.rect)
        guard let first = rects.first else { return false }
        return CGRect(x: 0, y: 60, width: size.width, height: max(size.height - 120, 1)).contains(camera.toScreen(rects.reduce(first) { $0.union($1) }, size).middle)
    }

    /// Opens a double page if it is not open yet, and does something there as soon as it is. With `onPages` Flow shows its pages for it, not its rows.
    func arrive(at spread: UUID, onPages: Bool = false, _ act: @escaping () -> Void) {
        func isThere(after time: Double) -> Bool {
            if isFlying { return false }
            switch kind {
            case .flow: return camera.morph == 1 && focused.isClose || camera.morph == 0 && !onPages
            // The leaf has to lie down first; it starts to turn with the next frame.
            case .book where time < 0.1 && !reduceMotion || (placement as? BookPlacement)?.turner.leaves.isResting == false: return false
            default: return focused.isClose && focused.spread == spread && !focused.isAtBack
            }
        }
        if isThere(after: 1), isInSight(spread) { return act() }
        if onPages { (placement as? FlowPlacement)?.openPages(self) }
        fly(to: .spread(spread))
        if isThere(after: 0) { return act() }
        arrival = (0, { time in if !isThere(after: time) { return false }; act(); return true })
        wake()
    }
    /// For every frame, after the camera has moved.
    func goOnArriving(_ dt: Double) {
        guard var now = arrival else { return }
        arrival = nil  // what is done there may send the camera on
        now.time += dt
        if !now.act(now.time), now.time < 4 { arrival = now }
    }

    /// Says in a few words what was done with a key or through VoiceOver. Whoever does it with the pointer sees it.
    func say(_ what: String) {
        if isByPointer { return }
        view.voice.said = what
        guard let window = view.window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: what, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    /// The event at hand is the pointer's. The last one stays known, also long after it.
    private var isByPointer: Bool {
        guard let event = NSApp?.currentEvent, ProcessInfo.processInfo.systemUptime - event.timestamp < 0.5 else { return false }
        return [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged].contains(event.type)
    }
}
