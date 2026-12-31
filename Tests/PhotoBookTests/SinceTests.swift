import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// What a person does in Apple Photos while a book is open, or between two sessions.
private final class LivingLibrary: PhotoLibrary, @unchecked Sendable {
    /// By album; "trip" is July 2025.
    var all: [String: [Photo]] = ["trip": (0..<4).map { LivingLibrary.photo("p\($0)", 400, 300, $0) }]
    var names = ["trip"], changed: Set<String> = [], isAway = false
    static func photo(_ id: String, _ width: Int, _ height: Int, _ day: Int) -> Photo { Photo(id: id, width: width, height: height, date: Date(timeIntervalSince1970: 1_751_500_000 + Double(day) * 86_400)) }

    func authorize() async -> Bool { true }
    func albums() async -> [Album] {
        [Album(id: "2025", name: "2025", children: [Album(id: "7", name: "7-July", children: [Album(id: "trip", name: "Trip", children: nil)])])] + names.filter { $0 != "trip" }.map { Album(id: $0, name: $0, children: nil) }
    }
    func photos(in album: String?) async -> [Photo] { album.map { all[$0] ?? [] } ?? all.values.flatMap { $0 } }
    func photos(from: Date, to: Date) async -> [Photo] { all.values.flatMap { $0 }.filter { $0.date >= from && $0.date < to } }
    var known = [2025]
    func years() async -> [Int] { known }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { (1, 2) }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { ["p1"] }
    func find(_ photos: [Photo]) async -> [String: Photo]? {
        if isAway { return nil }
        let ids = Set(photos.map(\.id))
        return Dictionary(all.values.flatMap { $0 }.filter { ids.contains($0.id) }.map { ($0.id, $0) }) { a, _ in a }
    }
    func edited() async -> Set<String> { defer { changed = [] }; return changed }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
    func set(_ id: String, _ width: Int, _ height: Int) { all["trip"] = all["trip"]!.map { $0.id == id ? Photo(id: id, width: width, height: height, date: $0.date) : $0 } }
}

/// Photos below each other, whole.
private struct Column: PageLayouter {
    func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot] {
        let high = height / Double(aspects.count) - 10
        return aspects.enumerated().map { i, aspect in
            let k = min(1, width / (high * aspect))
            return Slot(x: 0, y: Double(i) * (high + 10), width: high * aspect * k, height: high * k)
        }
    }
}

@MainActor struct SinceTests {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), library = LivingLibrary()
    private var store: BookStore { BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) } }
    /// Never takes the library for a slow one: beside all other tests every answer waits seconds for the main actor, and the next `refresh` would not ask at all.
    private func model() -> BookModel {
        let model = BookModel(library: library, store: store, layouter: Column())
        model.slowAnswer = .infinity
        return model
    }

    /// July with two photos on a page and two in the tray.
    private func made() async throws -> BookModel {
        let model = model()
        await model.start()
        let photos = try #require(model.offered[7])
        var book = MonthBook(year: 2025, month: 7)
        book.pages = [Page(photos: Array(photos[..<2]))]; book.aside = Array(photos[2...])
        model.edit { $0.put(book) }
        try await model.arrangeAll()
        return model
    }

    /// `PhotoSource` stands before every library, so whatever it forgets the app never gets.
    @Test func theSourcePassesEverythingOn() async throws {
        let name = UUID().uuidString, settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        let source = PhotoSource(library, settings: settings, memory: folder)
        library.changed = ["p3"]
        #expect(await source.favourites() == ["p1"])
        #expect(await source.edited() == ["p3"])
        #expect(await source.find(library.all["trip"]!)?.count == 4)
        #expect(await source.coordinates("p1")?.longitude == 2)
        #expect(await source.albums().count == 1)
        #expect(await source.years() == [2025])
        #expect(await source.photos(in: "trip").count == 4)
        let model = BookModel(library: source, store: store, layouter: Column())
        defer { try? FileManager.default.removeItem(at: folder) }
        await model.start()
        #expect(model.favourites == ["p1"])
    }

    @Test func aPhotoTurnedSinceGetsItsNewShapeAsOneStep() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try await made().year
        library.set("p0", 300, 400)
        let model = model()
        await model.start()
        try await model.arrangeAll()
        let page = try #require(model.year.pages.first)
        #expect(page.placed[0].photo.aspect < 1 && !page.placed[0].isCropped && page.placed[1].photo == before.pages[0].placed[1].photo)
        #expect(model.problem != nil && model.versions.count == 1 && store.load(year: 2025).pages.first?.placed[0].photo.width == 300)
        // Who undoes it wants it so, at least for now. The print check knows better how large the photo is.
        model.undo()
        #expect(model.year.pages.first?.placed == before.pages[0].placed)
        _ = await model.refresh()
        #expect(model.year.pages.first?.placed == before.pages[0].placed && model.current["p0"]?.width == 300)
    }

    /// Nobody has seen the pages as they would be printed now.
    @Test func savingForPrintingStopsWhenAPhotoWasTurnedMeanwhile() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try await made()
        library.set("p0", 300, 400)
        model.export(to: folder.appending(path: "Print"))
        for _ in 0..<500 where model.exporting != nil { try await Task.sleep(for: .milliseconds(10)) }
        let page = try #require(model.year.pages.first)
        #expect(model.exporting == nil && model.saved.isEmpty && model.problem != nil && page.placed[0].photo.aspect < 1)
    }

    /// Nothing was arranged with a photo in the tray, so nobody has to look at pages again.
    @Test func aPhotoTurnedInTheTrayIsNoNews() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try await made().year
        library.set("p2", 300, 400)
        let model = model()
        await model.start()
        #expect(model.loose[7]?.first?.aspect == 0.75 && model.year.pages == before.pages)
        #expect(model.problem == nil && model.versions.isEmpty)
    }

    /// Only fewer pixels, or one more: that is for the print check, and no reason to touch the book.
    @Test func aBookThatStillFitsOpensUnchanged() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try await made().year
        library.set("p0", 40, 30); library.set("p1", 401, 300)
        let model = model()
        await model.start()
        #expect(model.year == before && model.problem == nil && !model.canUndo && model.versions.isEmpty && model.current["p0"]?.width == 40)
    }

    @Test func whatIsNewInTheLibraryArrivesWithoutARestart() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model()
        await model.start()
        #expect(model.folders.count == 1 && model.loose[7]?.count == 4)
        let arrivals = model.arrivals
        _ = await model.refresh()
        #expect(model.arrivals == arrivals, "nothing is new")
        library.all["trip"]!.append(LivingLibrary.photo("p4", 400, 300, 4))
        library.names.append("Rome"); library.known = [2025, 2026]; library.changed = ["p2"]
        #expect(await model.refresh() == ["p2"])
        #expect(model.folders.map(\.name) == ["2025", "Rome"] && model.years == [2026, 2025] && model.loose[7]?.count == 5 && model.arrivals > arrivals)
    }

    @Test func aDeletedPhotoIsNoLongerInTheTray() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try await made().year, trip = try #require(library.all["trip"])
        library.all["trip"] = trip.filter { $0.id != "p2" }
        let model = model()
        await model.start()
        #expect(model.arrivals > 0, "the side bar has to know")
        #expect(model.gone == ["p2"] && model.loose[7]?.map(\.id) == ["p3"] && model.year == before, "it stays in the book's file")
        library.all["trip"] = trip
        _ = await model.refresh()
        #expect(model.gone.isEmpty && model.loose[7]?.count == 2)
        // A library without any of them is another library, and one that cannot be reached says nothing.
        library.all["trip"] = []
        _ = await model.refresh()
        #expect(model.gone.isEmpty && model.loose[7]?.count == 2)
        library.isAway = true
        _ = await model.refresh()
        #expect(model.loose[7]?.count == 2)
    }

    /// Books come from another copy of the app that took its photos from a folder.
    @Test func booksFromAFolderSayWhereTheirPhotosAre() async throws {
        let name = UUID().uuidString, settings = try #require(UserDefaults(suiteName: name)), there = folder.appending(path: "There")
        defer { settings.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let other = BookStore(folder: there)
        for (year, id) in [(2020, "Trips/a.jpg"), (2021, "8F0A-11/L0/001")] {
            var book = MonthBook(year: year, month: 7)
            book.pages = [Page(photos: [Photo(id: id, width: 4, height: 3, date: .distantPast)])]
            try other.save(book)
        }
        let model = BookModel(library: PhotoSource(library, settings: settings, memory: folder), store: BookStore(folder: folder.appending(path: "Here")), layouter: Column())
        await model.start()
        let found = model.books(in: there).books
        #expect(model.bring(found.filter { $0.number == 2021 }) == 2021 && model.problem == nil)
        #expect(model.bring(found.filter { $0.number == 2020 }) == 2020 && model.problem != nil)
    }
}

/// Gives every photo in the shape it has at the moment, after the test lets it.
private final class Darkroom: PhotoLibrary, @unchecked Sendable {
    var shape = (width: 40, height: 30), isSlow = false, asked = 0
    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [] }
    func photos(in album: String?) async -> [Photo] { [] }
    func photos(from: Date, to: Date) async -> [Photo] { [] }
    func years() async -> [Int] { [] }
    func image(_ id: String, pixels: Int) async throws -> CGImage {
        guard let image = await quick(id, pixels: pixels) else { throw LibraryError(errorDescription: "none") }
        return image
    }
    func quick(_ id: String, pixels: Int) async -> CGImage? {
        let shape = shape
        asked += 1
        while isSlow, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        let k = Double(pixels) / 40
        return CGContext(data: nil, width: Int(Double(shape.width) * k), height: Int(Double(shape.height) * k), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
    }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

@MainActor struct PicturesTests {
    private let photo = Photo(id: "a", width: 4000, height: 3000, date: .distantPast)
    private func rest(_ pictures: Pictures) async { for _ in 0..<500 where !pictures.isIdle { try? await Task.sleep(for: .milliseconds(10)) } }

    @Test func anEditedPhotoShowsAsBeforeUntilItsNewPictureIsThere() async throws {
        let library = Darkroom(), pictures = Pictures(library: library)
        pictures.wish([.init(photo: photo, size: 2, distance: 0)])
        await rest(pictures)
        #expect(pictures.has("a", 2) && pictures.best("a", 2)?.aspect(of: photo) == photo.aspect)
        library.shape = (30, 40); library.isSlow = true
        pictures.forget(["a"])
        #expect(!pictures.has("a", 2) && pictures.best("a", 2)?.pixels == 400)
        pictures.wish([.init(photo: photo, size: 2, distance: 0)])
        #expect(pictures.best("a", 2)?.aspect(of: photo) == photo.aspect)
        library.isSlow = false
        await rest(pictures)
        #expect(pictures.has("a", 2) && pictures.best("a", 2)?.aspect(of: photo) == 0.75, "turned")
    }

    /// The view may have moved away before the size that was wished for came.
    @Test func theOldPictureGoesAsSoonAsANewOneIsLargeEnough() async throws {
        let library = Darkroom(), pictures = Pictures(library: library)
        pictures.wish([.init(photo: photo, size: 2, distance: 0)])
        await rest(pictures)
        library.shape = (30, 40)
        pictures.forget(["a"])
        pictures.wish([.init(photo: photo, size: 5, distance: 0)])
        for _ in 0..<500 where !pictures.has("a", 1) { try await Task.sleep(for: .milliseconds(1)) }
        #expect(pictures.best("a", 1)?.aspect(of: photo) == 0.75)
    }

    @Test func onlyVeryLongPhotosGetTheLargestPictures() {
        #expect(Pictures.size(for: 7200, aspect: 1.5) == Pictures.sizes.firstIndex(of: 4096))
        #expect(Pictures.size(for: 7200, aspect: 1170.0 / 14_000) == Pictures.sizes.firstIndex(of: 8192))
        #expect(Pictures.size(for: 300, aspect: 4) == Pictures.sizes.firstIndex(of: 400))
    }
}
