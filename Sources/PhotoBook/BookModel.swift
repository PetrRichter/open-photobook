import AppKit
import BookCore
import SwiftUI
import UniformTypeIdentifiers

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
            if year.months != oldValue.months || year.numbers != oldValue.numbers { sortLoose() }
            if let own = year.own, let at = books.firstIndex(where: { $0.number == own.number }), books[at] != own { books[at] = own; sortBooks() }
            if year.year == oldValue.year, year.own?.chapters.map(\.photos) != oldValue.own?.chapters.map(\.photos) { chaptersChanged() }
        }
    }
    /// A chapter came, went by an undo, or takes other photos: what the library offers is read anew, as soon as no pages are being made.
    private func chaptersChanged() {
        for month in fills.keys where !year.numbers.contains(month) { cancelFill(month) }
        rereading?.cancel()
        rereading = Task {
            while !canChange { try? await Task.sleep(for: .milliseconds(50)); if Task.isCancelled { return } }
            await offerAgain()
        }
    }
    @ObservationIgnored private var rereading: Task<Void, Never>?
    /// The photos of the year's albums, by month, for months without pages.
    private(set) var offered: [Int: [Photo]] = [:]
    /// Photos that are not on a page: what was left out of a filled month and what came later, or all photos of a month that has no pages yet.
    private(set) var loose: [Int: [Photo]] = [:]
    /// Of these the ones that came after the pages of their month were made. The book's files know nothing of them until they are placed or left in the tray.
    private(set) var late: [Int: [Photo]] = [:]
    /// What the clocks showed where photos were taken, of all that were listed since the app started.
    private(set) var clocks = Clocks()
    /// The ids of the favourites in Apple Photos. Never saved in a book: they are read anew whenever a book is opened, photos are listed or pages are made.
    private(set) var favourites: Set<String> = []
    /// The photos of the open book as the library has them now: one that was cropped there since has fewer pixels than the book remembers. Empty until they were looked up.
    private(set) var current: [String: Photo] = [:]
    /// Ids of photos in the open book that the library does not know any more. They stay in the book's files, for it may come back, but not in sight in a tray.
    private(set) var gone: Set<String> = []
    /// The library knows not one photo of the open book: it is another one than its pages were made from, and all it has would count as new.
    @ObservationIgnored private var isElsewhere = false
    /// What the months offer says something about the photos of this book. Not while the folder or its disk is away, or when the library is another one: then every photo looks like a stranger.
    var knowsItsPhotos: Bool { !isElsewhere && offered.values.contains { !$0.isEmpty } }
    /// Counts what came from the library while the app ran, so that lists of photos know they are out of date.
    private(set) var arrivals = 0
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
    /// More news than one at once: the first is not lost under the second, and none is said twice.
    func tell(_ news: String) { problem = problem.map { $0 == news ? $0 : "\($0)\n\n\(news)" } ?? news }

    /// The one switch for leaving receipts and documents in the tray where photos come by date. false puts everything on a page.
    nonisolated static let leavesOutUseful = true
    /// Which photos those are; a test or a check has its own answer.
    @ObservationIgnored var isUseful: @Sendable (_ photoID: String, PhotoAnalysis?) -> Bool = { _, analysis in analysis?.isUseful ?? false }
    /// Hears in words what is worth knowing for a moment, and is no mistake.
    @ObservationIgnored var informs: (String) -> Void = { _ in }

    init(library: PhotoLibrary, store: BookStore, layouter: PageLayouter) {
        self.library = library; self.store = store; self.layouter = layouter
        year = YearBook(cover: Cover(year: bookCalendar.component(.year, from: .now), months: []))
    }

    // MARK: Opening

    /// The folder all photos come from; nil when they come from Apple Photos.
    var photoFolder: URL? { (library as? PhotoSource)?.folder }
    /// How far the look at that folder has come, while there is one.
    var looking: FolderPhotos.Look? { (library as? PhotoSource)?.looking }
    var hasSavedBooks: Bool { let own = store.ownBooks(); return store.isLocked || !store.saved().isEmpty || !store.covers().isEmpty || !own.books.isEmpty || !own.unreadable.isEmpty }
    /// Somebody has made pages before. A book of one's own that has only its name and chapters is not one of them yet.
    var hasSavedPages: Bool {
        if store.isLocked || !store.saved().isEmpty { return true }
        let own = store.ownBooks()
        if !own.unreadable.isEmpty { return true }
        return own.books.contains { let book = store.load(year: $0.number, own: $0); return !book.pages.isEmpty || !book.unreadable.isEmpty }
    }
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
        albums = Self.months(in: folders)
        let known = await knownYears(), own = store.ownBooks()
        books = own.books
        let all = known + books.map(\.number)
        if let first = all.first { years = nil; await open(all.first { $0 == UserDefaults.standard.integer(forKey: "year") } ?? first) }
        years = known
        if store.isLocked { tell(String(localized: "Your books cannot be opened. They were not changed. Check who may read this folder: \(store.folder.path)")) }
        if !own.unreadable.isEmpty { tell(String(localized: "This cannot be read in the app’s folder and was left as it is: \(own.unreadable.formatted())")) }
    }
    /// Folders named after a year, and in them those named after a month that have an album.
    private static func months(in folders: [Album]) -> [Int: [Int: [Album]]] {
        var albums: [Int: [Int: [Album]]] = [:]
        for folder in folders where folder.isFolder {
            guard let year = Int(folder.name.trimmingCharacters(in: .whitespaces)), (1900...2200).contains(year) else { continue }
            for child in folder.children ?? [] {
                if let month = monthNumber(child.name), !child.albums.isEmpty { albums[year, default: [:]][month, default: []] += child.albums }
            }
        }
        return albums
    }
    private func knownYears() async -> [Int] { Set(albums.keys).union(store.saved().map(\.year) + store.covers()).union(await library.years()).sorted(by: >) }

    /// The book that was chosen last: one that takes longer to load does not open over it.
    @ObservationIgnored private var asked: Int?

    /// Another place for the photos was chosen, and a new model opens the books. This one may still be at its first look, which can take minutes:
    /// a book it opened then would be saved, and remembered as the last one, over what the new one does.
    @ObservationIgnored private var isLeft = false
    func leave() { isLeft = true; stopLooking() }

    func open(_ number: Int) async {
        asked = number
        guard !isLeft, fills.isEmpty, exporting == nil, !isOpen(number) else { return }
        let store = store, own = books.first { $0.number == number }
        let read = opened[number] == nil ? await Task.detached { store.load(year: number, own: own) }.value : nil
        await readFavourites()
        // Everything first, so the year appears as a whole.
        let photos = await photos(of: number)
        // The year that closes could be changed until this moment; pages being made belong to it, so then it stays open.
        // The year that opens may have been opened and changed meanwhile too, so what is known of it counts, not what was read. A book may
        // have been deleted meanwhile.
        guard !isLeft, asked == number, fills.isEmpty, exporting == nil, !isOpen(number), own == nil || books.contains(where: { $0.number == number }), let next = opened[number] ?? read.map({ ($0, YearHistory(), []) }) else { return }
        if years != nil { opened[year.year] = (year, history, unsaved); unfinished[year.year] = wanted.union(missed) }
        opened[number] = nil
        stopLooking()
        offered = photos; current = [:]; gone = []; isElsewhere = false; taken = []; reshaped = []
        year = next.year; history = next.history; unsaved = next.unsaved
        previous = [:]; isRestyling = false
        sortLoose()
        UserDefaults.standard.set(number, forKey: "year")
        if !year.unreadable.isEmpty { tell(damage(year.unreadable)) }
        arrange(Set(year.pages.filter(\.needsLayout).map(\.id)))
        if let rest = unfinished.removeValue(forKey: number) { look(at: rest) }
        await lookUp()
    }
    /// What the library offers for each month or chapter of a book.
    private func photos(of number: Int) async -> [Int: [Photo]] {
        var photos: [Int: [Photo]] = [:]
        let sorted = await sorted(in: number)
        for month in YearBook.numbers(of: books.first { $0.number == number }) {
            let all = await self.photos(of: month, in: number, sorted: sorted).flatMap(\.photos)
            if !all.isEmpty { photos[month] = Dictionary(all.map { ($0.id, $0) }) { a, _ in a }.values.sorted { ($0.date, $0.id) < ($1.date, $1.id) } }
        }
        return photos
    }

    /// What is damaged, that the rest is not, and the way to mend it.
    private func damage(_ parts: Set<YearPart>) -> String {
        let names = parts.map { part in switch part { case .cover: String(localized: "Cover"); case .month(let month): year.name(month); case .name: String(localized: "Name") } }.sorted()
        let what = String(localized: "This part of the saved book cannot be read and was left as it is: \(names.formatted())")
        return versions.isEmpty ? what : what + "\n" + String(localized: "The rest of the book is fine. You can go back to an earlier version of it: open “Your Books” and choose “Versions…” there.")
    }

    /// True, with the reason, when the cover cannot be changed because its file cannot be read.
    func refusesCover() -> Bool {
        guard year.unreadable.contains(.cover) else { return false }
        problem = damage([.cover])
        return true
    }

    func readFavourites() async {
        let now = await library.favourites()
        if now != favourites { favourites = now }
    }

    /// Before the years are known, `year` is only an empty stand-in.
    private func isOpen(_ number: Int) -> Bool { years != nil && year.year == number }

    /// The ids of all photos in the month folders of a year. Where one month has no folder, its other photos come by date, and no photo comes twice.
    private func sorted(in number: Int) async -> Set<String> {
        guard let folders = albums[number], folders.count < 12, !books.contains(where: { $0.number == number }) else { return [] }
        var ids: Set<String> = []
        for album in folders.values.joined() { ids.formUnion(await library.photos(in: album.id).map(\.id)) }
        return ids
    }
    private func photos(of month: Int, in number: Int, sorted: Set<String>) async -> [Source] {
        if let own = books.first(where: { $0.number == number }) {
            guard own.chapters.indices.contains(month - 1) else { return [] }
            let chapter = own.chapters[month - 1]
            let photos = if let album = chapter.album { await library.photos(in: album) } else { await library.photos(from: chapter.from ?? .distantPast, to: chapter.to ?? .distantFuture) }
            let clocks = await learnClocks(of: photos)
            return [Source(name: chapter.name, photos: photos.filter { chapter.takes($0, clocks: clocks) }, clocks: clocks)]
        }
        guard let folders = albums[number]?[month] else {
            guard let time = yearSpan(number, month: month) else { return [] }
            let photos = await library.photos(from: time.start, to: time.end).filter { !sorted.contains($0.id) }
            return [Source(name: "", photos: photos, clocks: await learnClocks(of: photos))]
        }
        var sources: [Source] = []
        for album in folders {
            let photos = await library.photos(in: album.id)
            sources.append(Source(name: album.name, photos: photos, clocks: await learnClocks(of: photos)))
        }
        return sources
    }

    /// The same with the trips of a month by date: short albums, which get pages and titles of their own. Only what makes pages asks for them. For the photos that are offered it
    /// makes no difference, and all albums have to be read.
    private func withTrips(_ sources: [Source]) async -> [Source] {
        guard year.own == nil, sources.count == 1, let month = sources.first, month.name.isEmpty, !month.photos.isEmpty else { return sources }
        let albums: [(name: String, photos: [Photo])]
        if let short { albums = short } else {
            var found: [(name: String, photos: [Photo])] = [], seen: Set<String> = []
            for album in folders.flatMap(\.albums) where seen.insert(album.id).inserted {
                let photos = await library.photos(in: album.id)
                if Task.isCancelled { return sources }
                // Apple's own album of the favourites is no trip, also when it is a small one.
                if isTrip(album.name, photos), Set(photos.map(\.id)) != favourites { found.append((album.name, photos)) }
            }
            albums = found; short = found
        }
        return BookCore.withTrips(month, albums)
    }
    /// The albums that can be a trip, with their photos. Known until all pages are made that were asked for: a year has twelve months.
    @ObservationIgnored private var short: [(name: String, photos: [Photo])]?

    /// Asks where the photos were taken, for their days.
    @discardableResult func learnClocks(of photos: [Photo]) async -> Clocks {
        let new = await library.clocks(photos)
        var all = clocks
        all.add(new)
        if all != clocks { clocks = all }
        return new
    }
    /// When a photo was taken, in words, by the clocks there; nil for one without a date.
    func day(of photo: Photo) -> String? { photo.date == .distantPast ? nil : clocks.date(photo).formatted(date: .long, time: .shortened) }

    private func sortLoose() {
        let used = Set(year.months.flatMap { $0.pages.flatMap { $0.placed.map(\.id) } + $0.aside.map(\.id) })
        var new: [Int: [Photo]] = [:], late: [Int: [Photo]] = [:]
        var shown: Set<String> = []
        for month in year.numbers {
            let book = year.month(month)
            // Pages were made of all photos there were, so what is nowhere in the book came later.
            var photos = (book?.aside ?? []).filter { !gone.contains($0.id) }, rest = (offered[month] ?? []).filter { !used.contains($0.id) }
            if isElsewhere, book?.pages.isEmpty == false { rest = [] }
            // Albums of a book may share photos; the first one that has not used them shows them.
            if year.own != nil { photos.removeAll { !shown.insert($0.id).inserted }; rest.removeAll { !shown.insert($0.id).inserted } }
            if !rest.isEmpty, book?.pages.isEmpty == false { late[month] = rest }
            photos += rest
            if !photos.isEmpty { new[month] = photos.sorted { ($0.date, $0.id) < ($1.date, $1.id) } }
        }
        if late != self.late { self.late = late }
        if new != loose { loose = new }
    }

    // MARK: What has changed in the library

    @ObservationIgnored private var isRefreshing = false
    /// When the library was last asked, and how long it took to answer.
    @ObservationIgnored private var refreshed = (at: Date.distantPast, took: 0.0)
    /// From this many seconds on an answer was slow, and the library is left alone for ten times as long as it took.
    @ObservationIgnored var slowAnswer = 1.0

    /// Takes over new albums, years and photos, and what became of those in the open book. For the moment somebody comes back to the app. Returns the ids of photos
    /// that look different now.
    func refresh() async -> Set<String> {
        // A large folder on a slow disk is not gone through at every click on the app.
        guard canChange, years != nil, !isStarting, !isRefreshing, refreshed.took < slowAnswer || Date.now.timeIntervalSince(refreshed.at) > 10 * refreshed.took else { return [] }
        isRefreshing = true
        let start = Date.now
        defer { isRefreshing = false; refreshed = (.now, Date.now.timeIntervalSince(start)) }
        guard await isFolderThere() else { return [] }
        short = nil
        let folders = await library.albums()
        if folders != self.folders { self.folders = folders; albums = Self.months(in: folders); arrivals += 1 }
        // The open one stays, also when its last photo has gone.
        let known = Set(await knownYears()).union(year.own == nil ? [year.year] : []).sorted(by: >)
        if known != years { years = known; arrivals += 1 }
        await readFavourites()
        await offerAgain()
        await lookUp()
        let edited = await library.edited()
        // What was found out about them was in the old picture.
        for id in edited { subjects[id] = nil }
        if !edited.isEmpty { arrivals += 1 }
        return edited
    }
    private func offerAgain() async {
        let number = year.year, photos = await photos(of: number)
        guard number == year.year, canChange, photos != offered else { return }
        offered = photos; arrivals += 1
        sortLoose()
    }

    @ObservationIgnored private var isAway = false
    /// Always true for Apple Photos.
    private func isFolderThere() async -> Bool {
        guard photoFolder != nil else { return true }
        let isThere = await library.authorize()
        if !Task.isCancelled { isAway = !isThere }  // who was called off got no answer
        return isThere
    }
    private var awayText: String { String(localized: "Your folder “\(photoFolder?.lastPathComponent ?? "")” cannot be reached. Connect its disk; your book is safe.") }
    @ObservationIgnored private var askedForFolder = Date.distantPast
    /// A picture did not come. When that is because the whole folder is not there, says so, once until it is back.
    func missedPicture() {
        guard photoFolder != nil, !isAway, Date.now.timeIntervalSince(askedForFolder) > 10 else { return }
        askedForFolder = .now
        Task { if !(await isFolderThere()) { tell(awayText) } }
    }

    /// Shapes that this book has taken over since it was opened. Who undoes that keeps the old ones.
    @ObservationIgnored private var taken: Set<Photo> = []
    /// Of these the book itself may still tell where the faces were in the old picture.
    @ObservationIgnored private var reshaped: Set<String> = []

    /// Compares the photos of the open book with the library. Those that moved within the person's folder are found again, and where one was cropped or turned
    /// its page is arranged anew; both are told, with a version of the book from before. True when pages have changed.
    @discardableResult private func lookUp() async -> Bool {
        let number = year.year, held = year.held
        guard !held.isEmpty, let found = await library.find(held), number == year.year, fills.isEmpty else { return false }
        // When not one is there, it is the library that is another one.
        isElsewhere = found.isEmpty
        let missing = isElsewhere ? [] : Set(held.map(\.id)).subtracting(found.keys)
        if missing != gone { gone = missing; arrivals += 1 }
        current = Dictionary(found.values.map { ($0.id, $0) }) { a, _ in a }
        let moved = found.filter { $0.key != $0.value.id }.mapValues(\.id), albums = movedAlbums(moved)
        if !moved.isEmpty || !albums.isEmpty {
            keepByItself()
            history.move(moved, albums: albums)
            var new = year
            new.move(moved, albums: albums)
            unsaved.formUnion(new.changes(since: year))
            year = new
            written?.move(moved, albums: albums)  // the files for printing show the same photos
            save()
            if !moved.isEmpty { tell(String(localized: "\(moved.count) photos were moved in your folder and found again.")) }
            if !albums.isEmpty { await offerAgain() }
            guard number == year.year, fills.isEmpty else { return false }
        }
        sortLoose()

        var shapes: [String: Photo] = [:]
        for photo in year.held { if let now = current[photo.id], !now.isShaped(like: photo), !taken.contains(now) { shapes[photo.id] = now } }
        if shapes.isEmpty { return false }
        taken.formUnion(shapes.values)
        for id in shapes.keys { subjects[id] = nil; reshaped.insert(id) }
        // In the tray nothing was arranged with them, so there is nothing to look at.
        let arranged = Set(year.pages.flatMap(\.placed).map(\.photo.id) + [year.cover.front, year.cover.back].compactMap { $0?.photo.id })
        let count = shapes.keys.filter(arranged.contains).count
        if count > 0 { keepByItself() }
        edit { $0.reshape(shapes) }
        if count == 0 { return false }
        tell(String(localized: "\(count) photos were cropped or turned since their pages were made. These pages are arranged anew: please look at them. Undo brings the old ones back."))
        return true
    }
    /// The albums of the open book that are at another place in the person's folder now: where their photos were found or, for one whose chapter has no pages
    /// yet, the only one with its name.
    private func movedAlbums(_ photos: [String: String]) -> [String: String] {
        guard photoFolder != nil, let own = year.own else { return [:] }
        let there = Set(folders.flatMap(\.albums).map(\.id))
        func home(_ photo: String) -> String { (photo as NSString).deletingLastPathComponent }
        var moved: [String: String] = [:]
        for album in Set(own.chapters.compactMap(\.album)) where !there.contains(where: { Self.bare($0) == Self.bare(album) }) {
            let homes = Set(photos.filter { home($0.key) == Self.bare(album) }.values.map(home))
            let name = (Self.bare(album) as NSString).lastPathComponent
            let found = homes.isEmpty ? there.filter { !name.isEmpty && (Self.bare($0) as NSString).lastPathComponent == name } : there.filter { homes.contains(Self.bare($0)) }
            if homes.count < 2, found.count == 1, let new = found.first { moved[album] = new }
        }
        return moved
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
        if own != nil || albums[number] != nil { all = await photos(of: number).sorted { $0.key < $1.key }.flatMap(\.value) }
        else if let time = yearSpan(number) { all = await library.photos(from: time.start, to: time.end) }
        let step = max(1, all.count / 9)
        return Glance(book: book, photos: stride(from: 0, to: all.count, by: step).prefix(9).map { all[$0] }, count: all.count)
    }
    /// Years with pages. One that was started over still has its files, with nothing in them.
    var started: Set<Int> {
        Set(store.saved().map(\.year)).union(opened.keys).union([year.year]).filter { number in
            if number == year.year { return !year.pages.isEmpty }
            if let known = opened[number] { return !known.year.pages.isEmpty }
            return store.hasPages(number)
        }
    }
    /// Years without pages that still have versions to go back to.
    var kept: Set<Int> { Set(years ?? []).filter { !store.versions(of: $0).isEmpty } }
    /// Where all books lie. Made when there is none yet, so that it can be shown.
    func booksFolder() -> URL {
        try? FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        return store.folder
    }

    // MARK: Books of their own

    /// Another book can be opened, made or deleted.
    var canChange: Bool { fills.isEmpty && exporting == nil }
    private func sortBooks() { books.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }

    /// Makes a book and returns its number, to open it. `isChosen`: somebody wants this product, not only its shape. `front` is the photo its cover was shown with.
    func make(_ name: String, _ chapters: [OwnBook.Chapter], for product: PrintProduct = .saal28, isChosen: Bool = false, front: Photo? = nil, length: Int? = nil) -> Int? {
        let book = OwnBook(number: store.freeNumber(), name: name, chapters: chapters)
        do {
            try store.save(book)
            if product != .saal28 || isChosen || front != nil || length != nil {
                var cover = Cover(year: book.number, name: name)
                cover.choose(product, forNow: !isChosen)
                cover.setPhoto(front, on: .front)
                cover.length = length
                do { try store.save(cover) } catch { _ = try? store.delete(book.number); throw error }  // or it would come back as a square one
            }
        } catch { problem = String(localized: "The book could not be made. (\(error.localizedDescription))"); return nil }
        books.append(book); sortBooks()
        if let front { unfinished[book.number] = [.cover(.front, front)] }  // or a face on it may be cut off
        return book.number
    }

    /// There has to be something to open instead.
    var canDelete: Bool { canChange && year.own != nil && (years ?? []).count + books.count > 1 }
    /// Moves the open book to the Trash and opens the one somebody came from, or else the newest year.
    func delete(then home: Int? = nil) async {
        guard canDelete, let own = year.own else { return }
        let others = (years ?? []) + books.map(\.number).filter { $0 != own.number }
        guard let next = others.first(where: { $0 == home }) ?? others.first else { return }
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
    /// After the photos come from another place a new model has the same books: what `other` deleted can still be brought back. Its undo steps know the photos of the old place.
    func takeDeleted(from other: BookModel) { deleted = other.deleted.map { (($0.book.year, YearHistory(), $0.book.unsaved), $0.copy) } }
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

    /// Only a year: a book of one's own is thrown away instead.
    var canStartOver: Bool { canChange && year.own == nil && !year.pages.isEmpty }
    /// Takes all pages out of the open year, and what was done to its cover. One step, and the book from before is a version.
    func startOver() {
        guard canStartOver, isSaved() else { return }
        do { try store.keepByItself(year) } catch { problem = String(localized: "The version could not be kept. (\(error.localizedDescription))"); return }
        edit { $0.startOver(); return [] }
    }

    /// The album a chapter of the open book takes its photos from; nil when it is gone, or the chapter takes them by date.
    func album(of number: Int) -> Album? {
        guard let id = albumID(of: number) else { return nil }
        return folders.lazy.flatMap(\.albums).first { Self.bare($0.id) == Self.bare(id) }
    }
    /// The library, or the chosen folder, does not have that album any more.
    func lacksAlbum(_ number: Int) -> Bool { albumID(of: number) != nil && album(of: number) == nil }
    private func albumID(of number: Int) -> String? {
        guard let own = year.own, own.chapters.indices.contains(number - 1) else { return nil }
        return own.chapters[number - 1].album
    }
    /// "Trips/" is what lies in the folder "Trips" beside its sub-folders.
    private static func bare(_ album: String) -> String { album.hasSuffix("/") ? String(album.dropLast()) : album }

    /// Years and books that another copy of the app has saved in a folder.
    func books(in folder: URL) -> (books: [OtherBook], unreadable: [String]) { save(); return store.look(in: folder) }
    /// Copies them here; what they replace is kept as a version and goes to the Trash. Returns the number of one to open.
    func bring(_ found: [OtherBook]) -> Int? {
        guard canChange else { return nil }
        var here: [Int] = [], failed: [String] = [], withoutVersions: [String] = [], reason = ""
        for book in found {
            let name = String(localized: "“\(book.name)”")
            do {
                if try !store.bring(book) { withoutVersions.append(name) }
                here.append(book.number)
            } catch { failed.append(name); reason = error.localizedDescription }
        }
        if !failed.isEmpty { tell(String(localized: "Could not be brought in: \(failed.formatted()). What you have here is as before. (\(reason))")) }
        if !withoutVersions.isEmpty { tell(String(localized: "Brought in, but not with all versions: \(withoutVersions.formatted()). They are still in the folder they come from.")) }
        // What was known of a replaced book, in memory or to bring back, is out of date.
        forget(here)
        books = store.ownBooks().books
        years = Set(years ?? []).union(here.filter { !OwnBook.numbers.contains($0) }).sorted(by: >)
        // Apple's ids are no file names.
        if library is PhotoSource, photoFolder == nil {
            let photos = here.flatMap { number in store.load(year: number, own: books.first { $0.number == number }).held }
            func isFile(_ photo: Photo) -> Bool { UTType(filenameExtension: (photo.id as NSString).pathExtension)?.conforms(to: .image) == true }
            if photos.contains(where: isFile) { tell(String(localized: "These books take their photos from a folder. Choose it under File, Photos From.")) }
        }
        guard here.contains(year.year) else { return here.first }
        history = YearHistory(); unsaved = []; taken = []; reshaped = []
        year = store.load(year: year.year, own: books.first { $0.number == year.year })
        arrange(Set(year.pages.filter(\.needsLayout).map(\.id)))
        Task { await lookUp() }
        return year.year
    }
    /// Their files were replaced: an old copy would write itself over them.
    private func forget(_ numbers: [Int]) {
        for number in numbers { opened[number] = nil; unfinished[number] = nil }
        previous = [:]; isRestyling = false
        if numbers.contains(year.year) { stopLooking() }
        deleted.removeAll { numbers.contains($0.book.year.year) }
    }

    // MARK: Versions of the open book

    /// Newest first, read from the disk.
    var versions: [BookVersion] { store.versions(of: year.year) }
    var canKeepVersion: Bool { canChange && years != nil && !year.pages.isEmpty }
    func keepVersion() {
        guard canKeepVersion, isSaved() else { return }
        do { try store.keepByHand(year) } catch { problem = String(localized: "The version could not be kept. (\(error.localizedDescription))") }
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
        Task { await lookUp() }  // its photos may have moved since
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
        let pages = change(&new)
        new.forgetCrops(since: year)
        // A cover that cannot be read is not replaced on the disk, so a change to the plain one shown in its place would be lost.
        let isRefused = new.unreadable.contains(.cover) && new.cover != year.cover
        if isRefused { new.cover = year.cover }
        let seats = new.unseen(since: year), again = missed
        new.see(known(seats))
        let parts = new.changes(since: year)
        if parts.isEmpty { if isRefused { _ = refusesCover() }; return }
        // A month that is being filled is about to be replaced.
        if parts.contains(where: { if case .month(let month) = $0 { isFilling(month) } else { false } }) { return refuses() }
        let isRestyled = new.changedPages(since: year) > Self.many
        if new.pageHeight != year.pageHeight && !year.pages.isEmpty || isRestyled && !isRestyling { keepByItself() }
        isRestyling = isRestyled
        unsaved.formUnion(history.record(year, new, typing: field))
        year = new
        save()
        arrange(pages)
        missed = []
        look(at: seats.union(again))
    }
    /// A change to more pages than this at once is a large one: a look or a font for the whole book.
    private static let many = 10
    /// The last change was such a one too: somebody tries one look after the other, or moves a slider, and the book from before is kept already.
    @ObservationIgnored private var isRestyling = false
    /// The next letter is a new step. Pages that need another layout for their new words wait for this moment.
    func endTyping() { history.endTyping(); arrange(Set(year.pages.filter(\.needsLayout).map(\.id))) }
    /// The page with its layout worked out, not in the book: for trying things on.
    func laidOut(_ page: Page) async throws -> Page { try await page.laidOut(by: layouter, favourites: favourites) }
    /// What a tool holds that is not in the book yet is taken back first; true when there was something.
    @ObservationIgnored var takesBack: () -> Bool = { false }
    /// Says that a change came to nothing, because the pages of its month are being made.
    @ObservationIgnored var refuses: () -> Void = { NSSound.beep() }
    /// Hears in words what was done without a pointer.
    @ObservationIgnored var says: (String) -> Void = { _ in }
    func drop(_ photo: Photo, on target: DropTarget) { edit { $0.drop(photo, on: target) } }
    /// Puts a photo on a page of its own month where no page is open to take it; a month without pages gets its first one, all in one step.
    /// Returns the page, or nil when the month takes nothing now, which has been said then.
    func putInItsMonth(_ photo: Photo) -> UUID? {
        let month = home(of: photo), waiting = loose[month] ?? []
        if isFilling(month) { refuses(); return nil }
        var page: UUID?
        edit { year in
            guard let there = year.pageToJoin(for: photo, in: month) ?? year.begin(month: month, with: waiting) ?? year.addPage(in: month) else { return [] }
            page = there
            return year.drop(photo, on: .add(there))
        }
        if page == nil { NSSound.beep() }
        return year.page(of: photo.id)?.id == page ? page : nil
    }
    /// The photo's own month can take it: no pages are being made for it, and its file can be read.
    func hasRoom(for photo: Photo) -> Bool {
        let month = home(of: photo)
        return !isFilling(month) && !year.unreadable.contains(.month(month))
    }
    /// Where a photo lies or is offered, else the month it was taken in. A book of its own has no other place for one from elsewhere than where its pages begin.
    private func home(of photo: Photo) -> Int {
        func has(_ photos: [Photo]?) -> Bool { photos?.contains { $0.id == photo.id } ?? false }
        if let there = year.numbers.first(where: { has(loose[$0]) || has(offered[$0]) }) { return there }
        if year.own == nil { return bookCalendar.component(.month, from: clocks.date(photo)) }
        return year.months.first { !$0.pages.isEmpty }?.month ?? year.numbers.first ?? 1
    }

    /// There is a step, but while pages are being made for the month it changed it has to wait.
    var hasUndo: Bool { history.canUndo }
    var hasRedo: Bool { history.canRedo }
    var canUndo: Bool { history.canUndo && !isFilling(history.undoParts) }
    var canRedo: Bool { history.canRedo && !isFilling(history.redoParts) }
    private func isFilling(_ parts: Set<YearPart>) -> Bool { fills.keys.contains { parts.contains(.month($0)) } }
    /// Hears after each step back or forward how the book was before it, to show where it changed.
    @ObservationIgnored var wentBack: (YearBook) -> Void = { _ in }
    func undo() { if takesBack() { return }; if canUndo { step(isBack: true) { $0.undo(&$1) }; says(String(localized: "Undone")) } }
    func redo() { if canRedo { step(isBack: false) { $0.redo(&$1) }; says(String(localized: "Redone")) } }
    private func step(isBack: Bool, _ step: (inout YearHistory, inout YearBook) -> Set<YearPart>) {
        let old = year
        var new = old
        isRestyling = false
        let parts = step(&history, &new)
        new.keepSubjects(of: year)
        // Going back shows the crops of before, so what the undone step wanted to know is no longer wanted. The same step once more wants it again.
        let seats = new.unseen(since: year)
        if isBack { wanted.subtract(seats) } else { new.see(known(seats)); look(at: seats) }
        unsaved.formUnion(parts)
        year = new
        save()
        arrange(Set(year.months.filter { parts.contains(.month($0.month)) }.flatMap(\.pages).filter(\.needsLayout).map(\.id)))
        wentBack(old)
    }

    /// Something of this book or another one is not on the disk, because saving failed.
    var isUnsaved: Bool { !unsaved.isEmpty || opened.contains { !$0.value.unsaved.isEmpty } }
    /// The message comes once, not after every letter. From then on "Not Saved" stands in the bar until saving works again.
    @ObservationIgnored private var hasTold = false

    private func save(isAsked: Bool = false) {
        var failure: Error?
        do { try store.save(year, &unsaved) } catch { failure = error }
        // What another year could not save tries again too.
        for (number, other) in opened where !other.unsaved.isEmpty {
            do { try store.save(other.year, &opened[number]!.unsaved) } catch { failure = failure ?? error }
        }
        guard let failure else { hasTold = false; return }
        if hasTold && !isAsked { return }
        hasTold = true
        problem = String(localized: "Your last change could not be saved. Keep the app open, and make room if the disk is full. Then click “Not Saved” at the top to try again. (\(failure.localizedDescription))")
    }

    /// Tries once more to save what is not saved yet, also of other books. False, with a message, when that fails.
    func saveAll() -> Bool { save(isAsked: true); return !isUnsaved }
    /// The same without a word when it fails again.
    func saveAgain() { if isUnsaved { hasTold = true; save() } }

    /// What would be lost if the app ended now, after one more try to save.
    enum Loss { case changes, files, pages }
    func lossAtQuitting() -> Loss? {
        saveAgain()
        return isUnsaved ? .changes : work
    }
    /// What takes a while and ends with the app.
    var work: Loss? { exporting != nil ? .files : fills.isEmpty ? nil : .pages }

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
    /// The same for books that are closed.
    @ObservationIgnored private var unfinished: [Int: Set<YearBook.Seat>] = [:]
    /// Their picture did not come. They are tried once more, with the next change or before the files for printing.
    @ObservationIgnored private var missed: Set<YearBook.Seat> = []
    @ObservationIgnored private var retried: Set<String> = []
    /// Nobody waits for this but the files for printing: until then a photo is cropped around its middle.
    @ObservationIgnored private(set) var isLooking = false
    /// Finds what matters in a photo; a test has its own answer.
    @ObservationIgnored var finds: @Sendable (CGImage) async -> PhotoSubject? = { await PhotoSubject.of($0) }
    /// Enough to find a face in.
    nonisolated static let lookPixels = 400

    func subject(of photoID: String) -> PhotoSubject? { if let known = subjects[photoID] { known } else { reshaped.contains(photoID) ? nil : year.subject(of: photoID) } }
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
        let library = library, finds = finds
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
                            return (photo.id, await finds(image))
                        }
                    }
                    for _ in 0..<2 { next() }
                    for await found in group {
                        if let (id, subject) = found { subjects.updateValue(subject, forKey: id) }
                        next()
                    }
                }
                // Another book, or an undo, may have taken them back meanwhile.
                let still = wanted.intersection(some), found = known(still)
                wanted.subtract(some)
                for seat in still where !subjects.keys.contains(seat.photo.id) && !retried.contains(seat.photo.id) { missed.insert(seat) }
                retried.formUnion(missed.map(\.photo.id))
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
    func stopLooking() { wanted = []; missed = [] }

    // MARK: Filling

    func isFilling(_ month: Int) -> Bool { fills[month] != nil }
    func isFilling(_ home: Home, in year: YearBook) -> Bool {
        switch home {
        case .page(let id): year.months.first { $0.pages.contains { $0.id == id } }.map { isFilling($0.month) } ?? false
        case .loose(let month): isFilling(month)
        case .cover: false
        }
    }
    func canFill(_ month: Int) -> Bool { !isFilling(month) && exporting == nil && offered[month] != nil && !year.unreadable.contains(.month(month)) }

    /// The months without pages that could have some, in the order to make them. A photo in several albums goes to the first of them that is made, so
    /// a small one comes before "Family", which would take everything from it.
    var empty: [Int] {
        let empty = year.numbers.filter { year.month($0)?.pages.isEmpty ?? true && canFill($0) }
        var seen: Set<String> = []
        let isShared = year.own != nil && empty.contains { month in offered[month]?.contains { !seen.insert($0.id).inserted } ?? false }
        return isShared ? empty.sorted { (offered[$0]?.count ?? 0, $0) < (offered[$1]?.count ?? 0, $1) } : empty
    }

    /// Makes the pages of a month. One month at a time; the others wait in line.
    func fill(_ month: Int) { line(up: month, onlyLate: false) }
    /// The same with so many pages, or, nil, with as many as the photos need. The month remembers it for the next time.
    func fill(_ month: Int, length: Int?) {
        guard canFill(month) else { return }
        wishes[month] = .some(length)
        fill(month)
    }
    @ObservationIgnored private var wishes: [Int: Int?] = [:]

    /// The months whose pages are made when all of them are made anew.
    var fillable: [Int] { let empty = empty; return empty + year.numbers.filter { !empty.contains($0) && canFill($0) } }
    /// All pages of the book anew, so that it has about `length` of them; nil makes as many as the photos need. One step to undo: nothing changes before the last one is there.
    func fillAll(length: Int?) {
        let months = fillable
        guard canChange, !months.isEmpty, !year.unreadable.contains(.cover) else { return }
        whole = Whole(length: length, months: Set(months), book: year)
        whole?.book.cover.length = length
        for month in months { whole?.book.edit(month: month) { $0.length = nil } }
        months.forEach(fill)
    }
    private struct Whole {
        let length: Int?, months: Set<Int>
        /// As it will be. The months that are made already are in it.
        var book: YearBook
        var made: [MonthBook] = [], sources: [Int: [Source]] = [:]
    }
    @ObservationIgnored private var whole: Whole?

    /// How many photos there are for each month or chapter. One that several albums share counts in the first.
    var counts: [Int: Int] {
        var seen: Set<String> = [], counts: [Int: Int] = [:]
        for month in year.numbers {
            let count = (offered[month] ?? []).count { seen.insert($0.id).inserted }
            if count > 0 { counts[month] = count }
        }
        return counts
    }
    /// How many pages a month will have by the wishes there are, its own or that for the whole book. nil: as many as its photos need.
    private func length(of month: Int, in book: YearBook) -> Int? { book.lengths(photos: counts)[month] }

    /// What the photos of these months are now, with their trips, for saying beforehand how many pages there will be.
    func listed(_ months: [Int]) async -> [Int: [Source]] {
        let number = year.year, sorted = await sorted(in: number)
        var all: [Int: [Source]] = [:]
        for month in months {
            all[month] = await withTrips(photos(of: month, in: number, sorted: sorted))
            if Task.isCancelled || number != year.year { return [:] }
        }
        return all
    }
    /// About what these would come to. `isWhole`: the wish is for all of the book, else for this one month.
    func likely(_ sources: [Int: [Source]], length: Int?, isWhole: Bool) async -> Likely {
        var book = year
        if isWhole {
            book.cover.length = length
            for month in sources.keys { book.edit(month: month) { $0.length = nil } }
        } else { for month in sources.keys { book.edit(month: month) { $0.length = length } } }
        // A month without pages is not in the book yet, so its wish has to be told.
        let wishes = isWhole ? book.lengths(photos: counts) : length.map { wish in sources.mapValues { _ in wish } } ?? book.lengths(photos: counts), new = book, favourites = favourites
        return await Task.detached { sources.reduce(.nothing) { $0 + new.likely(month: $1.key, from: $1.value, favourites: favourites, length: wishes[$1.key]) } }.value
    }
    /// What the tray of these months will hold when `left` photos find no room on their new pages: how many more than now, or, where nothing waits yet or no more will, how many in all.
    func waiting(_ left: Int, of months: [Int]) -> (count: Int, isMore: Bool) {
        var now = 0, stay = 0
        for month in months {
            // Without pages all photos of a month lie there, and nobody calls that a tray.
            guard let book = year.month(month), !book.pages.isEmpty, let tray = loose[month] else { continue }
            now += tray.count
            // What only had no room is offered to the new pages again, and so is everything where no page has a photo.
            guard book.pages.contains(where: { !$0.placed.isEmpty }) else { continue }
            let aside = Set(book.aside.map(\.id)).subtracting(book.leftOut?.weaker ?? [])
            stay += tray.count { aside.contains($0.id) }
        }
        let all = stay + left
        return now > 0 && all > now ? (all - now, true) : (all, false)
    }
    /// The whole book at one click.
    func fillEmpty() { empty.forEach(fill) }
    /// Makes pages for photos that came later, behind those the month has.
    func fillLate(_ month: Int) { if late[month] != nil { line(up: month, onlyLate: true) } }
    /// They are no news any more.
    func leaveLate(_ month: Int) { if let photos = late[month] { edit { $0.edit(month: month) { $0.aside += photos }; return [] } } }

    @ObservationIgnored private var addsOnly: Set<Int> = []
    private func line(up month: Int, onlyLate: Bool) {
        guard canFill(month) else { return }
        if onlyLate { addsOnly.insert(month) } else { addsOnly.remove(month) }
        fills[month] = Fill(text: String(localized: "Waiting…"), progress: 0)
        waiting.append(month)
        fillNext()
    }
    func cancelFill(_ month: Int) {
        // Without one of them the book would not be as long as it should.
        if let all = whole?.months, all.contains(month) { whole = nil; all.forEach(cancelFill); return }
        wishes[month] = nil
        waiting.removeAll { $0 == month }
        fills[month] = nil
        if filling?.month == month { filling?.work.cancel() }
    }
    func cancelFills() { Array(fills.keys).forEach(cancelFill) }
    private func fillNext() {
        guard filling == nil, let month = waiting.first else { return }
        waiting.removeFirst()
        filling = (month, Task {
            let awake = Self.stayAwake("Making pages")
            defer { ProcessInfo.processInfo.endActivity(awake) }
            do { if addsOnly.contains(month) { try await addPages(month) } else { try await makePages(month) } }
            catch { if !Task.isCancelled { problem = String(localized: "The pages for \(year.name(month)) could not be made. (\(error.localizedDescription))") } }
            if !Task.isCancelled {
                if whole?.months.contains(month) != true { fills[month] = nil }
                wishes[month] = nil
            }
            filling = nil
            if waiting.isEmpty { putWhole(); short = nil; tellLeftOut() }
            fillNext()
        })
    }

    /// The photos of a month as they are now, read anew.
    private func sources(for month: Int) async throws -> [Source] {
        guard await isFolderThere() else { throw LibraryError(errorDescription: awayText) }  // or nothing could be looked at, and all near-identical photos would be in
        fills[month]?.text = String(localized: "Looking…")  // no longer than "Make Pages": it stands in the same room beside the month's name
        let number = year.year
        await readFavourites()
        let sources = await withTrips(photos(of: month, in: number, sorted: sorted(in: number)))
        // The album was deleted or emptied since the book was opened.
        if sources.allSatisfy(\.photos.isEmpty) { throw LibraryError(errorDescription: String(localized: "Its photos were not found. The book stays as it is.")) }
        return sources
    }
    /// Work for another thread that ends when the fill is cancelled.
    private func aside<Result: Sendable>(_ work: @escaping @Sendable () -> Result) async throws -> Result {
        let task = Task.detached { work() }
        let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        try Task.checkCancellation()
        return result
    }

    private func makePages(_ month: Int) async throws {
        let sources = try await sources(for: month)
        let analysed = try await analyse(Set(sources.flatMap(\.photos)).sorted { ($0.date, $0.id) < ($1.date, $1.id) }) { done in self.fills[month]?.progress = done * Fill.looking }
        fills[month]?.text = String(localized: "Making…")
        let now = whole?.book ?? year, quality = analysed.mapValues(\.quality), favourites = favourites, useful = useful(sources, analysed)
        let own: Int? = wishes[month] ?? now.month(month)?.length
        var asked = now
        if own == nil { asked.edit(month: month) { $0.length = nil } }
        let length = own ?? length(of: month, in: asked)
        var (book, events) = try await aside {
            now.fill(month: month, from: sources, quality: quality, favourites: favourites, useful: useful, length: length) { a, b in
                guard let x = analysed[a.id], let y = analysed[b.id] else { return nil }
                return x.distance(to: y)
            }
        }
        // They lie in other months, or were taken off by hand. A title page and nothing else is no chapter.
        if !book.pages.contains(where: { !$0.placed.isEmpty }) { throw LibraryError(errorDescription: String(localized: "All its photos are in the book already.")) }
        book.length = own
        try await arrange(&book, for: month)
        if whole?.months.contains(month) == true {
            whole?.book.put(book); whole?.made.append(book); whole?.sources[month] = sources
            fills[month] = Fill(text: String(localized: "Waiting…"), progress: 1)
            return
        }
        // Only a tray is nothing to bring back, and must not take the place of real pages.
        if let old = year.month(month), !old.pages.isEmpty {
            keepByItself()
            try store.savePrevious(old)
            previous[month] = true
        }
        offer(sources, for: month)
        fills[month] = nil
        lastFill = (month, events)
        edit { $0.put(book) }
        note(book)
        says(String(localized: "Pages made: \(year.name(month))"))
    }
    /// All months are made, and the book changes in one step.
    private func putWhole() {
        guard let done = whole else { return }
        whole = nil
        for month in done.months { fills[month] = nil }
        if done.made.isEmpty { return }
        if !year.pages.isEmpty { keepByItself() }
        for book in done.made {
            if let old = year.month(book.month), !old.pages.isEmpty, (try? store.savePrevious(old)) != nil { previous[book.month] = true }
            if let sources = done.sources[book.month] { offer(sources, for: book.month) }
        }
        edit { year in
            year.cover.length = done.length
            for book in done.made { year.put(book) }
            return Set(year.pages.filter(\.needsLayout).map(\.id))
        }
        done.made.forEach(note)
        says(String(localized: "Pages made: \(year.title)"))
    }
    /// Receipts and documents among these photos.
    private func useful(_ sources: [Source], _ analysed: [String: PhotoAnalysis]) -> Set<String> {
        guard Self.leavesOutUseful else { return [] }
        let isUseful = isUseful
        return Set(sources.flatMap(\.photos).map(\.id).filter { isUseful($0, analysed[$0]) })
    }

    /// What the app left in the tray by itself since pages were asked for.
    @ObservationIgnored private var leftOut: (months: [Int], useful: Int, weaker: Int) = ([], 0, 0)
    private func note(_ book: MonthBook) {
        guard let left = book.leftOut else { return }
        leftOut.months.append(book.month); leftOut.useful += left.useful?.count ?? 0; leftOut.weaker += left.weaker?.count ?? 0
    }
    /// Once for all months that were made one after the other.
    private func tellLeftOut() {
        let left = leftOut
        leftOut = ([], 0, 0)
        guard left.useful + left.weaker > 0 else { return }
        let place = left.months.count > 3 ? year.title : left.months.sorted().map(year.name).formatted()
        var words = [place]
        if left.useful > 0 { words.append(String(localized: "\(left.useful) receipts and documents are in the tray")) }
        if left.weaker > 0 { words.append(String(localized: "\(left.weaker) photos had no room on these pages and are in the tray")) }
        informs(words.joined(separator: "\n"))
    }
    /// The same only for what came later. The month keeps its pages, so nothing has to be brought back.
    private func addPages(_ month: Int) async throws {
        let sources = try await sources(for: month), new = Set((late[month] ?? []).map(\.id))
        // A copy of a picture on the pages is most often one of the same minutes, from somebody else's camera.
        let here = (year.month(month)?.pages ?? []).flatMap { $0.placed.map(\.photo) }, late = sources.flatMap(\.photos).filter { new.contains($0.id) }
        let near = here.filter { photo in late.contains { abs($0.date.timeIntervalSince(photo.date)) < 180 } }
        let analysed = try await analyse(Set(late + near).sorted { ($0.date, $0.id) < ($1.date, $1.id) }) { done in self.fills[month]?.progress = done * Fill.looking }
        fills[month]?.text = String(localized: "Making…")
        let now = year, quality = analysed.mapValues(\.quality), favourites = favourites, useful = useful(sources, analysed)
        var book = try await aside {
            now.fillMore(month: month, new, from: sources, quality: quality, favourites: favourites, useful: useful) { a, b in
                guard let x = analysed[a.id], let y = analysed[b.id] else { return nil }
                return x.distance(to: y)
            }
        }
        try await arrange(&book, for: month)
        offer(sources, for: month)
        fills[month] = nil
        edit { $0.add(book) }
        note(book)
        says(String(localized: "Pages made: \(year.name(month))"))
    }
    /// What was read for its pages is what there is, or photos that came or went meanwhile would count as new.
    private func offer(_ sources: [Source], for month: Int) {
        var seen: Set<String> = []
        offered[month] = sources.flatMap(\.photos).filter { seen.insert($0.id).inserted }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    private func arrange(_ book: inout MonthBook, for month: Int) async throws {
        let layouter = layouter, favourites = favourites, pages = book.pages.filter(\.needsLayout)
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

    /// Which months have pages to bring back, as far as someone asked: a menu asks after every letter.
    @ObservationIgnored private var previous: [Int: Bool] = [:]
    func hasPrevious(_ month: Int) -> Bool {
        if let known = previous[month] { return known }
        // One that cannot be read says so when it is chosen. Books from before may hold one without pages.
        let has = store.hasPrevious(year: year.year, month: month) && (try? store.previous(year: year.year, month: month))?.pages.isEmpty != true
        previous[month] = has
        return has
    }
    /// The month as it was before its pages were last made. The current pages take the place of those in the file, so the same command brings them back,
    /// also after a restart.
    func bringBackPrevious(_ month: Int) {
        guard !isFilling(month), !year.unreadable.contains(.month(month)) else { return NSSound.beep() }
        do {
            guard let old = try store.previous(year: year.year, month: month), !old.pages.isEmpty else { return }
            if let now = year.month(month), !now.pages.isEmpty {
                keepByItself()
                try store.savePrevious(now)
            }
            edit { $0.put(old) }
            Task { await lookUp() }  // its photos may have moved or changed since
        } catch { problem = String(localized: "The pages from before could not be brought back. Your pages are as they were. (\(error.localizedDescription))") }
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
            // Here, and not at the end: the book may be changed while its files are made.
            let version = unsaved.isEmpty ? (try? store.keepPrinted(book)) : nil
            defer {
                if saved.isEmpty, let version { store.takeBack(version, of: book.year) }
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
                guard await isFolderThere() else { throw LibraryError(errorDescription: awayText) }
                // Pages that are arranged anew now have not been seen by anybody: the message says so, and the next time they are saved.
                if await lookUp() { exporting = nil; return }
                look(at: missed); missed = []
                while isLooking { try await Task.sleep(for: .milliseconds(50)) }  // only at photos this book crops; or its files would be cropped in another way than its pages soon after
                try await arrangeAll()  // an error here names the real reason
                let book = year, isFolder = photoFolder != nil
                written = book
                try await files(book) { [library, patience] photo, pixels in try await Self.load(photo, pixels, of: book, from: library, isFolder: isFolder, patience) }
            } catch {
                if !Task.isCancelled { tell([error.localizedDescription, String(localized: "Nothing was saved. Files from before are unchanged.")].joined(separator: "\n\n")) }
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
