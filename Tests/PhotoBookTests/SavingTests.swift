import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// Photos that come at once, after a few tries, or never.
private final class ShakyLibrary: PhotoLibrary, @unchecked Sendable {
    private let lock = NSLock(), picture: CGImage
    private var asked: [String: Int] = [:]
    /// How often a photo fails before it comes.
    var fails: [String: Int] = [:], gone: Set<String> = []
    init(_ picture: CGImage) { self.picture = picture }
    func tries(_ id: String) -> Int { lock.withLock { asked[id] ?? 0 } }

    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [] }
    func photos(in album: String?) async -> [Photo] { [] }
    func photos(from: Date, to: Date) async -> [Photo] { [] }
    func years() async -> [Int] { [] }
    func image(_ id: String, pixels: Int) async throws -> CGImage {
        if pixels == BookModel.lookPixels { return picture }  // only looked at for faces
        let tries = lock.withLock { () -> Int in asked[id, default: 0] += 1; return asked[id]! }
        if gone.contains(id) || tries <= fails[id] ?? 0 { throw LibraryError(errorDescription: "The line is dead") }
        return picture
    }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { ids.intersection(gone) }
}

/// The two files for the printer come to their place together or not at all, and a failure says where it was.
@MainActor @Suite struct Saving {
    static func photo(_ id: String) -> Photo { Photo(id: id, width: 4000, height: 3000, date: .distantPast) }
    static func picture() -> CGImage {
        CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    }
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    var goal: URL { folder.appending(path: "For printing") }

    /// A July of two pages with a photo each; a third one is on the cover only.
    private func book() async -> (model: BookModel, library: ShakyLibrary) {
        let library = ShakyLibrary(Self.picture()), model = BookModel(library: library, store: BookStore(folder: folder.appending(path: "Books")), layouter: TreeLayouter())
        model.patience = .milliseconds(1)
        await model.start()
        var month = MonthBook(year: model.year.year, month: 7)
        for id in ["left", "right"] {
            var page = Page(photos: [Self.photo(id)])
            page.template = LayoutTemplate.all(for: 1)[0].id
            page.fitAtOnce()
            month.pages.append(page)
        }
        model.edit { $0.put(month); $0.cover.setPhoto(Self.photo("cover"), on: .front); return [] }
        return (model, library)
    }
    private func done(_ model: BookModel) async { while model.exporting != nil { try? await Task.sleep(for: .milliseconds(5)) } }
    private func files() -> [String: Data] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: goal.path)) ?? []
        return Dictionary(uniqueKeysWithValues: names.compactMap { name in (try? Data(contentsOf: goal.appending(path: name))).map { (name, $0) } })
    }

    @Test func aFailureAtTheCoverLeavesTheOldFilesAsTheyWere() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (model, library) = await book()
        model.export(to: goal); await done(model)
        let old = files()
        #expect(model.saved.count == 2 && Set(model.saved.map(\.lastPathComponent)) == Set(old.keys) && model.problem == nil)
        #expect(model.saved.first?.lastPathComponent == "\(model.year.fileName) pages.pdf")
        model.edit { $0.cover.title = "Another title"; return [] }
        library.fails["cover"] = 99
        model.export(to: goal); await done(model)
        #expect(model.saved.isEmpty && files() == old, "no new pages beside the old cover")
        let problem = try #require(model.problem)
        #expect(problem.contains("Front of the cover") && problem.contains("The line is dead") && problem.contains("Nothing was saved"), "\(problem)")
    }

    @Test func aFolderThatWasOnlyMadeForTheFilesGoesAgain() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (model, library) = await book()
        library.fails["cover"] = 99
        model.export(to: goal); await done(model)
        #expect(!FileManager.default.fileExists(atPath: goal.path) && model.problem != nil)
    }

    @Test func aPhotoThatFailsOnceIsAskedForAgain() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (model, library) = await book()
        library.fails = ["left": 2, "right": 1]
        model.export(to: goal); await done(model)
        #expect(model.saved.count == 2 && model.problem == nil && library.tries("left") == 3 && library.tries("right") == 2)
        library.fails["right"] = 99
        let before = library.tries("right")
        model.exportProof(to: folder.appending(path: "proof.pdf")); await done(model)
        #expect(model.proof == nil && library.tries("right") == before + 3)
        #expect(model.problem?.contains("page 2") == true && model.problem?.contains("iCloud") == true, "\(model.problem ?? "")")
    }

    @Test func aPhotoThatIsGoneIsNamedAtOnce() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (model, library) = await book()
        library.gone = ["left"]
        model.export(to: goal); await done(model)
        #expect(library.tries("left") == 1, "it will not come back by waiting")
        #expect(model.saved.isEmpty && model.problem?.contains("page 1") == true && model.problem?.contains("no longer there") == true, "\(model.problem ?? "")")
    }

    @Test func theFilesAreOldAsSoonAsTheBookChanges() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (model, _) = await book()
        #expect(!model.isWrittenOld)
        model.export(to: goal); await done(model)
        #expect(!model.isWrittenOld && model.written?.pages.count == 2)
        model.edit { $0.choose(.ceweSquare) }
        #expect(model.isWrittenOld && model.written?.cover.format.product == .saal28, "the panel names what the files are made for")
        model.undo()
        #expect(!model.isWrittenOld)
    }

    /// "How to Order" can be read long after saving: it must not send old files to the printer.
    @Test func howToOrderKnowsOldFiles() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (model, _) = await book()
        #expect(OrderState(model).isRefused && !OrderState(model).isReady, "two pages are no book")
        model.edit { year in year.edit(month: 7) { month in while month.pages.count < 26 { month.addPage(after: nil) } }; return [] }
        #expect(OrderState(model).isReady && !OrderState(model).savesAgain, "nothing was saved yet, so nothing is old")
        model.export(to: goal); await done(model)
        #expect(model.saved.count == 2 && OrderState(model).isReady && OrderState(model).hasFiles)
        model.edit { $0.cover.title = "Another title"; return [] }
        var state = OrderState(model)
        #expect(state.savesAgain && !state.hasFiles && !state.isReady)
        model.edit { $0.choose(.ceweXL) }
        state = OrderState(model)
        #expect(state.isRefused && state.isOld && !state.savesAgain && !state.hasFiles, "26 pages are none of CEWE's: that comes first")
        model.undo(); model.undo()
        #expect(OrderState(model).isReady && OrderState(model).hasFiles)
    }
}
