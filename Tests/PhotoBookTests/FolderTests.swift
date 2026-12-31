import BookCore
import CoreGraphics
import Foundation
import ImageIO
@testable import PhotoBook
import Testing
import UniformTypeIdentifiers

/// A folder of tiny photos, and beside it a place for what the app remembers.
private final class Pile {
    let home = URL.temporaryDirectory.appending(path: UUID().uuidString)
    var root: URL { home.appending(path: "My Photos") }
    var memory: URL { home.appending(path: "Memory") }
    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    func remove() { try? FileManager.default.removeItem(at: home) }

    func library(_ root: URL? = nil) -> FolderPhotos { FolderPhotos(root ?? self.root, memory: memory) }

    func add(_ path: String, _ width: Int = 40, _ height: Int = 30, taken: String? = nil, offset: String? = nil, comment: String? = nil, orientation: Int = 1, gps: [CFString: Any]? = nil, type: UTType = .jpeg) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.8, green: 0.4, blue: 0.2, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage()), file = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        var facts: [CFString: Any] = [kCGImagePropertyOrientation: orientation], exif: [CFString: Any] = [:]
        if let taken { exif[kCGImagePropertyExifDateTimeOriginal] = taken }
        if let offset { exif[kCGImagePropertyExifOffsetTimeOriginal] = offset }
        if let comment { exif[kCGImagePropertyExifUserComment] = comment }
        if !exif.isEmpty { facts[kCGImagePropertyExifDictionary] = exif }
        if let gps { facts[kCGImagePropertyGPSDictionary] = gps }
        CGImageDestinationAddImage(file, image, facts as CFDictionary)
        #expect(CGImageDestinationFinalize(file))
    }
    /// Every file in the person's folder.
    var files: Set<String> { Set(FileManager.default.enumerator(atPath: root.path)?.compactMap { $0 as? String } ?? []) }
}

private func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

struct FolderTests {
    @Test func subFoldersAreAlbumsAndIDsArePathsInTheFolder() async throws {
        let pile = try Pile()
        defer { pile.remove() }
        try pile.add("loose.jpg", taken: "2024:01:05 10:00:00")
        try pile.add("Trips/on the way.jpg", taken: "2025:05:01 10:00:00")
        try pile.add("Trips/Rome/b.jpg", taken: "2025:05:02 09:00:00")
        try pile.add("Trips/Rome/a.jpg", taken: "2025:05:02 12:00:00")
        try pile.add("Trips/Deep/er/x.png", type: .png)
        try pile.add("10 Party/p.jpg", taken: "2025:06:01 20:00:00")
        try pile.add("9 Garden/g.jpg", taken: "2025:06:02 20:00:00")
        try pile.add("Photos Library.photoslibrary/originals/hidden.jpg", taken: "2020:01:01 00:00:00")
        try FileManager.default.createDirectory(at: pile.root.appending(path: "Empty"), withIntermediateDirectories: true)
        try Data("words".utf8).write(to: pile.root.appending(path: "Empty/notes.txt"))
        try Data("not a picture".utf8).write(to: pile.root.appending(path: "Trips/Rome/broken.jpg"))
        let before = pile.files, library = pile.library()

        #expect(await library.authorize())
        let albums = await library.albums()
        #expect(albums.map(\.name) == ["My Photos", "9 Garden", "10 Party", "Trips"], "as the Finder sorts, and nothing without photos")
        #expect(albums.map(\.isFolder) == [false, false, false, true])
        let trips = try #require(albums.last?.children)
        #expect(trips.map(\.name) == ["Trips", "Deep", "Rome"])
        #expect(trips[1].children?.map(\.name) == ["er"])
        let all = albums.flatMap(\.albums)
        #expect(Set(all.map(\.id)).count == all.count && !all.contains { $0.id == albums.last?.id })

        #expect(await library.photos(in: trips[2].id).map(\.id) == ["Trips/Rome/b.jpg", "Trips/Rome/a.jpg"], "in the order they were taken")
        #expect(await library.photos(in: trips[0].id).map(\.id) == ["Trips/on the way.jpg"])
        #expect(await library.photos(in: albums[0].id).map(\.id) == ["loose.jpg"])
        #expect(await library.photos(in: "Trips").map(\.id) == ["Trips/on the way.jpg"], "an album in a book stays the same when it gets sub-folders")
        #expect(await library.photos(in: "somewhere else").isEmpty)
        #expect(await library.photos(in: nil).count == 7)
        #expect(await library.photos(from: day(2025, 5, 1), to: day(2025, 6, 1)).map(\.id) == ["Trips/on the way.jpg", "Trips/Rome/b.jpg", "Trips/Rome/a.jpg"])
        #expect(await library.years().starts(with: [2024, 2025]))
        #expect(pile.files == before, "nothing is written into the folder")
    }

    @Test func datesShapesAndPlacesComeFromTheFile() async throws {
        let pile = try Pile()
        defer { pile.remove() }
        try pile.add("plain.jpg", 40, 30, taken: "2025:07:03 14:05:00")
        try pile.add("turned.jpg", 40, 30, taken: "2025:07:04 14:05:00", orientation: 6)
        try pile.add("abroad.jpg", taken: "2025:07:05 14:05:00", offset: "+09:00",
                     gps: [kCGImagePropertyGPSLatitude: 33.5, kCGImagePropertyGPSLatitudeRef: "S", kCGImagePropertyGPSLongitude: 151.25, kCGImagePropertyGPSLongitudeRef: "E"])
        try pile.add("undated.jpg")
        let made = day(2019, 3, 4, 12)
        try FileManager.default.setAttributes([.creationDate: made], ofItemAtPath: pile.root.appending(path: "undated.jpg").path)
        let library = pile.library(), photos = Dictionary(uniqueKeysWithValues: await library.photos(in: nil).map { ($0.id, $0) })

        #expect(photos["plain.jpg"]?.date == day(2025, 7, 3, 14, 5))
        #expect(photos["plain.jpg"].map { [$0.width, $0.height] } == [40, 30])
        #expect(photos["turned.jpg"].map { [$0.width, $0.height] } == [30, 40])
        #expect(photos["abroad.jpg"]?.date == day(2025, 7, 5, 14, 5), "the day it was there, not here")
        #expect(abs(photos["undated.jpg"]?.date.timeIntervalSince(made) ?? 99) < 1)
        let isPlainKnown = await library.isDateKnown("plain.jpg"), isUndatedKnown = await library.isDateKnown("undated.jpg")
        #expect(isPlainKnown && !isUndatedKnown, "the date of a file is for sorting, not for words")
        let place = await library.coordinates("abroad.jpg")
        #expect(abs((place?.latitude ?? 0) + 33.5) < 0.001 && abs((place?.longitude ?? 0) - 151.25) < 0.001)
        #expect(await library.coordinates("plain.jpg") == nil)

        let turned = try await library.image("turned.jpg", pixels: 20), quick = await library.quick("plain.jpg", pixels: 20)
        #expect(turned.width == 15 && turned.height == 20, "upright")
        #expect(quick.map { [$0.width, $0.height] } == [20, 15])
    }

    @Test func aCameraWithoutAClockHasNoDate() throws {
        #expect(FolderPhotos.clock("0000:00:00 00:00:00") == nil)
        #expect(FolderPhotos.clock("    :  :     :  :  ") == nil)
        #expect(FolderPhotos.clock("2025:07:03 14:05:09") == [2025, 7, 3, 14, 5, 9])
        #expect(FolderPhotos.date([2025, 7, 3, 14, 5, 0]) == day(2025, 7, 3, 14, 5))
        #expect(FolderPhotos.date([]) == nil)
        // What is remembered is no moment, so half an hour after midnight stays there wherever the Mac goes.
        for zone in ["Europe/Zurich", "America/New_York"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: zone))
            let date = try #require(FolderPhotos.date([2025, 7, 3, 0, 30, 0], calendar))
            #expect(calendar.component(.day, from: date) == 3 && calendar.component(.hour, from: date) == 0)
        }
    }

    @Test func aRawFileBesideItsPictureIsTheSamePhoto() async throws {
        let pile = try Pile()
        defer { pile.remove() }
        try pile.add("Trip/IMG_1.JPG", taken: "2025:07:01 10:00:00"); try pile.add("Trip/img_1.dng", 60, 40, taken: "2025:07:01 10:00:00")
        try pile.add("Trip/IMG_2.dng", taken: "2025:07:01 11:00:00"); try pile.add("Other/IMG_1.dng", taken: "2025:07:01 12:00:00")
        let library = pile.library()
        #expect(await library.photos(in: nil).map(\.id) == ["Trip/IMG_1.JPG", "Trip/IMG_2.dng", "Other/IMG_1.dng"])
        // A book from before may hold it.
        let old = Photo(id: "Trip/img_1.dng", width: 60, height: 40, date: day(2025, 7, 1, 10))
        #expect(await library.find([old]) == [old.id: old])
        _ = try await library.image(old.id, pixels: 20)
    }

    @Test func screenshotsAreOnlyInTheirAlbum() async throws {
        let pile = try Pile()
        defer { pile.remove() }
        try pile.add("Phone/chat.jpg", taken: "2024:07:01 10:00:00", comment: "Screenshot"); try pile.add("Phone/lake.jpg", taken: "2025:07:01 11:00:00", comment: "Nice")
        let library = pile.library()
        #expect(await library.photos(in: "Phone").map(\.id) == ["Phone/chat.jpg", "Phone/lake.jpg"])
        #expect(await library.photos(from: day(2024, 1, 1), to: day(2026, 1, 1)).map(\.id) == ["Phone/lake.jpg"])
        #expect(await library.years() == [2025])
    }

    /// The first versions remembered moments, and nothing of screenshots.
    @Test func whatAnOlderVersionRememberedIsReadAnew() async throws {
        struct Old: Codable { let size: Int, changed: Date, width, height: Int, taken: Date? }
        let pile = try Pile()
        defer { pile.remove() }
        try pile.add("a.jpg", taken: "2025:07:01 10:00:00")
        let library = pile.library(), facts = try FileManager.default.attributesOfItem(atPath: pile.root.appending(path: "a.jpg").path)
        let size = try #require(facts[.size] as? Int), changed = try #require(facts[.modificationDate] as? Date)
        try FileManager.default.createDirectory(at: pile.memory, withIntermediateDirectories: true)
        try PropertyListEncoder().encode(["a.jpg": Old(size: size, changed: changed, width: 40, height: 30, taken: nil)]).write(to: library.memoryFile)
        #expect(await library.photos(in: nil).map(\.date) == [day(2025, 7, 1, 10)] && library.opened == 1)
    }

    @Test func whileTheDiskIsAwayWhatWasThereStays() async throws {
        let pile = try Pile(), away = pile.home.appending(path: "Away")
        defer { pile.remove() }
        try pile.add("In/a.jpg", taken: "2025:07:01 10:00:00")
        let library = pile.library(), albums = await library.albums(), photos = await library.photos(in: nil)
        try FileManager.default.moveItem(at: pile.root, to: away)
        #expect(await library.albums() == albums)
        #expect(await library.photos(in: nil) == photos)
        #expect(await library.find(photos) == nil, "nobody can say")
        // One that started without its disk finds the photos once it is there.
        let late = pile.library()
        #expect(await late.photos(in: nil).isEmpty)
        try FileManager.default.moveItem(at: away, to: pile.root)
        #expect(await late.photos(in: nil) == photos && late.looking == nil)
    }

    @Test func aMovedPhotoIsFoundAgainWhenThereIsOnlyOne() async throws {
        let pile = try Pile()
        defer { pile.remove() }
        try pile.add("Rome/a.jpg", taken: "2025:07:01 10:00:00"); try pile.add("Rome/b.jpg", taken: "2025:07:01 11:00:00"); try pile.add("Rome/c.jpg", taken: "2025:07:01 12:00:00")
        let before = await pile.library().photos(in: nil), files = FileManager.default
        try files.moveItem(at: pile.root.appending(path: "Rome"), to: pile.root.appending(path: "Italy"))
        try pile.add("Copies/b.jpg", taken: "2025:07:01 11:00:00")  // now nobody knows which
        try pile.add("Italy/c.jpg", 50, 50, taken: "2025:07:01 12:00:00")  // another photo under this name
        let library = pile.library()
        #expect(await library.find(before)?.mapValues(\.id) == ["Rome/a.jpg": "Italy/a.jpg"])
        // A book from before took the time of another zone for the date.
        let shifted = Photo(id: "Rome/a.jpg", width: 40, height: 30, date: before[0].date + 7 * 3600)
        #expect(await library.find([shifted])?[shifted.id]?.id == "Italy/a.jpg")
        let other = Photo(id: "Rome/a.jpg", width: 40, height: 30, date: before[0].date + 7 * 3600 + 100)
        #expect(await library.find([other])?.isEmpty == true)
        // What the book holds already is not the same photo once more.
        let copy = Photo(id: "Italy/a.jpg", width: 40, height: 30, date: before[0].date)
        #expect(await library.find([shifted, copy])?.keys.sorted() == ["Italy/a.jpg"])
    }

    @Test func aFileThatWasReplacedIsToldOnce() async throws {
        let pile = try Pile()
        defer { pile.remove() }
        try pile.add("a.jpg", 40, 30, taken: "2025:07:01 10:00:00"); try pile.add("b.jpg", taken: "2025:07:02 10:00:00")
        let library = pile.library()
        _ = await library.albums()
        #expect(await library.edited().isEmpty)
        try pile.add("a.jpg", 30, 40, taken: "2025:07:01 10:00:00")
        try FileManager.default.setAttributes([.modificationDate: Date.now + 60], ofItemAtPath: pile.root.appending(path: "a.jpg").path)
        _ = await library.albums()
        #expect(await library.edited() == ["a.jpg"])
        #expect(await library.edited().isEmpty)
    }

    /// Somebody tidies up in the Finder between two sessions.
    @MainActor @Test func aBookFindsItsPhotosAfterItsFolderGotAnotherName() async throws {
        let pile = try Pile(), name = UUID().uuidString, settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name); pile.remove() }
        for i in 1...3 { try pile.add("Rome/\(i).jpg", taken: "2025:07:0\(i) 10:00:00"); try pile.add("Lake/\(i)l.jpg", taken: "2025:08:0\(i) 10:00:00") }
        let store = BookStore(folder: pile.home.appending(path: "Books")) { try FileManager.default.removeItem(at: $0) }
        func model() -> BookModel { BookModel(library: PhotoSource(pile.library(), place: .folder(pile.root), settings: settings, memory: pile.memory), store: store, layouter: Grid()) }
        let first = model()
        await first.start()
        let number = try #require(first.make("Italy", [OwnBook.Chapter(name: "Rome", album: "Rome"), OwnBook.Chapter(name: "Lake", album: "Lake")]))
        await first.open(number)
        let photos = try #require(first.offered[1])
        var book = MonthBook(year: number, month: 1)
        book.pages = [Page(photos: Array(photos[..<2]))]; book.aside = [photos[2]]
        first.edit { $0.put(book) }
        try await first.arrangeAll()
        let before = first.year, files = FileManager.default

        try files.createDirectory(at: pile.root.appending(path: "Trips"), withIntermediateDirectories: true)
        try files.moveItem(at: pile.root.appending(path: "Rome"), to: pile.root.appending(path: "Trips/Roma"))
        try files.moveItem(at: pile.root.appending(path: "Lake"), to: pile.root.appending(path: "Trips/Lake"))
        let second = model()
        await second.start()
        await second.open(number)
        #expect(second.year.pages.flatMap(\.placed).map(\.id) == ["Trips/Roma/1.jpg", "Trips/Roma/2.jpg"] && second.loose[1]?.map(\.id) == ["Trips/Roma/3.jpg"])
        #expect(second.year.pages.flatMap(\.placed).map(\.slot) == before.pages.flatMap(\.placed).map(\.slot), "nothing moves on the page")
        #expect(second.year.own?.chapters.map(\.album) == ["Trips/Roma", "Trips/Lake"])
        #expect(second.offered[2]?.count == 3 && second.canFill(2), "a chapter without pages has its album again")
        #expect(second.problem != nil && !second.canUndo && second.versions.count == 1)
        let own = try #require(store.ownBooks().books.first)
        #expect(own.chapters.map(\.album) == ["Trips/Roma", "Trips/Lake"] && store.load(year: number, own: own).pages == second.year.pages)
    }

    /// The same while the app runs, with a step to undo from before.
    @MainActor @Test func anUndoDoesNotBringBackTheOldPlaces() async throws {
        let pile = try Pile(), name = UUID().uuidString, settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name); pile.remove() }
        try pile.add("Rome/1.jpg", taken: "2025:07:01 10:00:00")
        let source = PhotoSource(pile.library(), place: .folder(pile.root), settings: settings, memory: pile.memory)
        let model = BookModel(library: source, store: BookStore(folder: pile.home.appending(path: "Books")) { try FileManager.default.removeItem(at: $0) }, layouter: Grid())
        await model.start()
        var book = MonthBook(year: 2025, month: 7)
        book.pages = [Page(photos: try #require(model.offered[7]))]
        model.edit { $0.put(book) }
        try await model.arrangeAll()
        model.edit { $0.cover.title = "Rome"; return [] }
        try FileManager.default.moveItem(at: pile.root.appending(path: "Rome"), to: pile.root.appending(path: "Roma"))
        #expect(await model.refresh().isEmpty)
        #expect(model.year.held.map(\.id) == ["Roma/1.jpg"] && model.year.cover.title == "Rome")
        model.undo()
        #expect(model.year.held.map(\.id) == ["Roma/1.jpg"] && model.year.cover.title == "2025")
        model.redo()
        #expect(model.year.held.map(\.id) == ["Roma/1.jpg"] && model.year.cover.title == "Rome")
    }

    @MainActor @Test func withoutItsDiskNoPagesAreMadeAndNothingIsSavedForPrinting() async throws {
        let pile = try Pile(), name = UUID().uuidString, settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name); pile.remove() }
        try pile.add("July/1.jpg", taken: "2025:07:01 10:00:00")
        PhotoSource.remember(.folder(pile.root), in: settings)
        settings.removeObject(forKey: PhotoSource.mark)
        let model = BookModel(library: PhotoSource(settings: settings, memory: pile.memory), store: BookStore(folder: pile.home.appending(path: "Books")) { try FileManager.default.removeItem(at: $0) }, layouter: Grid())
        await model.start()
        let away = pile.home.appending(path: "Away")
        try FileManager.default.moveItem(at: pile.root, to: away)
        model.fill(7)
        for _ in 0..<500 where model.isFilling(7) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.year.pages.isEmpty && model.problem?.contains("My Photos") == true)
        #expect(await model.refresh().isEmpty && model.offered[7]?.count == 1, "what was known stays")
        try FileManager.default.moveItem(at: away, to: pile.root)
        model.problem = nil
        model.fill(7)
        for _ in 0..<3000 where model.isFilling(7) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!model.year.pages.isEmpty && model.problem == nil)
        try FileManager.default.moveItem(at: pile.root, to: away)
        model.export(to: pile.home.appending(path: "Print"))
        for _ in 0..<500 where model.exporting != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.exporting == nil && model.saved.isEmpty && model.problem?.contains("My Photos") == true)
    }

    @Test func whatWasReadIsRemembered() async throws {
        let pile = try Pile()
        defer { pile.remove() }
        try pile.add("a.jpg", 40, 30, taken: "2025:07:01 10:00:00"); try pile.add("In/b.jpg", 40, 30, taken: "2025:07:02 10:00:00")
        let first = pile.library(), photos = await first.photos(in: nil)
        #expect(first.opened == 2 && photos.count == 2)
        let second = pile.library()
        #expect(await second.photos(in: nil) == photos)
        #expect(second.opened == 0, "a second start opens no file")

        try pile.add("a.jpg", 60, 20, taken: "2025:08:01 10:00:00")
        try FileManager.default.setAttributes([.modificationDate: Date.now + 60], ofItemAtPath: pile.root.appending(path: "a.jpg").path)
        try pile.add("c.jpg", taken: "2025:09:01 10:00:00")
        try FileManager.default.removeItem(at: pile.root.appending(path: "In"))
        #expect(await second.albums().count == 1)
        #expect(await second.photos(in: nil).map(\.id) == ["a.jpg", "c.jpg"])
        #expect(await second.photos(in: nil).first.map { [$0.width, $0.height] } == [60, 20])
        #expect(second.opened == 2, "only the changed one and the new one")

        try Data("damaged".utf8).write(to: second.memoryFile)
        let third = pile.library()
        #expect(await third.photos(in: nil).count == 2 && third.opened == 2)
    }

    @Test func aMovedFolderKeepsItsPhotosAndAGonePhotoIsMissing() async throws {
        let pile = try Pile()
        defer { pile.remove() }
        try pile.add("Rome/a.jpg", taken: "2025:07:01 10:00:00")
        let ids = await pile.library().photos(in: nil).map(\.id), moved = pile.home.appending(path: "Elsewhere")
        try FileManager.default.moveItem(at: pile.root, to: moved)
        #expect(await pile.library().authorize() == false)
        let library = pile.library(moved)
        #expect(await library.photos(in: nil).map(\.id) == ids)
        _ = try await library.image(ids[0], pixels: 20)

        #expect(await library.missing(Set(ids + ["Rome/gone.jpg", "8F0A/L0/001"])) == ["Rome/gone.jpg", "8F0A/L0/001"])
        #expect(await pile.library().missing(Set(ids)).isEmpty, "the whole folder is away: nobody can say that a photo is gone")
        for id in ["Rome/gone.jpg", "8F0A/L0/001", "../Memory/x"] {
            #expect(await library.quick(id, pixels: 20) == nil)
            await #expect(throws: LibraryError.self) { try await library.image(id, pixels: 20) }
        }
    }

    /// The layout of the folder the checks use: a year with month folders, and albums in them.
    @MainActor @Test func aYearWithMonthFoldersFillsItsMonths() async throws {
        let pile = try Pile()
        defer { pile.remove() }
        try pile.add("2025/7-July/Camera Roll/1.jpeg", taken: "2025:07:01 10:00:00")
        try pile.add("2025/7-July/Lake/2.jpeg", taken: "2025:07:09 10:00:00")
        try pile.add("2025/10-October/Hut/3.jpeg", taken: "2025:10:02 10:00:00")
        let model = BookModel(library: pile.library(), store: BookStore(folder: pile.home.appending(path: "Books")) { try FileManager.default.removeItem(at: $0) }, layouter: Grid())
        await model.start()
        #expect(model.folders.map(\.name) == ["2025"])
        #expect(model.folders[0].children?.map(\.name) == ["7-July", "10-October"])
        #expect(model.folders[0].children?[0].children?.map(\.name) == ["Camera Roll", "Lake"])
        #expect(model.years == [2025] && model.offered.keys.sorted() == [7, 10])
        #expect(model.offered[7]?.map(\.id) == ["2025/7-July/Camera Roll/1.jpeg", "2025/7-July/Lake/2.jpeg"])
    }

    @MainActor @Test func theChoiceIsRemembered() async throws {
        let pile = try Pile(), name = UUID().uuidString, settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name); pile.remove() }
        try pile.add("a.jpg", taken: "2025:07:01 10:00:00")
        #expect(PhotoSource(settings: settings, memory: pile.memory).place == .applePhotos)

        PhotoSource.remember(.folder(pile.root), in: settings)
        let source = PhotoSource(settings: settings, memory: pile.memory)
        #expect(source.folder?.lastPathComponent == "My Photos")
        #expect(await source.authorize())
        #expect(await source.photos(in: nil).map(\.id) == ["a.jpg"])
        #expect(await source.missing(["a.jpg", "b.jpg"]) == ["b.jpg"], "what stands before the folder passes this on")

        // Its disk is gone, and back.
        settings.removeObject(forKey: PhotoSource.mark)
        let away = pile.home.appending(path: "Away")
        try FileManager.default.moveItem(at: pile.root, to: away)
        let later = PhotoSource(settings: settings, memory: pile.memory)
        #expect(await later.authorize() == false)
        #expect(later.folder?.lastPathComponent == "My Photos", "it stays the choice")
        try FileManager.default.moveItem(at: away, to: pile.root)
        #expect(await later.authorize())

        PhotoSource.remember(.applePhotos, in: settings)
        #expect(settings.object(forKey: PhotoSource.path) == nil && settings.object(forKey: PhotoSource.mark) == nil)
    }
}
