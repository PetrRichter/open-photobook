import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// Two years with one July album each. Listing photos waits until the test lets it go on.
private final class SlowLibrary: PhotoLibrary, @unchecked Sendable {
    var isSlow = false
    private let lock = NSLock()
    private var waiting = 0
    /// Somebody asked for photos and waits for the answer: only now does a change come in between. Counted in turns on the main actor,
    /// not in seconds: with all tests at once whoever is to ask may wait a minute for its turn.
    @MainActor func isAsked() async -> Bool {
        for _ in 0..<2000 { if lock.withLock({ waiting > 0 }) { return true }; try? await Task.sleep(for: .milliseconds(5)) }
        return false
    }
    func authorize() async -> Bool { true }
    func albums() async -> [Album] {
        ["2024", "2025"].map { year in Album(id: year, name: year, children: [Album(id: year + "7", name: "7-July", children: [Album(id: year + "trip", name: "Trip", children: nil)])]) }
    }
    func photos(in album: String?) async -> [Photo] {
        lock.withLock { waiting += 1 }
        while isSlow { try? await Task.sleep(for: .milliseconds(5)) }
        lock.withLock { waiting -= 1 }
        return [Photo(id: album ?? "", width: 4, height: 3, date: .distantPast)]
    }
    func photos(from: Date, to: Date) async -> [Photo] { [] }
    func years() async -> [Int] { [] }
    var loved: Set<String> = []
    func favourites() async -> Set<String> { loved }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

@MainActor @Test func aChangeMadeWhileAnotherYearOpensIsKept() async {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let library = SlowLibrary()
    let model = BookModel(library: library, store: BookStore(folder: folder), layouter: TreeLayouter())
    await model.start()
    let first = model.year.year, other = first == 2025 ? 2024 : 2025
    library.isSlow = true
    let opening = Task { await model.open(other) }
    #expect(await library.isAsked())
    model.edit { $0.cover.title = "Changed meanwhile"; return [] }
    library.isSlow = false
    await opening.value
    #expect(model.year.year == other)
    await model.open(first)
    #expect(model.year.cover.title == "Changed meanwhile")
}

/// Picked in the year menu again, or clicked twice while it is slow, the open year stays as it is.
@MainActor @Test func openingTheOpenYearKeepsItsChanges() async {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let library = SlowLibrary()
    let model = BookModel(library: library, store: BookStore(folder: folder), layouter: TreeLayouter())
    await model.start()
    let first = model.year.year, other = first == 2025 ? 2024 : 2025
    await model.open(other)
    await model.open(first)
    model.edit { $0.cover.title = "New"; return [] }
    await model.open(first)
    #expect(model.year.cover.title == "New" && model.canUndo)

    library.isSlow = true
    let twice = Task { await model.open(other) }
    #expect(await library.isAsked())
    library.isSlow = false
    await model.open(other)
    model.edit { $0.cover.title = "Newer"; return [] }
    await twice.value
    #expect(model.year.cover.title == "Newer")
    // One that is still on its way when the year was opened, changed and closed again.
    library.isSlow = true
    let late = Task { await model.open(first) }
    #expect(await library.isAsked())
    model.edit { $0.cover.title = "Newest"; return [] }
    library.isSlow = false
    await late.value
    await model.open(other)
    #expect(model.year.cover.title == "Newest")
}

/// They are not in the book, so they have to come from the library every time.
@MainActor @Test func favouritesAreReadWhenAYearOpens() async {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let library = SlowLibrary()
    library.loved = ["2025trip"]
    let model = BookModel(library: library, store: BookStore(folder: folder), layouter: TreeLayouter())
    await model.start()
    #expect(model.favourites == ["2025trip"])
    library.loved = ["2024trip"]
    await model.open(model.year.year == 2025 ? 2024 : 2025)
    #expect(model.favourites == ["2024trip"])
}

/// Lets the first page through and holds the others until the test opens it.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var asked = 0, isOpen = false
    func open() { lock.withLock { isOpen = true } }
    func pass() async throws {
        let mine = lock.withLock { asked += 1; return asked }
        while mine > 1, !lock.withLock({ isOpen }) { try await Task.sleep(for: .milliseconds(5)) }
    }
    /// The first page is done and the second one is being worked out. Counted as in `isAsked`.
    @MainActor func isInTheMiddle() async -> Bool {
        for _ in 0..<2000 { if lock.withLock({ asked == 2 }) { return true }; try? await Task.sleep(for: .milliseconds(5)) }
        return false
    }
}

/// Photos side by side, all as high as each other, after a while.
private struct SlowRow: PageLayouter {
    var gate: Gate?
    func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot] {
        try await gate?.pass()
        let high = 20.0
        return aspects.indices.map { Slot(x: aspects[..<$0].reduce(0, +) * high, y: 0, width: aspects[$0] * high, height: high) }
    }
}

@MainActor @Test func savingForPrintingWaitsForChangesMadeMeanwhile() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let gate = Gate(), model = BookModel(library: SlowLibrary(), store: BookStore(folder: folder), layouter: SlowRow(gate: gate))
    await model.start()
    var book = MonthBook(year: model.year.year, month: 7)
    func photo(_ id: Int) -> Photo { Photo(id: "\(id)", width: 4, height: 3, date: .distantPast) }
    book.pages = (0..<3).map { Page(photos: [photo($0 * 2), photo($0 * 2 + 1)]) }
    model.edit { $0.put(book); return [] }
    let all = Task { try await model.arrangeAll() }
    #expect(await gate.isInTheMiddle())
    #expect(model.year.pages.first?.needsLayout == false && model.year.pages.contains(where: \.needsLayout))
    model.edit { $0.edit(monthOf: book.pages[0].id) { $0.remove("0") }; return [] }
    gate.open()
    try await all.value
    #expect(!model.year.pages.contains(where: \.needsLayout) && model.year.pages[0].placed.count == 1)
}

@MainActor @Test func whatAnotherYearCouldNotSaveIsSavedLater() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = BookStore(folder: folder), model = BookModel(library: SlowLibrary(), store: store, layouter: SlowRow())
    await model.start()
    let first = model.year.year, other = first == 2025 ? 2024 : 2025
    try Data().write(to: folder)  // a file where the folder should be
    model.edit { $0.cover.title = "Not saved yet"; return [] }
    #expect(model.problem != nil)
    await model.open(other)
    try FileManager.default.removeItem(at: folder)
    model.edit { $0.cover.title = "Works again"; return [] }
    #expect(try store.cover(year: first)?.title == "Not saved yet" && store.cover(year: other)?.title == "Works again")
}
