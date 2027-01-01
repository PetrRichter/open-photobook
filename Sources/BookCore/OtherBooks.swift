import Foundation

/// A year or a book in the folder of another copy of the app.
public struct OtherBook: Hashable, Sendable {
    /// Compared with the one of the same number here. A book keeps its number for life, so the same number is the same book.
    public enum State: Sendable { case new, same, differs }
    public let number: Int, name: String, state: State
    /// How far a book is: both sides are known when they differ, so that someone can tell which one is newer.
    public struct Glimpse: Hashable, Sendable { public let pages: Int, changed: Date }
    public let here: Glimpse?, there: Glimpse?
    let folder: URL
}

extension BookStore {
    /// What another copy of the app has saved in this folder, or in the folder "PhotoBook" in it. Newest year first, then books by name.
    /// It may also be the folder of one book, as it lies in the Trash. Books that cannot be read are only named.
    public func look(in other: URL) -> (books: [OtherBook], unreadable: [String]) {
        if let m = other.lastPathComponent.wholeMatch(of: #/Book (\d{5})/#), let number = Int(m.1), OwnBook.numbers.contains(number) {
            // In its sandbox the app may read the chosen folder, but not list the one around it.
            let there = BookStore(folder: other.deletingLastPathComponent())
            if let book = there.ownBook(number) { return ([found(number, book.name, there)], []) }
            return ([], there.isBare(number) ? [] : [there.called(number)])
        }
        var unreadable: [String] = []
        for folder in [other, other.appending(path: "PhotoBook")] {
            let there = BookStore(folder: folder), years = Set(there.saved().map(\.year) + there.covers()).filter(there.hasYear).sorted(by: >), own = there.ownBooks()
            let books = years.map { ($0, String($0)) } + own.books.map { ($0.number, $0.name) }
            unreadable += own.unreadable
            if !books.isEmpty { return (books.map { found($0.0, $0.1, there) }, unreadable) }
        }
        return ([], unreadable)
    }
    public func books(in other: URL) -> [OtherBook] { look(in: other).books }

    private func found(_ number: Int, _ name: String, _ there: BookStore) -> OtherBook {
        let state = state(number, there), differs = state == .differs
        return OtherBook(number: number, name: name, state: state, here: differs ? glimpse(number) : nil, there: differs ? there.glimpse(number) : nil, folder: there.folder)
    }
    private func glimpse(_ number: Int) -> OtherBook.Glimpse {
        let dates = files(of: number).compactMap { try? FileManager.default.attributesOfItem(atPath: home(number).appending(path: $0).path)[.modificationDate] as? Date }
        return OtherBook.Glimpse(pages: whole(number).pages.count, changed: dates.max() ?? .distantPast)
    }
    private func whole(_ number: Int) -> YearBook { load(year: number, own: OwnBook.numbers.contains(number) ? ownBook(number) : nil) }

    /// Copies a book here, with its versions. One that was here with this number is kept as a version, and its files go to the Trash; when anything
    /// fails, everything here is as before. The versions kept here stay: a book with the same number is the same book. False when not all versions came along.
    @discardableResult
    public func bring(_ book: OtherBook) throws -> Bool {
        let there = BookStore(folder: book.folder)
        let kept = book.state == .differs ? try keep(whole(book.number), name: String(localized: "Before bringing in")) : nil
        do { try replace(book.number, named: book.name, from: there, away: discard) } catch {
            if let kept { takeBack(kept, of: book.number) }
            throw error
        }
        return bringVersions(of: book.number, from: there)
    }

    /// Copies the files of a book from there, and gives a folder with those that were here to `away`. When anything fails, everything here is as before.
    func replace(_ number: Int, named title: String, from there: BookStore, away: (URL) throws -> Void) throws {
        let files = FileManager.default, names = there.files(of: number), old = self.files(of: number)
        let home = home(number)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // The whole copy lies ready before anything here is touched.
        let new = folder.appending(path: ".new \(UUID().uuidString)"), replaced = folder.appending(path: "\(title.replacing("/", with: "-")) replaced \(UUID().uuidString.prefix(4))")
        // It is a store like any other, so that the book can be brought in from the Trash again.
        let gone = BookStore(folder: replaced).home(number)
        defer { try? files.removeItem(at: new) }
        try files.createDirectory(at: new, withIntermediateDirectories: false)
        for name in names { try files.copyItem(at: there.home(number).appending(path: name), to: new.appending(path: name)) }
        try files.createDirectory(at: home, withIntermediateDirectories: true)
        if !old.isEmpty { try files.createDirectory(at: gone, withIntermediateDirectories: true) }
        do {
            for name in old { try files.moveItem(at: home.appending(path: name), to: gone.appending(path: name)) }
            for name in names { try files.moveItem(at: new.appending(path: name), to: home.appending(path: name)) }
            if !old.isEmpty { try away(replaced) }
        } catch {
            for name in names where !old.contains(name) || files.fileExists(atPath: gone.appending(path: name).path) { try? files.removeItem(at: home.appending(path: name)) }
            for name in old { try? files.moveItem(at: gone.appending(path: name), to: home.appending(path: name)) }
            // Only when it is empty: never a file that could not go back.
            if self.files(of: number) == old { try? files.removeItem(at: replaced) }
            throw error
        }
    }

    private func state(_ number: Int, _ there: BookStore) -> OtherBook.State {
        if hasSame(number, as: there) { return .same }
        return files(of: number).isEmpty || !OwnBook.numbers.contains(number) && !hasYear(number) ? .new : .differs
    }
    /// A year whose months were all undone away has files, but nothing in them.
    private func hasYear(_ year: Int) -> Bool {
        if files(of: year).contains(where: { $0.hasSuffix(" cover.json") }) { return true }
        let book = load(year: year)
        return !book.months.isEmpty || !book.unreadable.isEmpty
    }
    /// The same book, however its files were written: the order of the names in a file changes from save to save, and a month that was undone away
    /// is saved empty. `leavingOutPrevious`: also without the pages from before the last fill.
    func hasSame(_ number: Int, as there: BookStore, leavingOutPrevious: Bool = false) -> Bool {
        func full(_ store: BookStore) -> [String] {
            store.files(of: number).filter { name in
                if name.hasSuffix(" before last fill.json") { return !leavingOutPrevious }
                guard let m = name.wholeMatch(of: #/\d+-(\d{2})\.json/#), let month = Int(m.1), let book = try? store.load(year: number, month: month) else { return true }
                return !book.isEmpty
            }
        }
        let names = full(self)
        return names == full(there) && names.allSatisfy { name in
            guard let a = try? Data(contentsOf: home(number).appending(path: name)), let b = try? Data(contentsOf: there.home(number).appending(path: name)) else { return false }
            if a == b { return true }
            guard let x = try? JSONSerialization.jsonObject(with: a) as? NSObject, let y = try? JSONSerialization.jsonObject(with: b) as? NSObject else { return false }
            return x.isEqual(y)
        }
    }
    /// The years with a cover of their own, also without pages.
    public func covers() -> [Int] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap { $0.wholeMatch(of: #/(\d{4}) cover\.json/#).flatMap { Int($0.1) } }
    }
    /// The names of all files of a year or a book, and of nothing else that lies there.
    func files(of number: Int) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: home(number).path)) ?? []
        return names.filter { name in
            if name == "book.json" { return OwnBook.numbers.contains(number) }
            return name.wholeMatch(of: #/(\d{4,5})(-\d{2}( before last fill)?| cover)\.json/#).map { Int($0.1) == number } ?? false
        }.sorted()
    }
}
