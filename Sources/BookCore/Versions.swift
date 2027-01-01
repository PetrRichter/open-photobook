import Foundation

/// A whole book as it was at one moment.
public struct BookVersion: Codable, Hashable, Identifiable, Sendable {
    /// The name of its folder; it never changes.
    public internal(set) var id = ""
    public let date: Date
    /// nil until someone gives it one.
    public internal(set) var name: String?
    /// Kept by the app itself. These are thinned out when they are old; one with a name never is.
    public internal(set) var isAutomatic: Bool
    public let pages: Int
    private enum CodingKeys: CodingKey { case date, name, isAutomatic, pages }

    init(date: Date, name: String? = nil, isAutomatic: Bool = false, pages: Int = 0) { self.date = date; self.name = name; self.isAutomatic = isAutomatic; self.pages = pages }

    /// The automatic ones that can go: all of the last 7 days stay, then the last of each day, and of those older than 30 days the last of each week.
    static func surplus(of versions: [BookVersion], at now: Date, calendar: Calendar = .current) -> [BookVersion] {
        func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now) ?? .distantPast }
        let week = ago(7), month = ago(30)
        var spans: Set<DateInterval> = [], surplus: [BookVersion] = []
        for version in versions.sorted(by: { $0.date > $1.date }) where version.isAutomatic && version.date < week {
            let span = calendar.dateInterval(of: version.date < month ? .weekOfYear : .day, for: version.date) ?? DateInterval(start: version.date, duration: 0)
            if !spans.insert(span).inserted { surplus.append(version) }
        }
        return surplus
    }
}

/// Versions lie in the book's home: `Book 12345/Versions/<date>`, and for a year, which shares its home with the others, `Versions/2025/<date>`.
/// Such a folder is a store of its own with one book in it, beside `version.json`.
extension BookStore {
    private func versionsFolder(_ number: Int) -> URL {
        let all = home(number).appending(path: "Versions")
        return OwnBook.numbers.contains(number) ? all : all.appending(path: String(number))
    }
    private func place(of version: BookVersion, _ number: Int) -> URL { versionsFolder(number).appending(path: version.id) }
    private func write(_ version: BookVersion, in place: URL) throws { try JSONEncoder().encode(version).write(to: place.appending(path: "version.json"), options: .atomic) }

    /// The books in its versions, newest first.
    func versionStores(of number: Int) -> [BookStore] { versions(of: number).map { BookStore(folder: place(of: $0, number)) } }
    /// For a version kept before something that did not happen after all.
    public func takeBack(_ version: BookVersion, of number: Int) { try? FileManager.default.removeItem(at: place(of: version, number)) }

    /// Copies those that are not here yet. False when one could not be copied.
    func bringVersions(of number: Int, from there: BookStore) -> Bool {
        let files = FileManager.default
        var isWhole = true
        for version in there.versions(of: number) {
            let to = place(of: version, number)
            if files.fileExists(atPath: to.path) { continue }
            let new = versionsFolder(number).appending(path: ".new \(UUID().uuidString)")
            defer { try? files.removeItem(at: new) }
            do {
                try files.createDirectory(at: versionsFolder(number), withIntermediateDirectories: true)
                try files.copyItem(at: there.place(of: version, number), to: new)
                try files.moveItem(at: new, to: to)
            } catch { isWhole = false }
        }
        return isWhole
    }

    /// Newest first. A folder that cannot be read is left out and stays as it is.
    public func versions(of number: Int) -> [BookVersion] {
        let home = versionsFolder(number), names = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
        return names.filter { !$0.hasPrefix(".") }.compactMap { name -> BookVersion? in
            guard let data = try? Data(contentsOf: home.appending(path: name).appending(path: "version.json")), var version = try? JSONDecoder().decode(BookVersion.self, from: data) else { return nil }
            version.id = name
            return version
        }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    /// Copies the files of this book, which has to be saved. nil when it has none yet.
    @discardableResult
    public func keep(_ book: YearBook, name: String? = nil, isAutomatic: Bool = false, at date: Date = .now) throws -> BookVersion? {
        let number = book.year, names = self.files(of: number), files = FileManager.default
        if names.isEmpty { return nil }
        // It lies ready as a whole before it counts as a version.
        let new = versionsFolder(number).appending(path: ".new \(UUID().uuidString)"), copy = BookStore(folder: new).home(number)
        defer { try? files.removeItem(at: new) }
        try files.createDirectory(at: copy, withIntermediateDirectories: true)
        for file in names { try files.copyItem(at: home(number).appending(path: file), to: copy.appending(path: file)) }
        var version = BookVersion(date: date, name: name, isAutomatic: isAutomatic, pages: book.pages.count)
        try write(version, in: new)
        let stamp = date.ISO8601Format().replacing(":", with: ".")
        var count = 1
        repeat { version.id = count == 1 ? stamp : "\(stamp) \(count)"; count += 1 } while files.fileExists(atPath: place(of: version, number).path)
        try files.moveItem(at: new, to: place(of: version, number))
        return version
    }

    /// Before something sweeping: keeps the book unless its newest version is just the same, and thins out the old ones.
    public func keepByItself(_ book: YearBook, at now: Date = .now) throws {
        if let last = versionStores(of: book.year).first, hasSame(book.year, as: last, leavingOutPrevious: true) { return }
        try keep(book, isAutomatic: true, at: now)
        for old in BookVersion.surplus(of: versions(of: book.year), at: now) { try FileManager.default.removeItem(at: place(of: old, book.year)) }
    }

    /// By hand. Command-S is pressed out of habit too, so while the newest version is one that stays and still the same there is no second one.
    public func keepByHand(_ book: YearBook) throws {
        if let last = versions(of: book.year).first, !last.isAutomatic, hasSame(book.year, as: BookStore(folder: place(of: last, book.year)), leavingOutPrevious: true) { return }
        try keep(book)
    }

    /// What is being printed, to find it again when it is ordered once more. nil when the last one printed is just the same.
    public func keepPrinted(_ book: YearBook) throws -> BookVersion? {
        let name = String(localized: "Saved for printing")
        if let last = versions(of: book.year).first(where: { $0.name == name }), hasSame(book.year, as: BookStore(folder: place(of: last, book.year)), leavingOutPrevious: true) { return nil }
        return try keep(book, name: name)
    }

    /// Puts the files of the version in the place of the book's, which are kept as a version first. When anything fails, the book is as before.
    public func goBack(to version: BookVersion, of book: YearBook) throws {
        let number = book.year, there = BookStore(folder: place(of: version, number))
        guard !there.files(of: number).isEmpty, !OwnBook.numbers.contains(number) || there.ownBooks().books.contains(where: { $0.number == number }) else {
            throw LayoutError(String(localized: "This version cannot be read."))
        }
        try keep(book, name: String(localized: "Before going back"))
        try replace(number, named: book.title, from: there) { _ = try? FileManager.default.removeItem(at: $0) }
    }

    /// One with a name is not thinned out.
    public func rename(_ version: BookVersion, of number: Int, to name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return }
        var new = version
        new.name = name; new.isAutomatic = false
        try write(new, in: place(of: version, number))
    }
    /// Moves a version to the Trash.
    public func delete(_ version: BookVersion, of number: Int) throws { try discard(place(of: version, number)) }
}
