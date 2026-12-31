import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// A July with one album of four photos.
private final class LakeLibrary: PhotoLibrary {
    static let photos = (0..<4).map { Photo(id: "lake \($0)", width: 4, height: 3, date: Date(timeIntervalSince1970: 1_751_360_400 + Double($0) * 600)) }
    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [Album(id: "2025", name: "2025", children: [Album(id: "7", name: "7-July", children: [Album(id: "lake", name: "Lake", children: nil)])])] }
    func photos(in album: String?) async -> [Photo] { Self.photos }
    func photos(from: Date, to: Date) async -> [Photo] { [] }
    func years() async -> [Int] { [] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

/// Takes its time, as a page of many photos does.
private struct SlowGrid: PageLayouter {
    func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot] {
        try await Task.sleep(for: .milliseconds(150))
        return try await Grid().slots(aspects: aspects, width: width, height: height)
    }
}

/// All books get their photos from another place: book and stage start anew, and nothing of the old ones may be lost on the way.
@MainActor @Suite(.serialized, .timeLimit(.minutes(5))) struct AnotherPlaceForPhotos {
    private final class Room {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), name = UUID().uuidString
        let settings: UserDefaults
        init() throws { settings = try #require(UserDefaults(suiteName: name)) }
        deinit { settings.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
    }
    private func bench(_ room: Room) -> Workbench {
        let folder = room.folder
        return Workbench(settings: room.settings) { BookModel(library: LakeLibrary(), store: BookStore(folder: folder), layouter: SlowGrid()) }
    }
    private func isOver(_ bench: Workbench) async -> Bool {
        for _ in 0..<1000 { if bench.canChange { return true }; try? await Task.sleep(for: .milliseconds(10)) }
        return false
    }

    @Test func whatWasJustChangedIsInTheNewBook() async throws {
        let room = try Room(), bench = bench(room), old = bench.model, stage = bench.stage, place = room.folder.appending(path: "Photos")
        await old.start()
        var july = MonthBook(year: 2025, month: 7)
        july.pages = [Page(photos: LakeLibrary.photos)]
        old.edit { $0.put(july) }
        old.edit { $0.cover.title = "Just before"; return [] }
        #expect(old.isArranging, "a page is still being laid out")

        bench.take(.folder(place))
        #expect(!bench.canChange, "one change at a time")
        #expect(await isOver(bench))
        #expect(bench.model !== old && bench.stage !== stage && bench.stage.model === bench.model && old.problem == nil)
        #expect(room.settings.string(forKey: PhotoSource.path) == place.path)
        await bench.model.start()
        #expect(bench.model.year.cover.title == "Just before" && bench.model.year.months == old.year.months)
        #expect(bench.model.year.pages.count == 2 && bench.model.year.pages.allSatisfy { !$0.needsLayout }, "with the layout that was on its way")
    }

    /// The first look at a large place goes on after another one was chosen.
    @Test func whatWasLeftOpensNoBookAnyMore() async throws {
        let room = try Room(), old = bench(room).model
        var july = MonthBook(year: 2025, month: 7)
        july.pages = [Page(photos: LakeLibrary.photos)]
        try BookStore(folder: room.folder).save(july)
        old.leave()
        await old.start()
        #expect(old.year.pages.isEmpty && !old.isArranging, "or it would lay out and save pages beside the new one")
        let new = bench(room).model
        await new.start()
        #expect(new.year.month(7)?.pages.isEmpty == false)
    }

    @Test func whatCannotBeSavedStaysOpenWithItsPhotos() async throws {
        let room = try Room(), bench = bench(room), old = bench.model, stage = bench.stage
        await old.start()
        try? FileManager.default.removeItem(at: room.folder)
        try Data().write(to: room.folder)  // a file where the folder should be
        old.edit { $0.cover.title = "Not saved yet"; return [] }
        old.problem = nil
        bench.take(.folder(URL(filePath: "/Photos")))
        #expect(await isOver(bench))
        #expect(bench.model === old && bench.stage === stage && old.year.cover.title == "Not saved yet" && old.problem != nil)
        #expect(room.settings.object(forKey: PhotoSource.path) == nil && room.settings.object(forKey: PhotoSource.mark) == nil, "the choice is as before")

        // Once it can be saved, the change works.
        try FileManager.default.removeItem(at: room.folder)
        bench.take(.folder(room.folder.appending(path: "Photos")))
        #expect(await isOver(bench))
        await bench.model.start()
        #expect(bench.model !== old && bench.model.year.cover.title == "Not saved yet")
    }
}
