import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// 2025 with a folder for July and one that is no month, and some albums. What is in them changes as the test says.
private final class YearLibrary: PhotoLibrary, @unchecked Sendable {
    static func photo(_ id: String, _ month: Int, _ day: Int, _ hour: Int = 12) -> Photo {
        Photo(id: id, width: 4000, height: 3000, date: Calendar(identifier: .gregorian).date(from: DateComponents(year: 2025, month: month, day: day, hour: hour))!)
    }
    var albumPhotos: [String: [Photo]] = [
        "lake": (1...5).map { photo("lake\($0)", 7, $0) }, "hike": (1...3).map { photo("hike\($0)", 3, $0) },
        "family": (1...8).map { photo("f\($0)", 5, $0) }, "rome": (3...5).map { photo("f\($0)", 5, $0) }, "twin": (3...5).map { photo("f\($0)", 5, $0) },
    ]
    /// In no album.
    var others = [photo("may1", 5, 20), photo("may2", 5, 21), photo("july in no folder", 7, 9)]
    /// There are no pictures. While it is stuck, whoever asks for one waits; `asked` are those in which something was looked for.
    var isStuck = false, asked: [String] = []
    /// Listing these albums waits.
    var slow: Set<String> = [], waiting: Set<String> = []

    private var all: [Photo] { var seen: Set<String> = []; return (albumPhotos.sorted { $0.key < $1.key }.flatMap(\.value) + others).filter { seen.insert($0.id).inserted } }
    func authorize() async -> Bool { true }
    func albums() async -> [Album] {
        func album(_ id: String) -> Album { Album(id: id, name: id.capitalized, children: nil) }
        return [Album(id: "2025", name: "2025", children: [Album(id: "7", name: "7-July", children: [album("lake")]), Album(id: "3", name: "3-Day Hike", children: [album("hike")])]), album("family"), album("rome"), album("twin")]
    }
    func photos(in album: String?) async -> [Photo] {
        guard let album else { return all }
        while slow.contains(album), !Task.isCancelled { waiting.insert(album); try? await Task.sleep(for: .milliseconds(5)) }
        return albumPhotos[album] ?? []
    }
    func photos(from: Date, to: Date) async -> [Photo] { all.filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] { [2025] }
    func image(_ id: String, pixels: Int) async throws -> CGImage {
        if pixels == BookModel.lookPixels { asked.append(id) }
        while isStuck, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        throw LibraryError(errorDescription: "none")
    }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

/// Photos side by side, all as high as each other.
private struct Row: PageLayouter {
    func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot] {
        let high = 20.0
        return aspects.indices.map { Slot(x: aspects[..<$0].reduce(0, +) * high, y: 0, width: aspects[$0] * high, height: high) }
    }
}

@MainActor @Suite(.serialized, .timeLimit(.minutes(5))) struct MakingPagesTests {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), library = YearLibrary()
    private func start() async -> BookModel {
        let folder = folder
        let model = BookModel(library: library, store: BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) }, layouter: Row())
        await model.start()
        await model.open(2025)
        return model
    }
    private func clean() { try? FileManager.default.removeItem(at: folder) }
    /// Counted in turns on the main actor, not in seconds: see `YearChangeTests`.
    private func until(_ isDone: () -> Bool) async -> Bool {
        for _ in 0..<4000 { if isDone() { return true }; try? await Task.sleep(for: .milliseconds(5)) }
        return isDone()
    }
    private func rest(_ model: BookModel) async -> Bool { await until { model.fills.isEmpty && !model.isArranging } }
    private func ids(_ photos: [Photo]?) -> [String] { photos?.map(\.id) ?? [] }
    private func make(_ model: BookModel, _ albums: [String]) async -> Bool {
        guard let number = model.make("Own", albums.map { OwnBook.Chapter(name: $0.capitalized, album: $0) }) else { return false }
        await model.open(number)
        return model.year.own != nil
    }

    @Test func monthsWithoutAFolderComeByDate() async {
        defer { clean() }
        let model = await start()
        #expect(ids(model.loose[7]) == ["lake1", "lake2", "lake3", "lake4", "lake5"], "the folder says what July is")
        #expect(ids(model.loose[3]) == ["hike1", "hike2", "hike3"], "“3-Day Hike” is no month, its photos are of March all the same")
        #expect(ids(model.loose[5]).suffix(2) == ["may1", "may2"] && model.canFill(5) && !model.canFill(8))
        // A photo of August that somebody has put into July is in one of them only.
        library.albumPhotos["lake"]!.append(YearLibrary.photo("august", 8, 1))
        _ = await model.refresh()
        #expect(ids(model.loose[7]).contains("august") && model.loose[8] == nil)
        #expect(await model.glance(2025).count == model.loose.values.joined().count)
    }

    @Test func photosThatCameLaterAreAnnounced() async throws {
        defer { clean() }
        let model = await start()
        var said: [String] = []
        model.says = { said.append($0) }
        model.fill(7)
        #expect(await rest(model))
        #expect(model.late.isEmpty && model.loose[7] == nil)
        #expect(said == ["Pages made: July"])
        library.albumPhotos["lake"]! += (20...22).map { YearLibrary.photo("new\($0)", 7, $0) }
        _ = await model.refresh()
        #expect(ids(model.late[7]) == ["new20", "new21", "new22"] && ids(model.loose[7]) == ids(model.late[7]))
        let before = model.year
        #expect(before.month(7)?.aside.isEmpty == true, "nothing is written for it")

        model.fillLate(7)
        #expect(await rest(model))
        #expect(said == ["Pages made: July", "Pages made: July"])
        let pages = try #require(model.year.month(7)?.pages), old = try #require(before.month(7)?.pages)
        #expect(Array(pages.prefix(old.count)) == old && pages.count > old.count, "what was there stays as it is")
        #expect(pages.dropFirst(old.count).flatMap(\.placed).map(\.id) == ["new20", "new21", "new22"] && model.late.isEmpty)
        model.undo()
        #expect(model.year == before && model.late[7]?.count == 3, "one step")
        model.leaveLate(7)
        #expect(model.late.isEmpty && ids(model.year.month(7)?.aside) == ["new20", "new21", "new22"] && model.canUndo)
    }

    @Test func aMonthWhosePhotosAreGoneKeepsItsPages() async {
        defer { clean() }
        let model = await start()
        model.fill(7)
        #expect(await rest(model))
        let before = model.year
        library.albumPhotos["lake"] = []
        model.fill(7)
        #expect(await rest(model))
        #expect(model.year == before && model.problem != nil)
    }

    @Test func aSmallAlbumIsFilledBeforeTheOneThatHasAll() async {
        defer { clean() }
        let model = await start()
        #expect(await make(model, ["family", "rome"]))
        #expect(model.empty == [2, 1])
        model.empty.forEach(model.fill)
        #expect(await rest(model))
        #expect(Set(model.year.month(2)?.pages.flatMap(\.placed).map(\.id) ?? []) == ["f3", "f4", "f5"] && model.problem == nil)
        #expect(Set(model.year.month(1)?.pages.flatMap(\.placed).map(\.id) ?? []) == ["f1", "f2", "f6", "f7", "f8"])

        #expect(await make(model, ["rome", "lake"]))
        #expect(model.empty == [1, 2], "without shared photos in the order of the book")
        #expect(await make(model, ["rome", "twin"]))
        model.fill(1); model.fill(2)
        #expect(await rest(model))
        #expect(model.year.month(2) == nil && model.problem != nil, "no chapter of a title alone")
    }

    @Test func allPagesAreOneClickAndOneMoreStopsThem() async {
        defer { clean() }
        let model = await start()
        library.isStuck = true
        model.fillEmpty()
        #expect(Set(model.fills.keys) == [3, 5, 7])
        model.cancelFills()
        #expect(model.fills.isEmpty)
        library.isStuck = false
        #expect(await rest(model))
        #expect(model.year.pages.isEmpty && model.empty == [3, 5, 7])
        model.fillEmpty()
        #expect(await rest(model))
        #expect(model.empty.isEmpty && model.year.months.filter { !$0.pages.isEmpty }.map(\.month) == [3, 5, 7])
    }

    @Test func undoOnlyWaitsForTheMonthItWouldChange() async {
        defer { clean() }
        let model = await start()
        model.fill(3)
        #expect(await rest(model))
        model.edit { $0.drop(YearLibrary.photo("hike1", 3, 1), on: .loose(3)) }
        #expect(await rest(model))
        library.isStuck = true
        model.fill(7)
        #expect(model.canUndo && model.hasUndo && !model.canRedo)
        model.undo()
        #expect(model.year.page(of: "hike1") != nil && model.canRedo && model.isFilling(7))
        model.fill(3)
        #expect(!model.canUndo && !model.canRedo && model.hasUndo && model.hasRedo, "these steps would change March, which is in line")
        model.undo()
        #expect(model.year.page(of: "hike1") != nil)
        library.isStuck = false
        #expect(await rest(model))
        #expect(model.canUndo)
    }

    @Test func theBookChosenLastOpens() async throws {
        defer { clean() }
        let model = await start()
        let slow = try #require(model.make("Slow", [OwnBook.Chapter(name: "Rome", album: "rome")])), quick = try #require(model.make("Quick", [OwnBook.Chapter(name: "Lake", album: "lake")]))
        library.slow = ["rome"]
        let first = Task { await model.open(slow) }
        #expect(await until { library.waiting.contains("rome") })
        await model.open(quick)
        library.slow = []
        await first.value
        #expect(model.year.title == "Quick")
        // The open one, clicked again, counts too.
        library.slow = ["rome"]; library.waiting = []
        let again = Task { await model.open(slow) }
        #expect(await until { library.waiting.contains("rome") })
        await model.open(quick)
        library.slow = []
        await again.value
        #expect(model.year.title == "Quick")
    }

    @Test func photosWithoutAPictureAreLookedAtOnceMore() async {
        defer { clean() }
        let model = await start()
        model.fill(7)
        #expect(await until { !library.asked.isEmpty && !model.isLooking && model.fills.isEmpty })
        #expect(library.asked.count == 1, "the cover's, and it did not come")
        for title in ["a", "b"] {
            model.edit { $0.cover.title = title; return [] }
            #expect(await until { !model.isLooking })
        }
        #expect(library.asked.count == 2, "with the next change, and then never again")
    }

    @Test func monthsInLiveAreNamedByTheBooksCalendar() {
        let photos = [YearLibrary.photo("b", 9, 2), YearLibrary.photo("a", 8, 31), Photo(id: "none", width: 4, height: 3, date: .distantPast)]
        let list = Listing.byDate(photos)
        #expect(list.photos.map(\.id) == ["none", "a", "b"] && list.groups.map(\.name) == ["", "Aug 2025", "Sep 2025"])
    }
}
