import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// 2025, whose July lies in a folder, and three albums. Albums go when the test says so.
private final class AlbumLibrary: PhotoLibrary, @unchecked Sendable {
    static func photo(_ id: String, _ day: Int) -> Photo {
        Photo(id: id, width: 4000, height: 3000, date: Calendar(identifier: .gregorian).date(from: DateComponents(year: 2025, month: 7, day: day, hour: 12))!)
    }
    var albumPhotos: [String: [Photo]] = ["lake": [photo("l1", 1), photo("l2", 2)], "sea": [photo("s1", 4), photo("s2", 5)], "hike": [photo("h1", 8), photo("h2", 9)]]
    private var all: [Photo] { albumPhotos.sorted { $0.key < $1.key }.flatMap(\.value) }
    func authorize() async -> Bool { true }
    func albums() async -> [Album] {
        [Album(id: "2025", name: "2025", children: [Album(id: "7", name: "7-July", children: albumPhotos.keys.sorted().map { Album(id: $0, name: $0.capitalized, children: nil) })])]
    }
    func photos(in album: String?) async -> [Photo] { album.map { albumPhotos[$0] ?? [] } ?? all }
    func photos(from: Date, to: Date) async -> [Photo] { all.filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] { [2025, 2024] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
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

/// What can be done to a whole book after it was made.
@MainActor @Suite(.serialized, .timeLimit(.minutes(5))) struct ABookThatGoesOn {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), library = AlbumLibrary()
    private var store: BookStore { BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) } }
    private func start() async -> BookModel {
        let model = BookModel(library: library, store: store, layouter: Row())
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
    private func fill(_ month: Int, _ model: BookModel) async -> Bool { model.fill(month); return await until { model.fills.isEmpty && !model.isArranging } }
    private func ids(_ photos: [Photo]?) -> [String] { photos?.map(\.id) ?? [] }
    private func makeTrip(_ model: BookModel) async -> Int? {
        let number = model.make("Trip", [OwnBook.Chapter(name: "Lake", album: "lake")])
        if let number { await model.open(number) }
        return number
    }

    @Test func aChapterIsAddedWithItsPhotos() async throws {
        defer { clean() }
        let model = await start(), trip = try #require(await makeTrip(model))
        #expect(await fill(1, model))
        let pages = model.year.months
        model.edit { $0.addChapters([OwnBook.Chapter(name: "Sea", album: "sea")]); return [] }
        #expect(await until { ids(model.loose[2]) == ["s1", "s2"] })
        #expect(model.canFill(2) && model.year.months == pages && model.year.name(2) == "Sea")
        #expect(await fill(2, model))
        #expect(model.year.month(2)?.pages.isEmpty == false && model.year.month(1) == pages.first)
        let whole = model.year
        #expect(store.load(year: trip, own: store.ownBooks().books.first).isLike(whole), "with a file of its own")

        model.undo()
        #expect(model.year.month(2) == nil && ids(model.loose[2]) == ["s1", "s2"])
        model.undo()
        #expect(model.year.numbers == 1...1 && model.loose[2] == nil && model.books.first?.chapters.count == 1)
        #expect(await until { model.offered[2] == nil })
        model.redo()
        #expect(await until { ids(model.loose[2]) == ["s1", "s2"] })
        model.redo()
        #expect(model.year.isLike(whole))
    }

    @Test func aChapterTakesOtherPhotosWhenItsAlbumIsGone() async throws {
        defer { clean() }
        let model = await start()
        _ = await makeTrip(model)
        #expect(!model.lacksAlbum(1) && model.album(of: 1)?.name == "Lake")
        library.albumPhotos["lake"] = nil
        _ = await model.refresh()
        #expect(model.lacksAlbum(1) && model.album(of: 1) == nil && !model.canFill(1))
        model.edit { $0.takeChapter(1, from: OwnBook.Chapter(name: "Hike", album: "hike")); return [] }
        #expect(await until { model.canFill(1) })
        #expect(!model.lacksAlbum(1) && ids(model.loose[1]) == ["h1", "h2"] && model.year.name(1) == "Lake")
        await model.open(2025)
        #expect(!model.lacksAlbum(7), "a month has no album of its own")
    }

    @Test func aYearIsStartedOverAndBroughtBack() async throws {
        defer { clean() }
        let model = await start()
        #expect(!model.canStartOver && !model.started.contains(2025), "nothing there yet")
        #expect(await fill(7, model))
        model.edit { $0.cover.title = "Mine"; return [] }
        let before = model.year
        #expect(model.canStartOver && model.started == [2025] && model.kept.isEmpty)

        model.startOver()
        #expect(model.year.pages.isEmpty && model.year.cover.title == "2025" && ids(model.loose[7]).count == 6)
        #expect(!model.canStartOver && !model.started.contains(2025) && model.kept == [2025])
        let version = try #require(model.versions.first)
        #expect(version.pages == before.pages.count)
        model.undo()
        #expect(model.year.isLike(before), "one step")
        model.redo()
        await model.open(2024)
        #expect(!model.started.contains(2025))
        // Its files are still there, with nothing in them.
        let later = await start()
        #expect(later.year.pages.isEmpty && !later.started.contains(2025) && later.kept == [2025])
        await later.open(2024)
        #expect(!later.started.contains(2025))
        await later.open(2025)
        later.goBack(to: version)
        #expect(later.year.isLike(before))

        _ = await makeTrip(later)
        #expect(await fill(1, later))
        #expect(!later.canStartOver, "a book of one's own is thrown away instead")
    }

    /// File, Show My Books in Finder.
    @Test func theFolderWithTheBooksCanBeShown() async {
        defer { clean() }
        let model = await start()
        #expect(!FileManager.default.fileExists(atPath: folder.path), "nothing was saved yet")
        #expect(model.booksFolder().path == folder.path && FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func afterDeletingTheBookFromBeforeOpens() async throws {
        defer { clean() }
        let model = await start(), first = try #require(await makeTrip(model)), second = try #require(await makeTrip(model))
        await model.delete(then: first)
        #expect(model.year.year == first && model.books.map(\.number) == [first] && model.canBringBack?.number == second)
        await model.delete(then: second)
        #expect(model.year.year == 2025, "one that is gone cannot open")
    }

    /// The photos come from another place then, and a new model takes over.
    @Test func whatWasDeletedCanStillBeBroughtBack() async throws {
        defer { clean() }
        let model = await start(), trip = try #require(await makeTrip(model))
        model.edit { $0.cover.subtitle = "Two weeks"; return [] }
        await model.delete()
        let new = BookModel(library: library, store: store, layouter: Row())
        new.takeDeleted(from: model)
        await new.start()
        #expect(new.canBringBack?.number == trip && new.bringBack() == trip)
        await new.open(trip)
        #expect(new.year.cover.subtitle == "Two weeks" && !new.canUndo, "its steps know photos of the other place")
    }

    @Test func aNewBookKnowsItsCoverAndWhetherAPrinterWasChosen() async throws {
        defer { clean() }
        let model = await start(), chapters = [OwnBook.Chapter(name: "Sea", album: "sea")], front = AlbumLibrary.photo("s2", 5)
        func open(_ product: PrintProduct, isChosen: Bool, front: Photo? = nil) async throws -> Cover {
            let number = try #require(model.make("Sea", chapters, for: product, isChosen: isChosen, front: front))
            await model.open(number)
            #expect(store.load(year: number, own: model.year.own) == model.year)
            return model.year.cover
        }
        let open28 = try await open(.saal28, isChosen: false), chosen28 = try await open(.saal28, isChosen: true)
        #expect(open28.leavesPrinterOpen && !chosen28.leavesPrinterOpen && open28.format == chosen28.format)
        #expect(try await open(.saal28x19, isChosen: false).leavesPrinterOpen)
        let landscape = try await open(.saal28x19, isChosen: true)
        #expect(!landscape.leavesPrinterOpen)
        let shown = try await open(.saal28, isChosen: false, front: front)
        #expect(shown.front?.photo == front && shown.leavesPrinterOpen)
        #expect(await fill(1, model))
        #expect(model.year.cover.front?.photo == front, "the first pages do not take it away")
    }
}
