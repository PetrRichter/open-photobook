import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// 2024 without month folders: 60 photos in July, 24 of them in the album "Rome", 20 in May, and an album of the whole year.
private final class PlainYear: PhotoLibrary, @unchecked Sendable {
    static func photo(_ id: String, _ month: Int, _ day: Int, _ minute: Int) -> Photo {
        Photo(id: id, width: 4000, height: 3000, date: bookCalendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: 9, minute: minute))!)
    }
    // Each in a line of its own: with several closures in one, the compiler took the first for all.
    let rome = (0..<24).map { photo("r\($0)", 7, 3 + $0 / 6, $0 * 20) }
    let days = (0..<36).map { photo("d\($0)", 7, 1 + $0 * 5 / 6, $0) }
    let may = (0..<20).map { photo("m\($0)", 5, 1 + $0, 0) }
    var hasAlbums = true, loved: Set<String> = [], read = 0
    private var all: [Photo] { rome + days + may }
    func authorize() async -> Bool { true }
    func albums() async -> [Album] { hasAlbums ? [Album(id: "loved", name: "Favourites", children: nil), Album(id: "rome", name: "Rome", children: nil), Album(id: "all", name: "Best of 2024", children: nil)] : [] }
    func photos(in album: String?) async -> [Photo] {
        if album == "rome" { read += 1 }
        return switch album { case "rome": rome; case "loved": all.filter { loved.contains($0.id) }; default: all }
    }
    func photos(from: Date, to: Date) async -> [Photo] { all.filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] { [2024] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { loved }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

/// Photos side by side, all as high as each other.
private struct Line: PageLayouter {
    func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot] {
        let high = 10.0
        return aspects.indices.map { Slot(x: aspects[..<$0].reduce(0, +) * high, y: 0, width: aspects[$0] * high, height: high) }
    }
}

@MainActor @Suite(.serialized, .timeLimit(.minutes(5))) struct LengthsInTheApp {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), library = PlainYear()
    private var store: BookStore { BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) } }
    private func start() async -> BookModel {
        let model = BookModel(library: library, store: store, layouter: Line())
        await model.start()
        return model
    }
    private func clean() { try? FileManager.default.removeItem(at: folder) }
    private func rest(_ model: BookModel) async -> Bool {
        for _ in 0..<4000 { if model.fills.isEmpty && !model.isArranging { return true }; try? await Task.sleep(for: .milliseconds(5)) }
        return false
    }
    private func titles(_ model: BookModel, _ month: Int) -> [String] { model.year.month(month)?.pages.map(\.title).filter { !$0.isEmpty } ?? [] }

    @Test func aYearByDateKnowsTheTripsAmongTheAlbums() async {
        defer { clean() }
        library.loved = Set(library.days.prefix(6).map(\.id))
        let model = await start()
        #expect(model.loose[7]?.count == 60)
        model.fill(7); model.fill(5)
        #expect(await rest(model))
        #expect(titles(model, 7) == ["July 2024", "Rome · 3–6 July", "1–30 July"], "neither the few favourites nor an album of the whole year is a trip")
        #expect(titles(model, 5) == ["May 2024"])
        #expect(library.read == 1, "all albums are read once, not for every month")
        #expect(model.late.isEmpty)
    }

    @Test func pagesThatAreThereDoNotMove() async {
        defer { clean() }
        library.hasAlbums = false
        let first = await start()
        first.fill(7)
        #expect(await rest(first))
        #expect(titles(first, 7) == ["July 2024"])
        library.hasAlbums = true
        let model = await start()
        #expect(model.year == first.year && model.late.isEmpty && !model.canUndo)
        _ = await model.refresh()
        #expect(model.year == first.year)
        model.fill(7)
        #expect(await rest(model))
        #expect(titles(model, 7).contains("Rome · 3–6 July"), "only pages that are made from now on")
        model.undo()
        #expect(model.year == first.year)
    }

    @Test func receiptsStayInTheTrayAndItIsSaid() async throws {
        defer { clean() }
        let model = await start(), papers: Set = ["d3", "d10", "r5", "m4"]
        library.loved = ["d10"]
        model.isUseful = { id, _ in papers.contains(id) }
        var words: [String] = []
        model.informs = { words.append($0) }
        model.fill(7); model.fill(5)
        #expect(await rest(model))
        #expect(model.loose[7]?.map(\.id) == ["d3"] && model.loose[5]?.map(\.id) == ["m4"], "a favourite and a photo of the trip are on their pages")
        #expect(model.year.month(7)?.leftOut?.useful == ["d3"])
        #expect(words.count == 1 && words[0].hasPrefix("May and July\n2 "), "\(words)")
        let again = store.load(year: 2024)
        #expect(again.month(7)?.leftOut?.useful == ["d3"])
        words = []
        model.isUseful = { _, _ in false }
        model.fill(7)
        #expect(await rest(model))
        #expect(model.loose[7]?.map(\.id) == ["d3"], "what is in the tray stays there")
    }

    @Test func aMonthRemembersItsNumberOfPages() async {
        defer { clean() }
        library.hasAlbums = false
        let model = await start()
        var words: [String] = []
        model.informs = { words.append($0) }
        model.fill(7)
        #expect(await rest(model))
        let usual = model.year
        #expect(usual.month(7)?.length == nil && words.isEmpty)
        model.fill(7, length: 4)
        #expect(await rest(model))
        #expect(model.year.month(7)?.pages.count == 4 && model.year.month(7)?.length == 4 && (12...24).contains(model.loose[7]?.count ?? 0))
        #expect(words.count == 1, "it says where the others are")
        // How many will wait is said beside what waits already.
        let tray = model.loose[7]?.count ?? 0, page = model.year.month(7)!.pages[1]
        #expect(model.waiting(tray + 5, of: [7]) == (5, true))
        #expect(model.waiting(tray, of: [7]) == (tray, false), "those that had no room are offered again")
        #expect(model.waiting(5, of: [5]) == (5, false), "May has no pages and no tray")
        model.drop(page.placed[0].photo, on: .loose(7))
        #expect(model.waiting(tray + 5, of: [5, 7]) == (5, true), "what a hand took off stays there")
        model.undo()
        model.fill(7)
        #expect(await rest(model))
        #expect(model.year.month(7)?.pages.count == 4, "the same number the next time")
        model.fill(7, length: 24)
        #expect(await rest(model))
        #expect(model.year.month(7)?.pages.count == 24 && model.loose[7] == nil)
        model.fill(7, length: nil)
        #expect(await rest(model))
        #expect(model.year.month(7)?.pages.map { $0.placed.map(\.id) } == usual.month(7)?.pages.map { $0.placed.map(\.id) } && model.year.month(7)?.length == nil)
    }

    @Test func theWholeBookIsMadeInOneStep() async {
        defer { clean() }
        let model = await start()
        model.fill(7)
        #expect(await rest(model))
        let before = model.year
        model.fillAll(length: 40)
        #expect(model.isFilling(5) && model.isFilling(7) && model.year == before)
        model.cancelFill(5)
        #expect(model.fills.isEmpty, "a book without one of its months would not be as long as it should")
        #expect(await rest(model))
        #expect(model.year == before)

        model.fillAll(length: 40)
        #expect(await rest(model))
        #expect(model.year.pages.count == 40 && model.year.cover.length == 40 && model.loose.isEmpty && model.hasPrevious(7))
        #expect(model.year.pages.flatMap(\.placed).count == 80)
        model.undo()
        #expect(model.year == before && model.year.cover.length == nil, "one step")
        model.redo()
        #expect(model.year.pages.count == 40)
        #expect(store.load(year: 2024) == model.year)

        // A month that is made again keeps its share.
        let share = model.year.month(5)?.pages.count
        model.fill(5)
        #expect(await rest(model))
        #expect(model.year.month(5)?.pages.count == share && model.year.month(5)?.length == nil)
    }

    @Test func aNewBookKnowsHowLongItShallBe() async throws {
        defer { clean() }
        let model = await start()
        let number = try #require(model.make("Rome", [OwnBook.Chapter(name: "Rome", album: "rome")], length: 16))
        await model.open(number)
        #expect(model.year.cover.length == 16)
        model.fillEmpty()
        #expect(await rest(model))
        #expect(model.year.pages.count == 16 && model.year.cover.front != nil)
    }

    @Test func whatIsSaidBeforehand() async {
        defer { clean() }
        library.hasAlbums = false
        let model = await start(), all = await model.listed(model.fillable)
        #expect(Set(all.keys) == [5, 7])
        let long = await model.likely(all, length: 40, isWhole: true), short = await model.likely(all, length: 4, isWhole: true), july = await model.likely([7: all[7]!], length: 10, isWhole: false)
        #expect(long == Likely(pages: 40, left: 0) && short.pages == 4 && short.left > 15 && july == Likely(pages: 10, left: 0))
    }
}
