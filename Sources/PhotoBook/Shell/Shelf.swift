import BookCore
import SwiftUI

/// What the bookshelf at the left holds, with the form for a new book, and the questions before a book is renamed, deleted or replaced.
@MainActor @Observable final class BookShelf {
    enum Kind: CaseIterable { case albums, dates }
    private let model: BookModel
    private unowned let stage: Stage

    private(set) var isOpen = false { didSet { if isOpen, !oldValue { openings += 1 } } }
    /// How often it was opened. Each time it is a new view: SwiftUI once left out one that came back while it was still leaving.
    private(set) var openings = 0
    /// Goes up when it has been closed for a second, and the window then has a new, empty shelf: one that was closed while it was still coming was once left standing.
    private(set) var sweeps = 0
    /// The form for a new book, in place of all books.
    private(set) var isNew = false
    /// The form is open, whose name field has the keys.
    var hasForm: Bool { isOpen && isNew && !isChoosingSize }
    /// The versions of the open book, in place of all books.
    private(set) var showsVersions = false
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
    /// The first and the last day.
    var from = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
    var to = Date.now

    /// What the choice would make; nil while that is worked out.
    struct Plan { let choice: Choice, name: String, chapters: [OwnBook.Chapter], photos: Int, first: Photo? }
    private(set) var plan: Plan?

    var isRenaming = false
    var isDeleting = false
    var newName = ""
    /// One of the questions is open. From the File menu they come without the shelf.
    var isAsking: Bool { isRenaming || isDeleting || isReplacing }

    init(_ stage: Stage) { self.stage = stage; model = stage.model }

    /// Another book of one's own belongs to the extras.
    var isNewLocked: Bool { !stage.shop.extras.allowsBook(beside: model.books.count) }
    func open() {
        guard !isNewLocked else { return stage.shop.offer { self.open() } }
        if !isOpen || !isNew { plan = nil }  // photos may have come since
        if model.canChange { makeWay(); move { isNew = true; isChoosingSize = false; showsVersions = false; isOpen = true } }
    }
    /// All books, at the left; again, and it folds away.
    func toggle() {
        if isOpen { return close() }
        if model.canChange { makeWay(); started = model.started; move { isNew = false; showsVersions = false; isOpen = true } }
    }
    func showAll() { started = model.started; move { isNew = false; showsVersions = false } }
    func close() {
        guard isOpen else { return }
        move { isOpen = false }
        let last = openings
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if let self, !self.isOpen, self.openings == last { self.sweeps += 1 }
        }
    }
    /// One panel at a time, and nothing half done in the book behind it.
    private func makeWay() { stage.tools?.finish(); stage.desk.close() }
    private func move(_ change: () -> Void) { withAnimation(stage.reduceMotion ? nil : Rail.spring, change) }

    // MARK: All books

    /// The years that have pages. The others only wait in Apple Photos.
    private(set) var started: Set<Int> = []
    /// What is known of each book, so that it is there at once the next time.
    private(set) var glances: [Int: BookModel.Glance] = [:]
    func look(at number: Int) async { glances[number] = await model.glance(number) }

    func choose(_ number: Int) {
        close()
        // Also the open one: another that is still on its way must not come up over it.
        if model.year.year != number { stage.changeYear(number) } else { Task { await model.open(number) } }
    }
    /// Only the open book can be renamed or deleted, so it is opened first.
    func ask(toRename book: OwnBook) { onceOpen(book.number) { self.newName = book.name; self.isRenaming = true } }
    func ask(toDelete book: OwnBook) { onceOpen(book.number) { self.isDeleting = self.model.canDelete } }
    private func onceOpen(_ number: Int, _ act: @escaping () -> Void) {
        if model.year.year == number { stage.tools?.finish(); act() } else { stage.change { await self.model.open(number); if self.model.year.year == number { act() } } }
    }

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
    private func showVersions() { makeWay(); versions = model.versions; move { isNew = false; showsVersions = true; isOpen = true } }
    /// The list shows it, wherever this was asked for.
    func keepVersion() { stage.tools?.finish(); model.keepVersion(); showVersions() }
    func goBack(to version: BookVersion) { close(); stage.change { self.model.goBack(to: version) } }
    func ask(toRename version: BookVersion) { asked = version; newName = version.name ?? ""; isRenamingVersion = true }
    func ask(toDelete version: BookVersion) { asked = version; isDeletingVersion = true }
    func renameVersion() { if let asked { model.rename(asked, to: newName); versions = model.versions } }
    func deleteVersion() { if let asked { model.delete(asked); versions = model.versions } }

    // MARK: A new book

    func has(_ album: Album) -> Bool { album.albums.contains { picked.contains($0.id) } }
    func hasAll(_ album: Album) -> Bool { !album.albums.isEmpty && album.albums.allSatisfy { picked.contains($0.id) } }
    /// A folder stands for every album in it.
    func pick(_ album: Album) {
        let ids = album.albums.map(\.id)
        if hasAll(album) { picked.subtract(ids) } else { picked.formUnion(ids) }
    }
    /// The rows of the list, folders before what is in them.
    var rows: [(album: Album, depth: Int)] {
        func rows(_ albums: [Album], _ depth: Int) -> [(album: Album, depth: Int)] {
            albums.flatMap { [($0, depth)] + (unfolded.contains($0.id) ? rows($0.children ?? [], depth + 1) : []) }
        }
        return rows(model.folders, 0)
    }

    struct Choice: Equatable { let kind: Kind, picked: Set<String>, from, to: Date }
    var choice: Choice { Choice(kind: kind, picked: picked, from: from, to: to) }

    func chooseSize() { move { isChoosingSize = true } }
    func showForm() { move { isChoosingSize = false } }
    func choose(_ product: PrintProduct) { size = product; shape = product.shape; showForm() }
    func decideLater(_ shape: PrintProduct.Shape) { size = nil; self.shape = shape; showForm() }
    /// The chosen printer's book of another shape.
    func choose(_ new: PrintProduct.Shape) { size = size?.other(new); shape = new }
    /// Until a printer is chosen it is Saal's first one, as ever.
    var product: PrintProduct { size ?? PrintProduct.saal28.other(shape) ?? .saal28 }

    /// Looks up the photos of the choice. Cancelled when the choice changes meanwhile.
    func count() async {
        let asked = choice
        if plan?.choice == asked { return }  // the form was only away for a moment
        plan = nil
        let new: Plan
        switch asked.kind {
        case .albums:
            var albums: [(id: String, name: String, photos: [Photo])] = [], seen: Set<String> = []
            for album in model.folders.flatMap(\.albums) where asked.picked.contains(album.id) && seen.insert(album.id).inserted {
                albums.append((album.id, album.name, await model.library.photos(in: album.id)))
                if Task.isCancelled { return }
            }
            new = Plan(choice: asked, name: name(of: asked.picked), chapters: OwnBook.chapters(of: albums, clocks: await model.library.clocks(albums.flatMap(\.photos))), photos: Set(albums.flatMap(\.photos).map(\.id)).count, first: albums.first?.photos.first)
        case .dates:
            let calendar = Calendar.current, first = calendar.startOfDay(for: min(asked.from, asked.to)), last = calendar.startOfDay(for: max(asked.from, asked.to))
            let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last
            let photos = await model.library.photos(from: first, to: end)
            new = Plan(choice: asked, name: OwnBook.name(from: first, to: last), chapters: OwnBook.chapters(byDate: photos, from: first, to: end, clocks: await model.library.clocks(photos)), photos: photos.count, first: photos.first)
        }
        if !Task.isCancelled, asked == choice { plan = new }
    }
    /// The folder or the albums that were chosen, for a book without a name.
    private func name(of picked: Set<String>) -> String {
        func all(_ albums: [Album]) -> [Album] { albums.flatMap { [$0] + all($0.children ?? []) } }
        let everything = all(model.folders)
        if let one = everything.first(where: { !$0.albums.isEmpty && Set($0.albums.map(\.id)) == picked }) { return one.name.trimmingCharacters(in: .whitespaces) }
        let names = everything.filter { !$0.isFolder && picked.contains($0.id) }.map { $0.name.trimmingCharacters(in: .whitespaces) }
        return names.count == 2 ? names.joined(separator: " & ") : String(localized: "My Book")
    }

    /// The cover as it will be, with what is chosen and typed so far.
    var draft: YearBook {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var cover = Cover(year: OwnBook.numbers.lowerBound, name: name.isEmpty ? plan?.name ?? "" : name)
        cover.choose(product)
        cover.front = plan?.first.map { Cover.Picture($0) }
        return YearBook(cover: cover)
    }

    var canMake: Bool { model.canChange && plan?.choice == choice && plan?.chapters.isEmpty == false }
    func make() {
        guard canMake, let plan else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = model.make(name.isEmpty ? plan.name : name, plan.chapters, for: product) else { return }
        close()
        self.name = ""
        picked = []
        shape = .square; size = nil
        stage.changeYear(number)
    }

    func rename() { model.edit { $0.rename(to: self.newName); return [] } }
    func delete() { stage.change { await self.model.delete() } }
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

    func bringIn() {
        guard model.canChange, let folder = askForFolder() else { return }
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
            Button("Rename") { shelf.rename() }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete “\(model.year.title)”?", isPresented: $shelf.isDeleting) {
            Button("Delete", role: .destructive) { shelf.delete() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The book goes to the Trash. Until you quit the app you can bring it back from the book menu, and later from the Trash in Finder. Your photos stay where they are.") }
        .alert("Rename Version", isPresented: $shelf.isRenamingVersion) {
            TextField("Name", text: $shelf.newName)
            Button("Rename") { shelf.renameVersion() }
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
