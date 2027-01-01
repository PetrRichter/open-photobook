import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// A July of twelve photos without a picture. When faces are to be looked for, the answer waits until the test lets it go on.
private final class StuckLibrary: PhotoLibrary, @unchecked Sendable {
    private let lock = NSLock()
    private var stuck = true, now = 0, most = 0, asked: [String] = []
    /// The photos in which something was looked for, and how many at a time.
    var looks: (photos: [String], most: Int) { lock.withLock { (asked, most) } }
    func goOn() { lock.withLock { stuck = false } }
    /// What faces are looked for in; without it no picture can be had.
    var picture: CGImage?

    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [Album(id: "2025", name: "2025", children: [Album(id: "7", name: "7-July", children: [Album(id: "trip", name: "Trip", children: nil)])])] }
    func photos(in album: String?) async -> [Photo] {
        (0..<12).map { Photo(id: "p\($0)", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_751_360_400 + Double($0) * 600)) }
    }
    func photos(from: Date, to: Date) async -> [Photo] { [] }
    func years() async -> [Int] { [] }
    func image(_ id: String, pixels: Int) async throws -> CGImage {
        if pixels == BookModel.lookPixels {
            lock.withLock { asked.append(id); now += 1; most = max(most, now) }
            repeat { try? await Task.sleep(for: .milliseconds(10)) } while !Task.isCancelled && lock.withLock { stuck }
            lock.withLock { now -= 1 }
            if let picture { return picture }
        }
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

/// Crops get better by the way. Nobody waits for it.
@MainActor @Suite struct CropsByTheWay {
    /// At most 10 s.
    private func until(_ isDone: () -> Bool) async -> Bool {
        for _ in 0..<1000 { if isDone() { return true }; try? await Task.sleep(for: .milliseconds(10)) }
        return isDone()
    }

    @Test func aFillIsDoneAndAtRestBeforeAnyPhotoWasLookedAt() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), library = StuckLibrary()
        defer { library.goOn(); try? FileManager.default.removeItem(at: folder) }
        let model = BookModel(library: library, store: BookStore(folder: folder), layouter: TreeLayouter())
        await model.start()
        model.fill(7)
        #expect(await until { !model.isFilling(7) && !model.isArranging })
        let filled = model.year, front = try #require(filled.cover.front)
        #expect(!filled.pages.isEmpty && filled.pages.allSatisfy { !$0.needsLayout } && front.subject == nil && model.canUndo && model.canExport)
        // Only the cover crops its photo.
        #expect(await until { !library.looks.photos.isEmpty })
        #expect(library.looks.photos == [front.photo.id] && model.isLooking && !model.isArranging)

        // A ready-made layout at the same time: its photos wait in line, the page does not.
        let page = try #require(filled.pages.first { $0.placed.count > 2 })
        let arranged = try #require(LayoutTemplate.all(for: page.placed.count).map { page.arranged($0) }.first { $0.placed.filter(\.isCropped).count > 2 })
        model.edit { $0.put(arranged); return [] }
        #expect(!model.isArranging && model.year.page(page.id) == arranged && library.looks.photos.count == 1)
        let before = model.year
        library.goOn()
        #expect(await until { !model.isLooking })
        #expect(Set(library.looks.photos) == Set(arranged.placed.filter(\.isCropped).map(\.id) + [front.photo.id]))
        #expect(library.looks.photos.count == Set(library.looks.photos).count && library.looks.most <= 2, "each once, no more than two at a time")
        #expect(model.year == before, "nothing was found, so nothing changed")
        model.undo()
        #expect(model.year == filled, "and it was no step of its own")
    }

    /// The whole way: a face is found, the cover crops around it and is saved so, and no undo step knows of it.
    @Test func whatIsFoundGoesIntoTheBookAndIsNoStep() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), library = StuckLibrary(), store = BookStore(folder: folder)
        defer { library.goOn(); try? FileManager.default.removeItem(at: folder) }
        let context = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        library.picture = try #require(context?.makeImage())
        let model = BookModel(library: library, store: store, layouter: TreeLayouter()), face = PhotoSubject(x: 0, y: 0.3, width: 0.1, height: 0.2, hasFaces: true)
        model.finds = { $0.width == 40 ? face : nil }
        await model.start()
        model.fill(7)
        #expect(await until { !library.looks.photos.isEmpty && !model.isArranging })
        func shown() -> Focus? { model.year.cover.placed(.front, on: model.year.sheet)?.shown }
        let title = model.year.cover.title
        #expect(model.year.cover.front != nil && shown() == nil, "until then its middle")
        model.edit { $0.cover.title = "By hand"; return [] }

        library.goOn()
        #expect(await until { !model.isLooking })
        #expect(model.year.cover.front?.subject == face && shown()?.x == 0, "the crop goes to the face at the left edge")
        #expect(model.year.cover.title == "By hand" && model.canUndo && !model.canRedo)
        #expect(store.load(year: 2025) == model.year, "it is saved")
        model.undo()
        #expect(model.year.cover.title == title, "one undo takes back what the person did last")
        #expect(model.year.cover.front?.subject == face && shown()?.x == 0, "and what was found stays")
        #expect(store.load(year: 2025) == model.year)
    }
}
