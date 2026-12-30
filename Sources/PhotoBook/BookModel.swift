import AppKit
import BookCore
import SwiftUI

/// The open year, or book of its own: its book, its photos, undo, saving, and everything that takes a while.
@MainActor @Observable final class BookModel {
    let library: PhotoLibrary
    private let store: BookStore
    private let layouter: PageLayouter

    /// nil while macOS is asking.
    private(set) var access: Bool?
    /// Years with photos or a saved book, newest first; nil until they are known.
    private(set) var years: [Int]?
    /// The books that are not a year, by name.
    private(set) var books: [OwnBook] = []
    /// The albums in a year's month folders. A year without month folders takes its photos from the library by date.
    private var albums: [Int: [Int: [Album]]] = [:]
    /// Everything in Apple Photos that has a name, as it is sorted there; or the sub-folders of the chosen folder.
    private(set) var folders: [Album] = []

    private(set) var year: YearBook {
        didSet {
            if year.months != oldValue.months { sortLoose() }
            if let own = year.own, let at = books.firstIndex(where: { $0.number == own.number }), books[at] != own { books[at] = own; sortBooks() }
        }
    }
    /// The photos of the year's albums, by month, for months without pages.
    private(set) var offered: [Int: [Photo]] = [:]
    /// Photos that are not on a page: what was left out of a filled month, or all photos of a month that has no pages yet.
    private(set) var loose: [Int: [Photo]] = [:]
    /// The ids of the favourites in Apple Photos. Never saved in a book: they are read anew whenever a book is opened, photos are listed or pages are made.
    private(set) var favourites: Set<String> = []
    private var history = YearHistory()
    /// Stays filled when saving fails, so the next change tries again.
    private var unsaved: Set<YearPart> = []
    private typealias Opened = (year: YearBook, history: YearHistory, unsaved: Set<YearPart>)
    /// The other years and books opened since the app started, with their undo steps.
    private var opened: [Int: Opened] = [:]
    /// Books deleted since the app started, with a copy of their files.
    private var deleted: [(book: Opened, copy: URL)] = []

    struct Fill: Equatable {
        var text: String, progress: Double
        /// Up to here the photos are looked at, in the order they were taken; the rest is arranging pages.
        static let looking = 0.85
    }
    /// Months that are being filled, or wait for it.
    private(set) var fills: [Int: Fill] = [:]
    /// What happened in the last finished fill, in order, for views that want to show it.
    private(set) var lastFill: (month: Int, events: [FillEvent])?
    @ObservationIgnored private var waiting: [Int] = []
    @ObservationIgnored private var filling: (month: Int, work: Task<Void, Never>)?
    /// nil when nothing is being saved for printing or as a proof.
    private(set) var exporting: Double?
    private var exportWork: Task<Void, Never>?
    /// The two files of the last time.
    private(set) var saved: [URL] = []
    /// The last proof.
    private(set) var proof: URL?
    /// The book as it is in these files; nil when none were made yet.
    private(set) var written: YearBook?
    /// The book has other pages or another cover by now than the files that were made last.
    var isWrittenOld: Bool { written.map { $0.year == year.year && !year.printsLike($0) } ?? false }
    /// Before a photo that could not be loaded is tried again; the third time it is waited for twice as long.
    @ObservationIgnored var patience = Duration.seconds(3)
    var problem: String?

    init(library: PhotoLibrary, store: BookStore, layouter: PageLayouter) {
        self.library = library; self.store = store; self.layouter = layouter
        year = YearBook(cover: Cover(year: Calendar.current.component(.year, from: .now), months: []))
    }

    // MARK: Opening

    /// The folder all photos come from; nil when they come from Apple Photos.
    var photoFolder: URL? { (library as? PhotoSource)?.folder }
    var hasSavedBooks: Bool { let own = store.ownBooks(); return !store.saved().isEmpty || !own.books.isEmpty || !own.unreadable.isEmpty }
    /// Nothing to show: no photos, and no book.
    var isEmpty: Bool { years == [] && books.isEmpty && year.pages.isEmpty }
    @ObservationIgnored private(set) var isStarting = false

    /// Asks macOS for the photos and opens the first book. Again, when there was no access or no photo the last time.
    func start() async {
        if isStarting { return }
        isStarting = true
        defer { isStarting = false }
        access = await library.authorize()
        guard access == true else { return }
        folders = await library.albums()
        albums = [:]
        for folder in folders where folder.isFolder {
            guard let year = Int(folder.name.trimmingCharacters(in: .whitespaces)), (1900...2200).contains(year) else { continue }
            for child in folder.children ?? [] {
                if let month = monthNumber(child.name) { albums[year, default: [:]][month, default: []] += child.albums }
            }
        }
        let known = Set(albums.keys).union(store.saved().map(\.year)).union(await library.years()).sorted(by: >), own = store.ownBooks()
        books = own.books
        let all = known + books.map(\.number)
        if let first = all.first { years = nil; await open(all.first { $0 == UserDefaults.standard.integer(forKey: "year") } ?? first) }
        years = known
        if !own.unreadable.isEmpty { problem = String(localized: "This cannot be read in the app’s folder and was left as it is: \(own.unreadable.formatted())") }
    }

    func open(_ number: Int) async {
        guard fills.isEmpty, exporting == nil, !isOpen(number) else { return }
        let store = store, own = books.first { $0.number == number }
        let read = opened[number] == nil ? await Task.detached { store.load(year: number, own: own) }.value : nil
        await readFavourites()
        // Everything first, so the year appears as a whole.
        var photos: [Int: [Photo]] = [:]
        for month in YearBook.numbers(of: own) {
            let all = await self.photos(of: month, in: number).flatMap(\.photos)
            if !all.isEmpty { photos[month] = Dictionary(all.map { ($0.id, $0) }) { a, _ in a }.values.sorted { ($0.date, $0.id) < ($1.date, $1.id) } }
        }
        // The year that closes could be changed until this moment; pages being made belong to it, so then it stays open.
        // The year that opens may have been opened and changed meanwhile too, so what is known of it counts, not what was read. A book may
        // have been deleted meanwhile.
        guard fills.isEmpty, exporting == nil, !isOpen(number), own == nil || books.contains(where: { $0.number == number }), let next = opened[number] ?? read.map({ ($0, YearHistory(), []) }) else { return }
        if years != nil { opened[year.year] = (year, history, unsaved) }
        opened[number] = nil
        stopLooking()
        offered = photos
        year = next.year; history = next.history; unsaved = next.unsaved
        sortLoose()
        UserDefaults.standard.set(number, forKey: "year")
        if !year.unreadable.isEmpty {
            let names = year.unreadable.map { part in switch part { case .cover: String(localized: "Cover"); case .month(let month): year.name(month); case .name: String(localized: "Name") } }.sorted()
            problem = String(localized: "This part of the saved book cannot be read and was left as it is: \(names.formatted())")
        }
        arrange(Set(year.pages.filter(\.needsLayout).map(\.id)))
    }

    func readFavourites() async {
        let now = await library.favourites()
        if now != favourites { favourites = now }
    }

    /// Before the years are known, `year` is only an empty stand-in.
    private func isOpen(_ number: Int) -> Bool { years != nil && year.year == number }

    private func photos(of month: Int, in number: Int) async -> [Source] {
        if let own = books.first(where: { $0.number == number }) {
            guard own.chapters.indices.contains(month - 1) else { return [] }
            let chapter = own.chapters[month - 1]
            let photos = if let album = chapter.album { await library.photos(in: album) } else { await library.photos(from: chapter.from ?? .distantPast, to: chapter.to ?? .distantFuture) }
            return [Source(name: chapter.name, photos: photos.filter(chapter.takes))]
        }
        guard let folders = albums[number] else {
            guard let time = yearSpan(number, month: month) else { return [] }
            return [Source(name: "", photos: await library.photos(from: time.start, to: time.end))]
        }
        var sources: [Source] = []
        for album in folders[month] ?? [] { sources.append(Source(name: album.name, photos: await library.photos(in: album.id))) }
        return sources
    }

    private func sortLoose() {
        let used = Set(year.months.flatMap { $0.pages.flatMap { $0.placed.map(\.id) } + $0.aside.map(\.id) })
        var new: [Int: [Photo]] = [:]
        var shown: Set<String> = []
        for month in year.numbers {
            let book = year.month(month)
            var photos = book?.aside ?? []
            if book?.pages.isEmpty ?? true { photos += (offered[month] ?? []).filter { !used.contains($0.id) } }
            // Albums of a book may share photos; the first one that has no pages yet shows them.
            if year.own != nil { photos.removeAll { !shown.insert($0.id).inserted } }
            if !photos.isEmpty { new[month] = photos.sorted { ($0.date, $0.id) < ($1.date, $1.id) } }
        }
        if new != loose { loose = new }
    }

    // MARK: The shelf

    /// A book as it stands on the shelf: with some of its photos while it has no pages.
    struct Glance { let book: YearBook, photos: [Photo], count: Int }
    func glance(_ number: Int) async -> Glance {
        let store = store, own = books.first { $0.number == number }
        let book: YearBook
        if isOpen(number) { book = year } else if let known = opened[number]?.year { book = known } else { book = await Task.detached { store.load(year: number, own: own) }.value }
        if !book.pages.isEmpty { return Glance(book: book, photos: [], count: 0) }
        var all: [Photo] = []
        if own != nil { for chapter in YearBook.numbers(of: own) { all += await photos(of: chapter, in: number).flatMap(\.photos) } }
        else if let time = yearSpan(number) { all = await library.photos(from: time.start, to: time.end) }
        let step = max(1, all.count / 9)
        return Glance(book: book, photos: stride(from: 0, to: all.count, by: step).prefix(9).map { all[$0] }, count: all.count)
    }
    /// Years with pages.
    var started: Set<Int> { Set(store.saved().map(\.year) + opened.filter { !$0.value.year.pages.isEmpty }.keys + (year.pages.isEmpty ? [] : [year.year])).subtracting(year.pages.isEmpty ? [year.year] : []) }

    // MARK: Books of their own

    /// Another book can be opened, made or deleted.
    var canChange: Bool { fills.isEmpty && exporting == nil }
    private func sortBooks() { books.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }

    /// Makes a book and returns its number, to open it.
    func make(_ name: String, _ chapters: [OwnBook.Chapter], for product: PrintProduct = .saal28) -> Int? {
        let book = OwnBook(number: store.freeNumber(), name: name, chapters: chapters)
        do {
            try store.save(book)
            if product != .saal28 {
                var cover = Cover(year: book.number, name: name)
                cover.choose(product)
                do { try store.save(cover) } catch { _ = try? store.delete(book.number); throw error }  // or it would come back as a square one
            }
        } catch { problem = String(localized: "The book could not be made. (\(error.localizedDescription))"); return nil }
        books.append(book); sortBooks()
        return book.number
    }

    /// There has to be something to open instead.
    var canDelete: Bool { canChange && year.own != nil && (years ?? []).count + books.count > 1 }
    /// Moves the open book to the Trash and opens the newest year.
    func delete() async {
        guard canDelete, let own = year.own, let next = years?.first ?? books.first(where: { $0.number != own.number })?.number else { return }
        await open(next)
        guard !isOpen(own.number), let book = opened.removeValue(forKey: own.number) else { return }
        do {
            deleted.append((book, try store.delete(own.number)))
            books.removeAll { $0.number == own.number }
        } catch {
            opened[own.number] = book
            problem = String(localized: "“\(book.year.title)” could not be moved to the Trash. (\(error.localizedDescription))")
        }
    }
    /// The last deleted book.
    var canBringBack: OwnBook? { deleted.last?.book.year.own }
    /// Returns its number, to open it.
    func bringBack() -> Int? {
        guard let last = deleted.last, let own = last.book.year.own else { return nil }
        do { try store.bringBack(own.number, from: last.copy) } catch { problem = String(localized: "“\(own.name)” could not be brought back. It is in the Trash. (\(error.localizedDescription))"); return nil }
        deleted.removeLast()
        opened[own.number] = last.book
        books.append(own); sortBooks()
        return own.number
    }

    /// Years and books that another copy of the app has saved in a folder.
    func books(in folder: URL) -> [OtherBook] { save(); return store.books(in: folder) }
    /// Copies them here; what they replace goes to the Trash. Returns the number of one to open.
    func bring(_ found: [OtherBook]) -> Int? {
        guard canChange else { return nil }
        var here: [Int] = []
        for book in found {
            do { try store.bring(book); here.append(book.number) }
            catch { problem = String(localized: "“\(book.name)” could not be brought in. What you have here is as before. (\(error.localizedDescription))") }
        }
        // What was known of a replaced book, in memory or to bring back, is out of date.
        forget(here)
        books = store.ownBooks().books
        years = Set(years ?? []).union(here.filter { !OwnBook.numbers.contains($0) }).sorted(by: >)
        guard here.contains(year.year) else { return here.first }
        history = YearHistory(); unsaved = []
        year = store.load(year: year.year, own: books.first { $0.number == year.year })
        arrange(Set(year.pages.filter(\.needsLayout).map(\.id)))
        return year.year
    }
    /// Their files were replaced: an old copy would write itself over them.
    private func forget(_ numbers: [Int]) {
        for number in numbers { opened[number] = nil }
        if numbers.contains(year.year) { stopLooking() }
        deleted.removeAll { numbers.contains($0.book.year.year) }
    }

    // MARK: Versions of the open book

    /// Newest first, read from the disk.
    var versions: [BookVersion] { store.versions(of: year.year) }
    var canKeepVersion: Bool { canChange && years != nil && !year.pages.isEmpty }
    func keepVersion() {
        guard canKeepVersion, isSaved() else { return }
        do { try store.keep(year) } catch { problem = String(localized: "The version could not be kept. (\(error.localizedDescription))") }
    }
    /// Before something sweeping that no undo reaches after a restart. It never stands in the way of the change itself.
    private func keepByItself() { if unsaved.isEmpty { try? store.keepByItself(year) } }
    /// One undo step. The files themselves are replaced, so a version also helps against a file that cannot be read; undo starts anew then,
    /// and the way back is the version kept before.
    func goBack(to version: BookVersion) {
        guard canChange, isSaved() else { return }
        let old = year
        do { try store.goBack(to: version, of: old) }
        catch { problem = String(localized: "The book could not go back to this version. It is as before. (\(error.localizedDescription))"); return }
        forget([old.year])
        let new = store.load(year: old.year, own: old.own == nil ? nil : store.ownBooks().books.first { $0.number == old.year } ?? old.own)
        if old.unreadable.isEmpty && new.unreadable.isEmpty { history.record(old, new) } else { history = YearHistory() }
        year = new
        arrange(Set(year.pages.filter(\.needsLayout).map(\.id)))
    }
    func rename(_ version: BookVersion, to name: String) {
        do { try store.rename(version, of: year.year, to: name) } catch { problem = String(localized: "The version could not be renamed. (\(error.localizedDescription))") }
    }
    func delete(_ version: BookVersion) {
        do { try store.delete(version, of: year.year) } catch { problem = String(localized: "The version could not be moved to the Trash. (\(error.localizedDescription))") }
    }
    /// Versions are made of the files. What could not be saved before is tried once more; `save` says when it fails again.
    private func isSaved() -> Bool { if !unsaved.isEmpty { save() }; return unsaved.isEmpty }

    // MARK: Editing

    /// The only way to change the book. Returns, from `change`, the pages that need a new layout. Typing in one `field` is one undo step.
    func edit(typing field: String? = nil, _ change: (inout YearBook) -> Set<UUID>) {
        var new = year
        let pages = change(&new), seats = new.unseen(since: year)
        new.see(known(seats))
        let parts = new.changes(since: year)
        if parts.isEmpty { return }
        // A month that is being filled is about to be replaced.
        if parts.contains(where: { if case .month(let month) = $0 { isFilling(month) } else { false } }) { return NSSound.beep() }
        if new.pageHeight != year.pageHeight, !year.pages.isEmpty { keepByItself() }  // another shape
        unsaved.formUnion(history.record(year, new, typing: field))
        year = new
        save()
        arrange(pages)
        look(at: seats)
    }
    /// The next letter is a new step. Pages that need another layout for their new words wait for this moment.
    func endTyping() { history.endTyping(); arrange(Set(year.pages.filter(\.needsLayout).map(\.id))) }
    /// The page with its layout worked out, not in the book: for trying things on.
    func laidOut(_ page: Page) async throws -> Page { try await page.laidOut(by: layouter, favourites: favourites) }
    /// What a tool holds that is not in the book yet is taken back first; true when there was something.
    @ObservationIgnored var takesBack: () -> Bool = { false }
    /// Hears in words what was done without a pointer.
    @ObservationIgnored var says: (String) -> Void = { _ in }
    func drop(_ photo: Photo, on target: DropTarget) { edit { $0.drop(photo, on: target) } }

    var canUndo: Bool { history.canUndo && fills.isEmpty }
    var canRedo: Bool { history.canRedo && fills.isEmpty }
    func undo() { if takesBack() { return }; if canUndo { step(isBack: true) { $0.undo(&$1) }; says(String(localized: "Undone")) } }
    func redo() { if canRedo { step(isBack: false) { $0.redo(&$1) }; says(String(localized: "Redone")) } }
    private func step(isBack: Bool, _ step: (inout YearHistory, inout YearBook) -> Set<YearPart>) {
        var new = year
        let parts = step(&history, &new)
        new.keepSubjects(of: year)
        // Going back shows the crops of before, so what the undone step wanted to know is no longer wanted. The same step once more wants it again.
        let seats = new.unseen(since: year)
        if isBack { wanted.subtract(seats) } else { new.see(known(seats)); look(at: seats) }
        unsaved.formUnion(parts)
        year = new
        save()
        arrange(Set(year.months.filter { parts.contains(.month($0.month)) }.flatMap(\.pages).filter(\.needsLayout).map(\.id)))
    }

    private func save() {
        do { try store.save(year, &unsaved) }
        catch { problem = String(localized: "Your last change is not saved yet. Keep the app open, fix the cause, then change anything to save again. (\(error.localizedDescription))") }
        // What another year could not save tries again too; it had its message when it failed.
        for (number, other) in opened where !other.unsaved.isEmpty { try? store.save(other.year, &opened[number]!.unsaved) }
    }

    /// Tries once more to save what is not saved yet, also of other books. False, with a message, when that fails.
    func saveAll() -> Bool {
        save()
        for (number, other) in opened where !other.unsaved.isEmpty {
            do { try store.save(other.year, &opened[number]!.unsaved) }
            catch { problem = String(localized: "Your last change is not saved yet. Keep the app open, fix the cause, then change anything to save again. (\(error.localizedDescription))") }
        }
        return unsaved.isEmpty && !opened.contains { !$0.value.unsaved.isEmpty }
    }

    // MARK: Arranging

    @ObservationIgnored private var toArrange: Set<UUID> = []
    @ObservationIgnored private var arranging = 0
    var isArranging: Bool { arranging > 0 || !toArrange.isEmpty }

    /// Works out new positions in the background, four pages at a time. An answer that is out of date by then is dropped.
    private func arrange(_ pages: Set<UUID>) {
        toArrange.formUnion(pages)
        while arranging < 4, let id = toArrange.popFirst() {
            guard let page = year.page(id), page.needsLayout else { continue }
            arranging += 1
            Task {
                do { try await arrange(page) }
                catch { problem = String(localized: "A page could not be arranged. Undo, or choose a ready-made layout for it. (\(error.localizedDescription))") }
                arranging -= 1
                arrange([])
            }
        }
    }
    private func arrange(_ page: Page) async throws {
        let answer = try await laidOut(page)
        if let month = year.take(answer, for: page) { unsaved.insert(.month(month)); save() }
    }

    // MARK: What the photos show

    /// Of the photos looked at since the app started; nil when nothing in one stands out. Those on a page or the cover are also kept in the book.
    @ObservationIgnored private var subjects: [String: PhotoSubject?] = [:]
    /// Photos of the open book that are cropped, or may be once their page is arranged, and wait to be looked at.
    @ObservationIgnored private var wanted: Set<YearBook.Seat> = []
    /// Nobody waits for this but the files for printing: until then a photo is cropped around its middle.
    @ObservationIgnored private(set) var isLooking = false
    /// Enough to find a face in.
    nonisolated static let lookPixels = 400

    func subject(of photoID: String) -> PhotoSubject? { if let known = subjects[photoID] { known } else { year.subject(of: photoID) } }
    private func known(_ seats: Set<YearBook.Seat>) -> [YearBook.Seat: PhotoSubject] {
        var found: [YearBook.Seat: PhotoSubject] = [:]
        for seat in seats { if let subject = subject(of: seat.photo.id) { found[seat] = subject } }
        return found
    }

    /// Finds out what matters in photos that are cropped, by the way: after the pages are there, two photos at a time. What is found changes the book
    /// once for a dozen of them, and like a new layout it is no undo step. When nothing is found, nothing happens.
    private func look(at seats: Set<YearBook.Seat>) {
        wanted.formUnion(seats.filter { !subjects.keys.contains($0.photo.id) && subject(of: $0.photo.id) == nil })
        if isLooking || wanted.isEmpty { return }
        isLooking = true
        let library = library
        Task(priority: .utility) {
            while !wanted.isEmpty {
                repeat { try? await Task.sleep(for: .milliseconds(300)) } while isArranging || !fills.isEmpty
                wanted = year.cropped(wanted)
                let some = Set(wanted.prefix(12))
                await withTaskGroup(of: (String, PhotoSubject?)?.self) { group in
                    var rest = Set(some.map(\.photo)).makeIterator()
                    func next() {
                        guard let photo = rest.next() else { return }
                        group.addTask(priority: .utility) {
                            guard let image = await Self.image(for: photo, from: library, pixels: Self.lookPixels) else { return nil }
                            return (photo.id, await PhotoSubject.of(image))
                        }
                    }
                    for _ in 0..<2 { next() }
                    for await found in group {
                        if let (id, subject) = found { subjects.updateValue(subject, forKey: id) }
                        next()
                    }
                }
                // Another book, or an undo, may have taken them back meanwhile.
                let found = known(wanted.intersection(some))
                wanted.subtract(some)
                var new = year
                let parts = new.see(found)
                if parts.isEmpty { continue }
                year = new
                unsaved.formUnion(parts); save()
            }
            isLooking = false
        }
    }
    /// The photos belong to a book that is no longer there.
    func stopLooking() { wanted = [] }

    // MARK: Filling

    func isFilling(_ month: Int) -> Bool { fills[month] != nil }
    func isFilling(_ home: Home, in year: YearBook) -> Bool {
        switch home {
        case .page(let id): year.months.first { $0.pages.contains { $0.id == id } }.map { isFilling($0.month) } ?? false
        case .loose(let month): isFilling(month)
        case .cover: false
        }
    }
    func canFill(_ month: Int) -> Bool { !isFilling(month) && exporting == nil && (albums[year.year]?[month] != nil || offered[month] != nil) && !year.unreadable.contains(.month(month)) }

    /// Makes the pages of a month. One month at a time; the others wait in line.
    func fill(_ month: Int) {
        guard canFill(month) else { return }
        fills[month] = Fill(text: String(localized: "Waiting…"), progress: 0)
        waiting.append(month)
        fillNext()
    }
    func cancelFill(_ month: Int) {
        waiting.removeAll { $0 == month }
        fills[month] = nil
        if filling?.month == month { filling?.work.cancel() }
    }
    private func fillNext() {
        guard filling == nil, let month = waiting.first else { return }
        waiting.removeFirst()
        filling = (month, Task {
            let awake = Self.stayAwake("Making pages")
            defer { ProcessInfo.processInfo.endActivity(awake) }
            do { try await makePages(month) }
            catch { if !Task.isCancelled { problem = String(localized: "The pages for \(year.name(month)) could not be made. (\(error.localizedDescription))") } }
            if !Task.isCancelled { fills[month] = nil }
            filling = nil
            fillNext()
        })
    }

    private func makePages(_ month: Int) async throws {
        fills[month]?.text = String(localized: "Looking…")  // no longer than "Make pages": it stands in the same room beside the month's name
        let sources = await photos(of: month, in: year.year)
        await readFavourites()
        let analysed = try await analyse(Set(sources.flatMap(\.photos)).sorted { ($0.date, $0.id) < ($1.date, $1.id) }) { done in self.fills[month]?.progress = done * Fill.looking }
        fills[month]?.text = String(localized: "Making…")
        let now = year, quality = analysed.mapValues(\.quality), favourites = favourites
        var (book, events) = await Task.detached {
            now.fill(month: month, from: sources, quality: quality, favourites: favourites) { a, b in
                guard let x = analysed[a.id], let y = analysed[b.id] else { return nil }
                return x.distance(to: y)
            }
        }.value
        let layouter = layouter, pages = book.pages.filter(\.needsLayout)
        try await withThrowingTaskGroup(of: Page.self) { group in
            var rest = pages.makeIterator(), done = 0
            for _ in 0..<4 { if let page = rest.next() { group.addTask { try await page.laidOut(by: layouter, favourites: favourites) } } }
            for try await page in group {
                if let at = book.pages.firstIndex(where: { $0.id == page.id }) { book.pages[at] = page }
                done += 1
                fills[month]?.progress = Fill.looking + (1 - Fill.looking) * Double(done) / Double(pages.count)
                if let page = rest.next() { group.addTask { try await page.laidOut(by: layouter, favourites: favourites) } }
            }
        }
        try Task.checkCancellation()
        if let old = year.month(month) {
            if !old.pages.isEmpty { keepByItself() }
            try store.savePrevious(old)
        }
        fills[month] = nil
        lastFill = (month, events)
        edit { $0.put(book) }
    }

    /// Photos that cannot be loaded or analysed are simply kept in the book.
    private func analyse(_ photos: [Photo], progress: @escaping (Double) -> Void) async throws -> [String: PhotoAnalysis] {
        var result: [String: PhotoAnalysis] = [:], waiting = photos.makeIterator(), done = 0
        let library = library
        try await withThrowingTaskGroup(of: (String, PhotoAnalysis?).self) { group in
            func next() {
                guard let photo = waiting.next() else { return }
                group.addTask {
                    guard let image = await Self.image(for: photo, from: library) else { return (photo.id, nil) }
                    return (photo.id, try? await PhotoAnalysis.of(image))
                }
            }
            for _ in 0..<6 { next() }
            for try await (id, analysis) in group {
                try Task.checkCancellation()
                result[id] = analysis
                done += 1
                progress(Double(done) / Double(photos.count))
                next()
            }
        }
        return result
    }
    /// A photo that iCloud does not send within 20 s is judged by the small picture on this Mac.
    private nonisolated static func image(for photo: Photo, from library: PhotoLibrary, pixels: Int = 600) async -> CGImage? {
        await withTaskGroup(of: CGImage?.self) { group in
            group.addTask { try? await library.image(photo.id, pixels: pixels) }
            group.addTask { try? await Task.sleep(for: .seconds(20)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            if let first { return first }
            return await library.quick(photo.id, pixels: pixels)
        }
    }

    func hasPrevious(_ month: Int) -> Bool { (try? store.previous(year: year.year, month: month)) != nil }
    /// The month as it was before its pages were last made; the current pages stay one undo step away.
    func bringBackPrevious(_ month: Int) {
        do { if let old = try store.previous(year: year.year, month: month) { edit { $0.put(old) } } }
        catch { problem = error.localizedDescription }
    }

    // MARK: Saving for printing

    /// Also with a month that cannot be read: the print check says so before.
    var canExport: Bool { !year.pages.isEmpty && exporting == nil && fills.isEmpty }

    /// While somebody waits for something long and has perhaps gone away, the Mac does not go to sleep, and macOS does not slow the app down.
    private static func stayAwake(_ reason: String) -> NSObjectProtocol { ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: reason) }

    /// Two files, as the printer takes them: all pages, and the cover. They come to their place together, or old pages would lie beside a new cover.
    func export(to folder: URL) {
        guard canExport else { return }
        saved = []
        write { [self] book, load in
            let manager = FileManager.default, isNew = !manager.fileExists(atPath: folder.path), drafts = manager.temporaryDirectory.appending(path: UUID().uuidString)
            // First of all: where nothing can be saved, nobody should wait for all pages to hear it.
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            defer {
                try? manager.removeItem(at: drafts)
                if isNew, saved.isEmpty, (try? manager.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { try? manager.removeItem(at: folder) }
            }
            try manager.createDirectory(at: drafts, withIntermediateDirectories: true)
            let names = [String(localized: "\(book.fileName) pages.pdf"), String(localized: "\(book.fileName) cover.pdf")]
            let files = names.map { (file: drafts.appending(path: $0), goal: folder.appending(path: $0)) }
            try await writePDF(book.pages, to: files[0].file, format: book.cover.format, numbers: book.pageNumbers, progress: { if !Task.isCancelled { self.exporting = $0 * 0.98 } }, image: load)
            try await writeCover(book.cover, pages: book.pages.count, to: files[1].file, image: load)
            try Task.checkCancellation()
            try putInPlace(files)
            saved = files.map(\.goal)
        }
    }
    /// One small file of the whole book, for a screen. It needs no printer's sizes.
    func exportProof(to url: URL) {
        guard canExport else { return }
        proof = nil
        write { [self] book, load in
            try await writeProof(book, to: url, progress: { if !Task.isCancelled { self.exporting = $0 } }, image: load)
            proof = url
        }
    }
    private func write(_ files: @escaping @MainActor (YearBook, @escaping @Sendable (Photo, Int) async throws -> CGImage) async throws -> Void) {
        exporting = 0
        exportWork = Task {
            let awake = Self.stayAwake("Saving for print")
            defer { ProcessInfo.processInfo.endActivity(awake) }
            do {
                while isLooking { try await Task.sleep(for: .milliseconds(50)) }  // only at photos this book crops; or its files would be cropped in another way than its pages soon after
                try await arrangeAll()  // an error here names the real reason
                let book = year, isFolder = photoFolder != nil
                written = book
                try await files(book) { [library, patience] photo, pixels in try await Self.load(photo, pixels, of: book, from: library, isFolder: isFolder, patience) }
            } catch {
                if !Task.isCancelled { problem = [error.localizedDescription, String(localized: "Nothing was saved. Files from before are unchanged.")].joined(separator: "\n\n") }
            }
            exporting = nil
            // Whoever has gone to another app meanwhile sees the Dock icon jump once.
            if !Task.isCancelled, let app = NSApp, !app.isActive { app.requestUserAttention(.informationalRequest) }
        }
    }
    /// The best picture there is. iCloud may fail once and answer the next time; what does not come at all is told with its place in the book.
    private nonisolated static func load(_ photo: Photo, _ pixels: Int, of book: YearBook, from library: PhotoLibrary, isFolder: Bool, _ patience: Duration) async throws -> CGImage {
        var tries = 0
        while true {
            do { return try await library.image(photo.id, pixels: pixels) } catch {
                try Task.checkCancellation()
                tries += 1
                let place = place(of: photo.id, in: book)
                if await library.missing([photo.id]).contains(photo.id) {
                    throw LibraryError(errorDescription: String(localized: "A photo is no longer there: \(place). Replace it or take it off, then save again."))
                }
                if tries == 3 {
                    let reason = "\(error.localizedDescription) (\(place))"
                    throw LibraryError(errorDescription: isFolder ? reason : [reason, String(localized: "If it is still in iCloud, connect to the internet, then save again.")].joined(separator: "\n\n"))
                }
                try await Task.sleep(for: patience * tries)
            }
        }
    }
    /// Where a photo is printed, in the words of the print check.
    private nonisolated static func place(of photoID: String, in book: YearBook) -> String {
        for spread in book.spreads {
            for (page, number) in [(spread.left, spread.leftNumber), (spread.right, spread.rightNumber)] where page?.placed.contains(where: { $0.id == photoID }) == true {
                return String(localized: "\(spread.month.map(book.name) ?? ""), page \(number)")
            }
        }
        return book.cover.front?.photo.id == photoID ? String(localized: "Front of the cover") : String(localized: "Back of the cover")
    }
    /// Until no page waits, also for changes made meanwhile. A page that does not get better by it is not asked for twice.
    func arrangeAll() async throws {
        var asked: Set<Page> = []
        while let page = year.pages.first(where: { $0.needsLayout && !asked.contains($0) }) {
            asked.insert(page)
            try await arrange(page); try Task.checkCancellation()
        }
    }
    func cancelExport() { exportWork?.cancel() }
}
