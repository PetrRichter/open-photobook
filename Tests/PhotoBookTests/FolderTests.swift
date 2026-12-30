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

    func add(_ path: String, _ width: Int = 40, _ height: Int = 30, taken: String? = nil, offset: String? = nil, orientation: Int = 1, gps: [CFString: Any]? = nil, type: UTType = .jpeg) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.8, green: 0.4, blue: 0.2, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage()), file = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        var facts: [CFString: Any] = [kCGImagePropertyOrientation: orientation], exif: [CFString: Any] = [:]
        if let taken { exif[kCGImagePropertyExifDateTimeOriginal] = taken }
        if let offset { exif[kCGImagePropertyExifOffsetTimeOriginal] = offset }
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
        let there = try Date("2025-07-05T05:05:00Z", strategy: .iso8601)
        #expect(photos["abroad.jpg"]?.date == there)
        #expect(abs(photos["undated.jpg"]?.date.timeIntervalSince(made) ?? 99) < 1)
        let place = await library.coordinates("abroad.jpg")
        #expect(abs((place?.latitude ?? 0) + 33.5) < 0.001 && abs((place?.longitude ?? 0) - 151.25) < 0.001)
        #expect(await library.coordinates("plain.jpg") == nil)

        let turned = try await library.image("turned.jpg", pixels: 20), quick = await library.quick("plain.jpg", pixels: 20)
        #expect(turned.width == 15 && turned.height == 20, "upright")
        #expect(quick.map { [$0.width, $0.height] } == [20, 15])
    }

    @Test func aCameraWithoutAClockHasNoDate() throws {
        let west = try Date("2025-07-03T04:30:00Z", strategy: .iso8601)
        #expect(FolderPhotos.date("0000:00:00 00:00:00", offset: nil) == nil)
        #expect(FolderPhotos.date("    :  :     :  :  ", offset: nil) == nil)
        #expect(FolderPhotos.date("2025:07:03 14:05:00", offset: "   :  ") == day(2025, 7, 3, 14, 5))
        #expect(FolderPhotos.date("2025:07:03 01:00:00", offset: "-03:30") == west)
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
