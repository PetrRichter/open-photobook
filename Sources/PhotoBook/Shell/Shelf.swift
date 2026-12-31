import BookCore
import SwiftUI

/// What the bookshelf at the left holds, with the form for a new book, and the questions before a book is renamed, deleted or replaced.
@MainActor @Observable final class BookShelf {
    enum Kind: CaseIterable { case albums, dates }
    private let model: BookModel
    private unowned let stage: Stage

    private(set) var isOpen = false { didSet { door.set(isOpen ? true : nil, stage.reduceMotion ? nil : Rail.spring) } }
    /// What the window shows of it.
    let door = Doorway<Bool>()
    /// Goes up when it has been closed for a second, and the window then has a new, empty shelf: one that was closed while it was still coming was once left standing.
    private(set) var sweeps = 0
    /// The form for a new book, in place of all books.
    private(set) var isNew = false
    /// The form is open, whose name field has the keys.
    var hasForm: Bool { isOpen && isNew && !isChoosingSize }
    /// The versions of the open book, in place of all books.
    private(set) var showsVersions = false
    /// The chapters of the open book, in place of all books.
    private(set) var showsChapters = false
    /// Albums or days are being chosen for the open book, as for a new one: for more chapters, or for one it has.
    enum Use: Equatable { case newChapters, chapter(Int) }
    private(set) var use: Use?
    var name = ""
    var kind = Kind.albums
    /// What the book is made for; nil while only its shape is decided.
    private(set) var size: PrintProduct?
    var shape = PrintProduct.Shape.square
    /// The printers and their sizes, in place of the form.
    private(set) var isChoosingSize = false
    /// The chosen albums, and the folders that show what is in them.
    private(set) var picked: Set<String> = []
    var unfolded: Set<String> = []
    /// What is searched for in the list of albums.
    var words = ""
    /// The first and the last day.
    var from: Date = BookShelf.weekAgo
    var to = Date.now
    private static var weekAgo: Date { Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now }

    /// What the choice would make; nil while that is worked out.
    struct Plan { let choice: Choice, name: String, chapters: [OwnBook.Chapter], photos: Int, first: Photo?
        /// About how many pages it will have when nobody wishes for a number.
        let pages: Int
        /// The photos of each chapter, for counting its pages again.
        let parts: [[Photo]], clocks: Clocks
    }
    private(set) var plan: Plan?
    /// How many pages the new book shall have; nil makes as many as its photos need.
    var length: Int?
    /// What comes of the wish; nil without one, and until it is counted.
    private(set) var likely: Likely?
    struct Wished: Equatable { let choice: Choice?, length: Int? }
    var wished: Wished { Wished(choice: plan?.choice, length: length) }
    func countWish() async {
        likely = nil
        guard let plan, let length, !plan.chapters.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(150))  // the next digit
        if Task.isCancelled { return }
        let new = await Task.detached { BookCore.likely(plan.chapters, photos: plan.parts, clocks: plan.clocks, length: length) }.value
        if !Task.isCancelled { likely = new }
    }

    var isRenaming = false
    var isDeleting = false
    var isStartingOver = false
    var isRenamingChapter = false
    var newName = ""
    /// A name of nothing but spaces is none.
    var lacksName: Bool { newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// One of the questions is open. From the menus they come without the shelf.
    var isAsking: Bool { isRenaming || isDeleting || isReplacing || isStartingOver || isRenamingChapter }

    init(_ stage: Stage) { self.stage = stage; model = stage.model }

    /// The printer and size chosen for the last new book, for the next one to begin with; a test has its own settings.
    static let lastSize = "lastSize"
    @ObservationIgnored var settings = UserDefaults.standard
    /// The form has begun with that already.
    @ObservationIgnored private var hasBegun = false
    private func begin() {
        if hasBegun { return }
        hasBegun = true
        if let id = settings.string(forKey: Self.lastSize), let last = PrintProduct.all.first(where: { $0.id == id }) { size = last; shape = last.shape }
    }

    /// Another book of one's own belongs to the extras.
    var isNewLocked: Bool { !stage.shop.extras.allowsBook(beside: model.books.count) }
    /// Why the offer comes although one such book could be made. Whoever chose the wrong days for the first one reads here how to start again.
    static var oneIsFree: String { String(localized: "One trip or album book is free, and years always are. To make another, delete that one or unlock all extras.") }
    func open() {
        guard !isNewLocked else { return stage.shop.offer(because: Self.oneIsFree) { self.open() } }
        if !isOpen || !isNew { plan = nil }  // photos may have come since
        if model.canChange { makeWay(); begin(); words = ""; move { show(form: true) } }
    }
    /// All books, at the left; again, and it folds away.
    func toggle() {
        if isOpen { return close() }
        if model.canChange { makeWay(); look(); move { show() } }
    }
    func showAll() { look(); move { show() } }
    private func look() { started = model.started; kept = model.kept }
    /// One of its pages; without a word all books.
    private func show(form: Bool = false, versions: Bool = false, chapters: Bool = false, use: Use? = nil) {
        if self.use != nil, use == nil { picked = []; plan = nil; words = "" }  // what was chosen for a chapter is no beginning of a new book
        isNew = form; isChoosingSize = false; showsVersions = versions; showsChapters = chapters; self.use = use; isOpen = true
    }
    func close() {
        guard isOpen else { return }
        move { isOpen = false }
        let last = door.openings
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if let self, !self.isOpen, self.door.openings == last { self.sweeps += 1 }
        }
    }
    /// One panel at a time, and nothing half done in the book behind it.
    private func makeWay() { stage.tools?.finish(); stage.desk.close() }
    private func move(_ change: () -> Void) { withAnimation(stage.reduceMotion ? nil : Rail.spring, change) }

    // MARK: All books

    /// The years that have pages. The others only wait in Apple Photos.
    private(set) var started: Set<Int> = []
    /// Of the others those that were started over: the way back is in their versions.
    private(set) var kept: Set<Int> = []
    /// What is known of each book, so that it is there at once the next time.
    private(set) var glances: [Int: BookModel.Glance] = [:]
    func look(at number: Int) async { glances[number] = await model.glance(number) }

    func choose(_ number: Int) {
        close()
        // Also the open one: another that is still on its way must not come up over it.
        if model.year.year != number { stage.changeYear(number) } else { Task { await model.open(number) } }
    }
    /// Only the open book can be renamed, deleted or started over, so it is opened first; after the question the one from before opens again.
    func ask(toRename book: OwnBook) { onceOpen(book.number, comesBack: true) { self.newName = book.name; self.isRenaming = true } }
    func ask(toDelete book: OwnBook) { onceOpen(book.number, comesBack: true) { if self.model.canDelete { self.isDeleting = true } else { self.goHome() } } }
    func ask(toStartOver year: Int) { onceOpen(year, comesBack: true) { if self.model.canStartOver { self.isStartingOver = true } else { self.goHome() } } }
    private func onceOpen(_ number: Int, comesBack: Bool = false, _ act: @escaping () -> Void) {
        let before = model.year.year
        home = nil
        if before == number { stage.tools?.finish(); act(); return }
        stage.change {
            await self.model.open(number)
            guard self.model.year.year == number else { return }
            if comesBack { self.home = before }
            act()
        }
    }
    /// The book that was open before one had to be opened for a question.
    @ObservationIgnored private var home: Int?
    /// Back to it, also when the answer was no.
    func goHome() { if let home { stage.changeYear(home) }; home = nil }

    /// Covers and albums are larger here than in the side bar.
    private(set) var pictures: [String: CGImage] = [:]
    @ObservationIgnored private var wanted: Set<String> = []
    func picture(_ photo: Photo) -> CGImage? {
        if let known = pictures[photo.id] { return known }
        if wanted.insert(photo.id).inserted {
            Task {
                if let quick = await model.library.quick(photo.id, pixels: 400) { pictures[photo.id] = quick }
                if (pictures[photo.id].map { max($0.width, $0.height) } ?? 0) < 280, let fine = try? await model.library.image(photo.id, pixels: 400) { pictures[photo.id] = fine }
            }
        }
        return nil
    }
    /// The first photo of an album, and how many it has.
    private(set) var faces: [String: (first: Photo?, count: Int)] = [:]
    /// Counts how often photos and albums came while the app was open. Until they are looked up again, what was known shows.
    private(set) var looks = 0
    @ObservationIgnored private var seen: [String: Int] = [:]
    func lookAgain(_ edited: Set<String>) {
        looks += 1; plan = nil
        for id in edited { pictures[id] = nil; wanted.remove(id) }
    }
    func look(into album: Album) async {
        guard seen[album.id] != looks, let first = album.albums.first else { return }
        seen[album.id] = looks
        let photos = await model.library.photos(in: first.id)
        faces[album.id] = (photos.first, photos.count)
    }

    // MARK: Versions of the open book

    private(set) var versions: [BookVersion] = []
    /// The one that is being renamed or deleted.
    private var asked: BookVersion?
    var isRenamingVersion = false
    var isDeletingVersion = false

    func showVersions(of number: Int) { onceOpen(number) { self.showVersions() } }
    private func showVersions() { makeWay(); versions = model.versions; move { show(versions: true) } }
    /// The list shows it, wherever this was asked for.
    func keepVersion() { stage.tools?.finish(); model.keepVersion(); showVersions() }
    func goBack(to version: BookVersion) { close(); stage.change { self.model.goBack(to: version) } }
    func ask(toRename version: BookVersion) { asked = version; newName = version.name ?? ""; isRenamingVersion = true }
    func ask(toDelete version: BookVersion) { asked = version; isDeletingVersion = true }
    func renameVersion() { if let asked { model.rename(asked, to: newName); versions = model.versions } }
    func deleteVersion() { if let asked { model.delete(asked); versions = model.versions } }

    // MARK: Chapters of the open book

    func showChapters(of number: Int) { onceOpen(number) { self.showChapters() } }
    func showChapters() { if model.year.own != nil, model.canChange { makeWay(); move { show(chapters: true) } } }
    /// The chapter that is being renamed.
    private var askedChapter = 0
    func ask(toRenameChapter number: Int) { stage.tools?.finish(); askedChapter = number; newName = model.year.name(number); isRenamingChapter = true }
    func renameChapter() {
        let number = askedChapter
        model.edit { year in
            year.renameChapter(number, to: self.newName)
            return Set((year.month(number)?.pages ?? []).filter(\.needsLayout).map(\.id))
        }
    }
    /// Albums or days for more chapters at the end; it begins with the day after the last one.
    func addChapters() { choosePhotos(.newChapters, like: model.year.own?.chapters.last, isAfter: true) }
    /// Another album or other days for a chapter, whose name and pages stay.
    func choosePhotos(for number: Int) {
        guard let own = model.year.own, own.chapters.indices.contains(number - 1) else { return }
        choosePhotos(.chapter(number), like: own.chapters[number - 1], isAfter: false)
    }
    private func choosePhotos(_ use: Use, like chapter: OwnBook.Chapter?, isAfter: Bool) {
        guard model.canChange else { return }
        makeWay()
        picked = []; words = ""; plan = nil
        kind = chapter == nil || chapter?.album != nil ? .albums : .dates
        if let end = chapter?.to {
            // The end is the first moment that is no longer in it.
            let last = Calendar.current.date(byAdding: .day, value: -1, to: end) ?? end
            from = isAfter ? end : chapter?.from ?? last
            to = isAfter ? end : last
        }
        move { show(use: use) }
    }
    func usePhotos() {
        guard canMake, let plan, let use else { return }
        model.edit { year in
            switch use {
            case .newChapters: year.addChapters(plan.chapters)
            case .chapter(let number): if let chapter = plan.chapters.first { year.takeChapter(number, from: chapter) }
            }
            return []
        }
        showChapters()
    }

    // MARK: A new book

    func has(_ album: Album) -> Bool { album.albums.contains { picked.contains($0.id) } }
    func hasAll(_ album: Album) -> Bool { !album.albums.isEmpty && album.albums.allSatisfy { picked.contains($0.id) } }
    /// It is in the open book already. It may be chosen again: albums share photos on purpose.
    func isChapter(_ album: Album) -> Bool { use == .newChapters && !album.isFolder && model.year.own?.chapters.contains { $0.album == album.id } == true }
    /// One chapter takes its photos from one album.
    var takesOne: Bool { if case .chapter = use { true } else { false } }
    /// A folder stands for every album in it.
    func pick(_ album: Album) {
        let ids = album.albums.map(\.id)
        if takesOne {
            if !album.isFolder { picked = Set(ids) } else if unfolded.remove(album.id) == nil { unfolded.insert(album.id) }
            return
        }
        if hasAll(album) { picked.subtract(ids) } else { picked.formUnion(ids) }
    }
    /// The rows of the list, folders before what is in them.
    var rows: [(item: Album, depth: Int)] { rowsInSight(model.folders, sought, name: \.name, inside: { $0.children ?? [] }, isUnfolded: { self.unfolded.contains($0.id) }) }
    var sought: String { hasSearch ? words.trimmingCharacters(in: .whitespaces) : "" }
    var hasSearch: Bool { model.folders.flatMap(\.albums).count >= AlbumSearch.least }

    struct Choice: Equatable { let kind: Kind, picked: Set<String>, from, to: Date, use: Use? }
    var choice: Choice { Choice(kind: kind, picked: picked, from: from, to: to, use: use) }

    /// The photos are counted again when the choice changes, and when others came to the library.
    struct ToCount: Equatable { let choice: Choice, looks: Int }
    var toCount: ToCount { ToCount(choice: choice, looks: looks) }

    func chooseSize() { move { isChoosingSize = true } }
    func showForm() { move { isChoosingSize = false } }
    func choose(_ product: PrintProduct) { size = product; shape = product.shape; showForm() }
    func decideLater(_ shape: PrintProduct.Shape) { size = nil; self.shape = shape; showForm() }
    /// The chosen printer's book of another shape: the size it was before in that shape, or else the first one.
    func choose(_ new: PrintProduct.Shape) {
        if let now = size, new != now.shape {
            left[now.shape] = now
            let known = left[new]
            size = known?.printer == now.printer ? known : now.other(new)
        }
        shape = new
    }
    @ObservationIgnored private var left: [PrintProduct.Shape: PrintProduct] = [:]
    /// Until a printer is chosen it is Saal's first one, as ever.
    var product: PrintProduct { size ?? PrintProduct.saal28.other(shape) ?? .saal28 }

    /// Looks up the photos of the choice. Cancelled when the choice changes meanwhile.
    func count() async {
        let asked = choice
        if plan?.choice == asked { return }  // the form was only away for a moment
        // A photo is in the book once: a new chapter gets only what no other has.
        let taken: Set<String> = asked.use == .newChapters ? photosInBook : []
        plan = nil
        let new: Plan
        switch asked.kind {
        case .albums:
            var albums: [(id: String, name: String, photos: [Photo])] = [], seen: Set<String> = []
            for album in model.folders.flatMap(\.albums) where asked.picked.contains(album.id) && seen.insert(album.id).inserted {
                albums.append((album.id, album.name, await model.library.photos(in: album.id)))
                if Task.isCancelled { return }
            }
            let clocks = await model.library.clocks(albums.flatMap(\.photos)), chapters = OwnBook.chapters(of: albums, clocks: clocks, dividesOne: asked.use == nil)
            // The estimates, too, are only for the photos that are still free.
            let photos = Dictionary(albums.map { ($0.id, $0.photos.filter { !taken.contains($0.id) }) }) { a, _ in a }
            let parts = await Self.parts(chapters, clocks) { $0.album.flatMap { photos[$0] } ?? [] }, pages = await Self.pages(chapters, parts, clocks)
            new = Plan(choice: asked, name: name(of: asked.picked), chapters: chapters, photos: Set(photos.values.joined().map(\.id)).count, first: albums.first?.photos.first, pages: pages, parts: parts, clocks: clocks)
        case .dates:
            let calendar = Calendar.current, first = calendar.startOfDay(for: min(asked.from, asked.to)), last = calendar.startOfDay(for: max(asked.from, asked.to))
            let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last
            let photos = await model.library.photos(from: first, to: end), clocks = await model.library.clocks(photos), name = OwnBook.name(from: first, to: last)
            var chapters = OwnBook.chapters(byDate: photos, from: first, to: end, clocks: clocks)
            if case .chapter = asked.use, !chapters.isEmpty { chapters = [OwnBook.Chapter(name: name, album: nil, from: first, to: end)] }
            let free = photos.filter { !taken.contains($0.id) }
            let parts = await Self.parts(chapters, clocks) { _ in free }, pages = await Self.pages(chapters, parts, clocks)
            new = Plan(choice: asked, name: name, chapters: chapters, photos: free.count, first: photos.first, pages: pages, parts: parts, clocks: clocks)
        }
        if !Task.isCancelled, asked == choice { plan = new }
    }
    /// On its pages, and in the trays of its chapters.
    private var photosInBook: Set<String> {
        var ids: Set<String> = []
        for page in model.year.pages { ids.formUnion(page.placed.map(\.id)) }
        for photos in model.loose.values { ids.formUnion(photos.map(\.id)) }
        return ids
    }
    /// Away from the main thread: a year has many thousands of photos.
    private static func parts(_ chapters: [OwnBook.Chapter], _ clocks: Clocks, _ photos: (OwnBook.Chapter) -> [Photo]) async -> [[Photo]] {
        let all = chapters.map(photos)
        return await Task.detached { zip(chapters, all).map { chapter, photos in photos.filter { chapter.takes($0, clocks: clocks) } } }.value
    }
    private static func pages(_ chapters: [OwnBook.Chapter], _ parts: [[Photo]], _ clocks: Clocks) async -> Int { await Task.detached { likelyPages(chapters, photos: parts, clocks: clocks) }.value }
    /// The folder or the albums that were chosen, for a book without a name.
    private func name(of picked: Set<String>) -> String {
        func all(_ albums: [Album]) -> [Album] { albums.flatMap { [$0] + all($0.children ?? []) } }
        let everything = all(model.folders)
        if let one = everything.first(where: { !$0.albums.isEmpty && Set($0.albums.map(\.id)) == picked }) { return one.name.trimmingCharacters(in: .whitespaces) }
        let names = everything.filter { !$0.isFolder && picked.contains($0.id) }.map { $0.name.trimmingCharacters(in: .whitespaces) }
        if names.count == 2 { return names.joined(separator: " & ") }
        // Not the same name for every one of them.
        let mine = String(localized: "My Book"), taken = Set(model.books.map(\.name))
        if !taken.contains(mine) { return mine }
        var number = 2
        while taken.contains("\(mine) \(number)") { number += 1 }
        return "\(mine) \(number)"
    }

    /// The cover as it will be, with what is chosen and typed so far.
    var draft: YearBook {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var cover = Cover(year: OwnBook.numbers.lowerBound, name: name.isEmpty ? plan?.name ?? "" : name)
        cover.choose(product, forNow: size == nil)
        cover.front = plan?.first.map { Cover.Picture($0) }
        return YearBook(cover: cover)
    }

    var canMake: Bool { model.canChange && plan?.choice == choice && plan?.chapters.isEmpty == false && !isAllTaken }
    /// The open book has every photo of the choice already: a new chapter would stay empty, and nobody would see it.
    var isAllTaken: Bool { use == .newChapters && plan?.chapters.isEmpty == false && plan?.photos == 0 }
    func make() {
        guard canMake, let plan else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // The photo that was seen on its cover stays there.
        guard let number = model.make(name.isEmpty ? plan.name : name, plan.chapters, for: product, isChosen: size != nil, front: plan.first, length: length) else { return }
        close()
        self.name = ""
        length = nil
        picked = []
        from = Self.weekAgo; to = .now
        settings.set(size?.id, forKey: Self.lastSize)
        shape = .square; size = nil; left = [:]; hasBegun = false
        stage.changeYear(number)
    }

    func rename() { model.edit { $0.rename(to: self.newName); return [] }; goHome() }
    func delete() {
        let home = home
        self.home = nil
        stage.change { await self.model.delete(then: home) }
    }
    /// The year stays open, to be seen.
    func startOver() { home = nil; close(); stage.change { self.model.startOver() } }
    func bringBack() { if let number = model.bringBack() { stage.changeYear(number) } }

    // MARK: Books from another copy of the app

    /// Found in the chosen folder, while the app asks about those that are here too, but differ.
    private(set) var found: [OtherBook] = []
    /// Books in the folder that are damaged.
    private var unreadable: [String] = []
    var isReplacing = false
    /// How far each of them is, here and there, so that someone can tell the newer one. Only the names when there are many.
    var question: String {
        let books = found.filter { $0.state == .differs }
        let all = String(localized: "\(differing) here and in the folder are not the same. If you replace yours, you can go back to it under Versions. All other books are brought in either way.")
        if books.count > 3 { return all }
        let sides = books.compactMap { book -> String? in
            guard let here = book.here, let there = book.there else { return nil }
            return [String(localized: "“\(book.name)”"), String(localized: "Here: \(words(here))"), String(localized: "In the folder: \(words(there))")].joined(separator: "\n")
        }
        return ([all] + sides).joined(separator: "\n\n")
    }
    private func words(_ book: OtherBook.Glimpse) -> String {
        let pages = String(localized: "\(book.pages) pages"), date = book.changed.formatted(date: .abbreviated, time: .shortened)
        return String(localized: "\(pages), changed \(date)")
    }
    var differing: String { found.filter { $0.state == .differs }.map { String(localized: "“\($0.name)”") }.formatted() }

    func bringIn() { if model.canChange, let folder = askForFolder() { bringIn(from: folder) } }
    func bringIn(from folder: URL) {
        guard model.canChange else { return }
        (found, unreadable) = model.books(in: folder)
        if found.isEmpty, !unreadable.isEmpty { tellUnreadable() }
        else if found.isEmpty { model.problem = String(localized: "There are no books of Open Photobook in this folder. They lie in a folder called PhotoBook.") }
        else if found.allSatisfy({ $0.state == .same }) { model.problem = String(localized: "These books are all here already."); tellUnreadable() }
        else if found.contains(where: { $0.state == .differs }) { isReplacing = true }
        else { bringIn(replacing: false) }
    }
    func bringIn(replacing: Bool) {
        let chosen = found.filter { $0.state == .new || replacing && $0.state == .differs }
        found = []
        if chosen.isEmpty { return tellUnreadable() }
        close()  // it would still show the books and years from before
        stage.change {
            if let number = self.model.bring(chosen) { await self.model.open(number) }
            self.tellUnreadable()
        }
    }
    /// Or somebody believes that all books came along, and deletes the old ones.
    private func tellUnreadable() {
        if !unreadable.isEmpty { model.tell(String(localized: "Damaged in that folder and not brought in: \(unreadable.formatted())")) }
        unreadable = []
    }

    #if CHECKS
    /// A check never opens a dialog: it says here which folder a person would choose.
    @ObservationIgnored var folder: URL?
    private func askForFolder() -> URL? { folder }
    #else
    private func askForFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false; panel.canChooseDirectories = true
        panel.message = String(localized: "Choose the folder with your books. The books stay there; Open Photobook copies them.")
        panel.prompt = String(localized: "Bring In")
        // In the sandbox the usual folders are the app's own, and the books of a self-built app lie in the real ones.
        if let home = getpwuid(getuid())?.pointee.pw_dir { panel.directoryURL = URL(filePath: String(cString: home)).appending(path: "Library/Application Support/PhotoBook") }
        return panel.runModal() == .OK ? panel.url : nil
    }
    #endif
}

extension View {
    func shelfQuestions(_ model: BookModel, _ shelf: BookShelf) -> some View {
        @Bindable var shelf = shelf
        return alert("Rename Book", isPresented: $shelf.isRenaming) {
            TextField("Name", text: $shelf.newName)
            Button("Rename") { shelf.rename() }.disabled(shelf.lacksName)
            Button("Cancel", role: .cancel) { shelf.goHome() }
        }
        .alert("Delete “\(model.year.title)”?", isPresented: $shelf.isDeleting) {
            Button("Delete", role: .destructive) { shelf.delete() }
            Button("Cancel", role: .cancel) { shelf.goHome() }
        } message: { Text("The book goes to the Trash. Until you quit the app you can bring it back at the bottom of “Your Books”, and later from the Trash in Finder. Your photos stay where they are.") }
        .alert("Start “\(model.year.title)” Over?", isPresented: $shelf.isStartingOver) {
            Button("Start Over", role: .destructive) { shelf.startOver() }
            Button("Cancel", role: .cancel) { shelf.goHome() }
        } message: { Text("All pages go, and the cover begins anew. The book as it is now is kept under Versions. Your photos stay where they are.") }
        .alert("Rename Chapter", isPresented: $shelf.isRenamingChapter) {
            TextField("Name", text: $shelf.newName)
            Button("Rename") { shelf.renameChapter() }.disabled(shelf.lacksName)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename Version", isPresented: $shelf.isRenamingVersion) {
            TextField("Name", text: $shelf.newName)
            Button("Rename") { shelf.renameVersion() }.disabled(shelf.lacksName)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete This Version?", isPresented: $shelf.isDeletingVersion) {
            Button("Delete", role: .destructive) { shelf.deleteVersion() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The version goes to the Trash. Your book stays as it is.") }
        .alert("Replace What You Have Here?", isPresented: $shelf.isReplacing) {
            Button("Replace", role: .destructive) { shelf.bringIn(replacing: true) }
            Button("Keep Mine") { shelf.bringIn(replacing: false) }
            Button("Cancel", role: .cancel) {}
        } message: { Text(shelf.question) }
    }
}
