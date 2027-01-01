import BookCore
import CoreGraphics
import Foundation
import Testing
@testable import PhotoBook

/// Says no at first, then yes with no photos, then has some.
private final class LateLibrary: PhotoLibrary, @unchecked Sendable {
    var isAllowed = false, all: [Photo] = []
    func authorize() async -> Bool { isAllowed }
    func albums() async -> [Album] { all.isEmpty ? [] : [Album(id: "2025", name: "2025", children: [Album(id: "7", name: "7-July", children: nil)])] }
    func photos(in album: String?) async -> [Photo] { all }
    func photos(from: Date, to: Date) async -> [Photo] { all.filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] { all.isEmpty ? [] : [2025] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

@MainActor struct IntroTests {
    @Test func theIntroIsForNewPeopleOnly() throws {
        let name = UUID().uuidString, settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        #expect(Intro.isFirstTime(settings, hasBooks: false))
        #expect(!Intro.isFirstTime(settings, hasBooks: true))
        settings.set(2025, forKey: "year")
        #expect(!Intro.isFirstTime(settings, hasBooks: false))
        settings.removeObject(forKey: "year"); settings.set(true, forKey: Intro.seen)
        #expect(!Intro.isFirstTime(settings, hasBooks: false))
    }

    @Test func theBookOpensWhenThePhotosComeLater() async {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), library = LateLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = BookModel(library: library, store: BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) }, layouter: Grid())
        #expect(!model.hasSavedBooks)
        await model.start()
        #expect(model.access == false && model.years == nil)
        library.isAllowed = true
        await model.start()
        #expect(model.isEmpty)
        library.all = [Photo(id: "a", width: 4, height: 3, date: yearSpan(2025, month: 7)!.start)]
        await model.start()
        #expect(!model.isEmpty && model.years == [2025] && model.loose[7]?.count == 1)
    }

    /// The new folder is still being read: nobody knows yet whether it has photos.
    @Test func anotherFolderIsNotCalledEmptyBeforeItWasRead() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), name = UUID().uuidString, settings = try #require(UserDefaults(suiteName: name)), library = LateLibrary()
        defer { settings.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let photos = folder.appending(path: "Photos"), books = folder.appending(path: "Books")
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        library.isAllowed = true
        let source = PhotoSource(library, settings: settings, memory: folder.appending(path: "Folders"))
        let model = BookModel(library: source, store: BookStore(folder: books) { try FileManager.default.removeItem(at: $0) }, layouter: Grid())
        await model.start()
        // The intro was seen. The setting is the test's own only for this moment, in which nothing else can run.
        let standard = UserDefaults.standard, before = standard.object(forKey: Intro.seen)
        standard.set(true, forKey: Intro.seen)
        let stage = Stage(model: model)
        _ = stage.intro  // made when it is first asked for, and only then does it read the setting
        if let before { standard.set(before, forKey: Intro.seen) } else { standard.removeObject(forKey: Intro.seen) }
        #expect(stage.intro.scene == .noPhotos)
        #expect(stage.intro.take(.folder(photos)))
        #expect(stage.intro.scene == nil && stage.intro.isAsking)
        for _ in 0..<2000 where stage.intro.isAsking { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(stage.intro.scene == .noPhotos && !stage.intro.isAsking, "now it was read, and is empty")
    }

    /// Whoever made a trip book and quit before its pages were made still gets the guide.
    @Test func aBookWithoutPagesIsNotAFirstPage() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) }
        let model = BookModel(library: LateLibrary(), store: store, layouter: Grid())
        #expect(!model.hasSavedPages)
        let number = try #require(model.make("Trip", [OwnBook.Chapter(name: "Days", album: nil, from: .distantPast, to: .now)]))
        #expect(model.hasSavedBooks && !model.hasSavedPages)
        var page = Page(photos: [Photo(id: "a", width: 4, height: 3, date: .distantPast)]), book = MonthBook(year: number, month: 1)
        page.fitAtOnce(); book.pages = [page]
        try store.save(book)
        #expect(model.hasSavedPages)
    }

    @Test(arguments: [1, 8, 1100]) func theWaveReachesEverythingFromTheMiddle(count: Int) {
        let middle = CGPoint(x: 720, y: 450)
        let points: [CGPoint] = (0..<count).map { i in CGPoint(x: i * 37 % 1440, y: i * 91 % 900) }
        func far(_ p: CGPoint) -> Double { hypot(p.x - middle.x, p.y - middle.y) }
        var wave = Wave(from: middle, to: points), reached: [Double] = []
        #expect(!points.contains(where: wave.hasReached))
        while !wave.isOver {
            wave.time += 1.0 / 120
            reached += points.filter(wave.hasReached).dropFirst(reached.count).map { _ in wave.time }
            // Whatever is nearer has its turn no later.
            let front = points.filter(wave.hasReached).map(far).max() ?? -1
            #expect(points.allSatisfy { wave.hasReached($0) || far($0) >= front })
        }
        #expect(reached.count == count && wave.time < 1.5 && reached.last! + Wave.fade <= wave.time + 0.01)
    }

    @Test func emptyPaperLiesOnlyAroundFewPhotos() {
        let size = CGSize(width: 1440, height: 900), name = CGRect(x: 600, y: 100, width: 300, height: 50)
        let few = Papers.places(in: size, around: [CGRect(x: 700, y: 300, width: 200, height: 150)], names: [name])
        #expect(few.count > 30 && !few.contains { $0.rect.intersects(name) })
        #expect(Papers.places(in: size, around: [CGRect(x: 0, y: 0, width: 1200, height: 800)], names: []).isEmpty)
    }

    @Test(arguments: [CGSize(width: 820, height: 560), CGSize(width: 1440, height: 900), CGSize(width: 2560, height: 1300)]) func theGreyPhotosKeepClearOfTheWords(size: CGSize) {
        for place in Scatter.places(in: size) { #expect(place.rect.minX >= Scatter.words) }
        #expect(Scatter.places(in: size).filter { $0.rect.intersects(CGRect(origin: .zero, size: size)) }.count >= 8)
    }

    @Test(arguments: [0, 1, 8, 11, 1100]) func everyGreyPhotoBecomesAnotherPhoto(count: Int) {
        let partners = Scatter.partners(for: (0..<count).map { $0 % 3 == 0 ? 0.75 : 1.5 })
        #expect(partners.count == min(count, Scatter.tiles.count) && Set(partners.values).count == partners.count)
        #expect(partners.values.allSatisfy { $0 < count })
        if count > 0 { #expect(partners[Scatter.tiles.count - 1] != nil) }  // the biggest is one of them
    }

    @Test(arguments: [1, 2, 8], [CGSize(width: 820, height: 560), CGSize(width: 1440, height: 900)]) func aSmallBookIsNotOpenAtItsCover(count: Int, size: CGSize) {
        let year = YearBook(cover: Cover(year: 2025, months: [])), canvas = CanvasPlacement()
        let loose = [7: (0..<count).map { Photo(id: "\($0)", width: 3, height: 4, date: .distantPast) }], away = Camera(x: 0, y: 0, zoom: 1)
        let home = canvas.camera(for: .all, year, loose: loose, size: size, from: away)
        #expect(canvas.underTheEye(year, loose: loose, camera: home, size: size)?.isClose == false)
        let cover = canvas.camera(for: .spread(year.spreads[0].id), year, loose: loose, size: size, from: home)
        #expect(canvas.underTheEye(year, loose: loose, camera: cover, size: size)?.isClose == true)
        #expect(cover.zoom > home.zoom * 1.1)
    }
}
