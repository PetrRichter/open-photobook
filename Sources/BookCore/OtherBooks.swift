import Foundation

/// A year or a book in the folder of another copy of the app.
public struct OtherBook: Hashable, Sendable {
    /// Compared with the one of the same number here. A book keeps its number for life, so the same number is the same book.
    public enum State: Sendable { case new, same, differs }
    public let number: Int, name: String, state: State
    let folder: URL
}

extension BookStore {
    /// What another copy of the app has saved in this folder, or in the folder "PhotoBook" in it. Newest year first, then books by name.
    public func books(in other: URL) -> [OtherBook] {
        for folder in [other, other.appending(path: "PhotoBook")] {
            let there = BookStore(folder: folder), years = Set(there.saved().map(\.year) + there.covers()).filter(there.hasYear).sorted(by: >)
            let found = years.map { ($0, String($0)) } + there.ownBooks().books.map { ($0.number, $0.name) }
            if !found.isEmpty { return found.map { OtherBook(number: $0.0, name: $0.1, state: state($0.0, there), folder: folder) } }
        }
        return []
    }

    /// Copies a book here. One that was here with this number goes to the Trash; when anything fails, everything here is as before.
    /// The versions kept here stay: a book with the same number is the same book.
    public func bring(_ book: OtherBook) throws { try replace(book.number, named: book.name, from: BookStore(folder: book.folder), away: discard) }

    /// Copies the files of a book from there, and gives a folder with those that were here to `away`. When anything fails, everything here is as before.
    func replace(_ number: Int, named title: String, from there: BookStore, away: (URL) throws -> Void) throws {
        let files = FileManager.default, names = there.files(of: number), old = self.files(of: number)
        let home = home(number)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // The whole copy lies ready before anything here is touched.
        let new = folder.appending(path: ".new \(UUID().uuidString)"), replaced = folder.appending(path: "\(title.replacing("/", with: "-")) replaced \(UUID().uuidString.prefix(4))")
        defer { try? files.removeItem(at: new) }
        try files.createDirectory(at: new, withIntermediateDirectories: false)
        for name in names { try files.copyItem(at: there.home(number).appending(path: name), to: new.appending(path: name)) }
        try files.createDirectory(at: home, withIntermediateDirectories: true)
        if !old.isEmpty { try files.createDirectory(at: replaced, withIntermediateDirectories: false) }
        do {
            for name in old { try files.moveItem(at: home.appending(path: name), to: replaced.appending(path: name)) }
            for name in names { try files.moveItem(at: new.appending(path: name), to: home.appending(path: name)) }
            if !old.isEmpty { try away(replaced) }
        } catch {
            for name in names where !old.contains(name) || files.fileExists(atPath: replaced.appending(path: name).path) { try? files.removeItem(at: home.appending(path: name)) }
            for name in old { try? files.moveItem(at: replaced.appending(path: name), to: home.appending(path: name)) }
            // Only when it is empty: never a file that could not go back.
            if self.files(of: number) == old { try? files.removeItem(at: replaced) }
            throw error
        }
    }

    private func state(_ number: Int, _ there: BookStore) -> OtherBook.State {
        let mine = files(of: number), theirs = there.files(of: number)
        if mine == theirs, mine.allSatisfy({ FileManager.default.contentsEqual(atPath: home(number).appending(path: $0).path, andPath: there.home(number).appending(path: $0).path) }) { return .same }
        return mine.isEmpty || !OwnBook.numbers.contains(number) && !hasYear(number) ? .new : .differs
    }
    /// A year whose months were all undone away has files, but nothing in them.
    private func hasYear(_ year: Int) -> Bool {
        if files(of: year).contains(where: { $0.hasSuffix(" cover.json") }) { return true }
        let book = load(year: year)
        return !book.months.isEmpty || !book.unreadable.isEmpty
    }
    private func covers() -> [Int] {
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
