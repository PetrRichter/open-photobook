import Foundation

/// One small file per month, e.g. 2025-07.json. Each `OwnBook` has the same files in a folder of its own, and one with its name and chapters.
public struct BookStore: Sendable {
    public let folder: URL
    /// Puts a deleted book into the Trash.
    let discard: @Sendable (URL) throws -> Void
    public init(folder: URL, discard: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        self.folder = folder; self.discard = discard
    }

    /// Goes up when a file says something that this app would drop without a word at the next save. The later app then writes `"format": 2` into such a
    /// file, and this one leaves it alone, like any other file it cannot read. No number is 1, so files stay as they always were.
    static let format = 1
    private struct Stamp: Decodable { let format: Int? }
    static func read<Part: Decodable>(_ type: Part.Type, at url: URL) throws -> Part {
        let data = try Data(contentsOf: url), decoder = JSONDecoder()
        if let format = try decoder.decode(Stamp.self, from: data).format, format > Self.format { throw NewerFormat() }
        return try decoder.decode(type, from: data)
    }
    private struct NewerFormat: Error {}

    /// The folder is there, but macOS does not let the app look into it: that must not look like no books.
    public var isLocked: Bool {
        FileManager.default.fileExists(atPath: folder.path) && (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) == nil
    }

    func home(_ year: Int) -> URL { OwnBook.numbers.contains(year) ? folder.appending(path: "Book \(year)") : folder }
    private func file(_ year: Int, _ month: Int) -> URL { home(year).appending(path: String(format: "%04d-%02d.json", year, month)) }

    public func save(_ book: MonthBook) throws {
        try FileManager.default.createDirectory(at: home(book.year), withIntermediateDirectories: true)
        try JSONEncoder().encode(book).write(to: file(book.year, book.month), options: .atomic)
    }

    /// nil when the month was never saved; throws when the file exists but cannot be read.
    public func load(year: Int, month: Int) throws -> MonthBook? {
        let url = file(year, month)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Self.read(MonthBook.self, at: url)
    }

    // The version a new fill replaced, kept so work done by hand is never lost.
    private func previousFile(_ year: Int, _ month: Int) -> URL { home(year).appending(path: String(format: "%04d-%02d before last fill.json", year, month)) }

    public func savePrevious(_ book: MonthBook) throws {
        try FileManager.default.createDirectory(at: home(book.year), withIntermediateDirectories: true)
        try JSONEncoder().encode(book).write(to: previousFile(book.year, book.month), options: .atomic)
    }

    public func previous(year: Int, month: Int) throws -> MonthBook? {
        let url = previousFile(year, month)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Self.read(MonthBook.self, at: url)
    }

    /// Only looks whether there is a file.
    public func hasPrevious(year: Int, month: Int) -> Bool { FileManager.default.fileExists(atPath: previousFile(year, month).path) }

    private func coverFile(_ year: Int) -> URL { home(year).appending(path: String(format: "%04d cover.json", year)) }

    public func save(_ cover: Cover) throws {
        try FileManager.default.createDirectory(at: home(cover.year), withIntermediateDirectories: true)
        try JSONEncoder().encode(cover).write(to: coverFile(cover.year), options: .atomic)
    }

    /// nil when the cover was never changed; throws when the file exists but cannot be read.
    public func cover(year: Int) throws -> Cover? {
        let url = coverFile(year)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Self.read(Cover.self, at: url)
    }

    // MARK: Books of their own

    private func nameFile(_ number: Int) -> URL { home(number).appending(path: "book.json") }

    public func save(_ book: OwnBook) throws {
        try FileManager.default.createDirectory(at: home(book.number), withIntermediateDirectories: true)
        // One that is damaged is not overwritten: `ownBook` found the name in a version.
        let file = nameFile(book.number)
        if FileManager.default.fileExists(atPath: file.path), (try? Self.read(OwnBook.self, at: file)) == nil {
            try FileManager.default.moveItem(at: file, to: home(book.number).appending(path: "book damaged \(UUID().uuidString.prefix(4)).json"))
        }
        try JSONEncoder().encode(book).write(to: nameFile(book.number), options: .atomic)
    }

    /// By name. The folders of books that cannot be read are named too; they stay as they are.
    public func ownBooks() -> (books: [OwnBook], unreadable: [String]) {
        var books: [OwnBook] = [], unreadable: [String] = []
        for name in ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() {
            guard let m = name.wholeMatch(of: #/Book (\d{5})/#), let number = Int(m.1), OwnBook.numbers.contains(number) else { continue }
            if let book = ownBook(number) { books.append(book) } else if !isBare(number) { unreadable.append(called(number)) }
        }
        return (books.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, unreadable)
    }

    /// When only its name and chapters are damaged, they come from its newest version. nil when there is no such book, or no way to read it.
    func ownBook(_ number: Int) -> OwnBook? {
        var problem: Error?
        do { let book = try Self.read(OwnBook.self, at: nameFile(number)); return book.number == number ? book : nil } catch { problem = error }
        if problem is NewerFormat { return nil }
        return versionStores(of: number).lazy.compactMap { try? Self.read(OwnBook.self, at: $0.nameFile(number)) }.first { $0.number == number }
    }
    /// A folder in which nothing was ever saved: the disk was full when the book was made.
    func isBare(_ number: Int) -> Bool {
        let files = FileManager.default
        return (try? files.contentsOfDirectory(atPath: home(number).path)) != nil && self.files(of: number).isEmpty && !files.fileExists(atPath: home(number).appending(path: "Versions").path)
    }
    /// What someone may know of a book that cannot be read: the title on its cover, and its folder.
    func called(_ number: Int) -> String {
        let folder = "Book \(number)"
        guard let title = (try? cover(year: number))?.title, !title.isEmpty else { return folder }
        return "\(title) (\(folder))"
    }

    /// By chance, so that a book brought back from the Trash hardly ever finds its place taken.
    public func freeNumber() -> Int {
        while true { let number = Int.random(in: OwnBook.numbers); if !FileManager.default.fileExists(atPath: home(number).path) { return number } }
    }

    /// Moves a book to the Trash. Returns a copy for `bringBack`: macOS may not let an app take things out of the Trash.
    public func delete(_ number: Int) throws -> URL {
        let copy = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.copyItem(at: home(number), to: copy)
        try discard(home(number))
        return copy
    }
    public func bringBack(_ number: Int, from copy: URL) throws {
        if FileManager.default.fileExists(atPath: home(number).path) { return }  // it was taken out of the Trash meanwhile
        try FileManager.default.moveItem(at: copy, to: home(number))
    }

    // MARK: Whole years

    /// Everything saved for a year, or for a book of its own. A file that cannot be read is named in `unreadable` and stays as it is.
    public func load(year: Int, own: OwnBook? = nil) -> YearBook {
        var months: [MonthBook] = [], unreadable: Set<YearPart> = [], saved: Cover?
        for month in YearBook.numbers(of: own) {
            do { if let book = try load(year: year, month: month), !book.isEmpty { months.append(book) } }
            catch { unreadable.insert(.month(month)) }
        }
        do { saved = try cover(year: year) } catch { unreadable.insert(.cover) }
        var book = YearBook(cover: saved ?? Cover(year: year, name: own?.name, months: months), months: months, unreadable: unreadable, own: own)
        book.fit()  // when the last change of its shape was not saved to all files
        return book
    }

    /// Saves these parts and takes the saved ones out of `parts`; what could not be saved stays in it for the next time.
    public func save(_ year: YearBook, _ parts: inout Set<YearPart>) throws {
        var problem: Error?
        for part in parts {
            do {
                if year.unreadable.contains(part) { throw LayoutError(String(localized: "The file on disk cannot be read, so it was not replaced.")) }
                switch part {
                case .cover: try save(year.cover)
                case .name: if let own = year.own { try save(own) }
                // A month that was undone away is saved empty, no file is ever deleted.
                case .month(let month): try save(year.month(month) ?? MonthBook(year: year.year, month: month))
                }
                parts.remove(part)
            } catch { problem = error }
        }
        if let problem { throw problem }
    }

    /// A year whose pages were all undone away has files, but nothing in them. A month that cannot be read counts.
    public func hasPages(_ year: Int) -> Bool {
        saved().contains { file in
            if file.year != year { return false }
            do { return try load(year: year, month: file.month)?.pages.isEmpty == false } catch { return true }
        }
    }

    public func saved() -> [(year: Int, month: Int)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.sorted().compactMap { name in
            guard let m = name.wholeMatch(of: #/(\d{4})-(\d{2})\.json/#), let y = Int(m.1), let mo = Int(m.2) else { return nil }
            return (y, mo)
        }
    }
}
