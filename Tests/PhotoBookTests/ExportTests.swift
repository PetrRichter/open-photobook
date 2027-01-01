import BookCore
import CoreGraphics
import Foundation
import PDFKit
@testable import PhotoBook
import Testing

/// Five photos of July, all the same small picture, which can be made to wait.
private final class PrintLibrary: PhotoLibrary, @unchecked Sendable {
    static let photos = (0..<5).map { Photo(id: "p\($0)", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_751_360_400 + Double($0) * 600)) }
    private let lock = NSLock()
    private var held = false, count = 0
    var isHeld: Bool { get { lock.withLock { held } } set { lock.withLock { held = newValue } } }
    /// How often a picture for a file was asked for.
    var asked: Int { lock.withLock { count } }

    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [Album(id: "2025", name: "2025", children: [Album(id: "7", name: "7-July", children: [Album(id: "trip", name: "Trip", children: nil)])])] }
    func photos(in album: String?) async -> [Photo] { Self.photos }
    func photos(from: Date, to: Date) async -> [Photo] { [] }
    func years() async -> [Int] { [] }
    func image(_ id: String, pixels: Int) async throws -> CGImage {
        lock.withLock { count += 1 }
        while isHeld { try await Task.sleep(for: .milliseconds(5)) }
        let context = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        return try #require(context?.makeImage())
    }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

/// What the app hands to the file writers, read back from its files. How the files are written is tested in BookCoreTests.
@MainActor @Suite(.serialized, .timeLimit(.minutes(5))) struct FilesOfTheOpenBook {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), library = PrintLibrary()
    private var files: URL { folder.appending(path: "For the printer") }

    /// A title, a page that still waits for its layout, an empty one, and page numbers.
    private func open(_ product: PrintProduct) async -> BookModel {
        let model = BookModel(library: library, store: BookStore(folder: folder.appending(path: "Books")), layouter: Grid())
        model.finds = { _ in nil }
        await model.start()
        model.edit { $0.choose(product) }
        var july = MonthBook(year: 2025, month: 7)
        july.pages = [Page(title: "By the lake", photos: Array(PrintLibrary.photos.prefix(1))), Page(photos: Array(PrintLibrary.photos.suffix(4))), Page(title: "The end")]
        model.edit { year in
            year.put(july); year.setPageNumbers(true); year.cover.title = "Outside"
            return []  // nobody has asked for the layouts yet
        }
        return model
    }
    /// At most 30 s.
    private func until(_ isDone: () -> Bool) async -> Bool {
        for _ in 0..<3000 { if isDone() { return true }; try? await Task.sleep(for: .milliseconds(10)) }
        return isDone()
    }
    private func size(_ page: PDFPage) -> [Double] {
        let box = page.bounds(for: .mediaBox)
        return [Double(box.width), Double(box.height)].map { (points: Double) -> Double in let mm = points * 25.4 / 72; return (mm * 10).rounded() / 10 }
    }
    private func words(_ page: PDFPage) -> String { (page.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    /// All digits in order. No title here has any, so they are the page numbers.
    private func digits(_ page: PDFPage) -> String { String((page.string ?? "").filter(\.isNumber).sorted()) }

    @Test func doublePagesAndTheCover() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = await open(.saal28)
        #expect(model.year.pages.contains(where: \.needsLayout) && model.canExport)
        model.export(to: files)
        #expect(model.exporting != nil && !model.canExport)
        #expect(await until { model.exporting == nil })
        #expect(model.problem == nil && !model.year.pages.contains(where: \.needsLayout))
        #expect(model.saved.map(\.lastPathComponent) == ["2025 pages.pdf", "2025 cover.pdf"])
        try #require(model.saved.count == 2)
        let pages = try #require(PDFDocument(url: model.saved[0])), cover = try #require(PDFDocument(url: model.saved[1]))
        #expect(pages.pageCount == 2 && cover.pageCount == 1)
        let first = try #require(pages.page(at: 0)), second = try #require(pages.page(at: 1)), number = model.year.firstNumber
        #expect(size(first) == [546, 276] && size(second) == [546, 276])
        #expect(words(first).contains("By the lake"), "\(words(first))")
        #expect(digits(first) == "\(number)\(number + 1)", "\(words(first))")
        #expect(words(second).contains("The end") && digits(second) == "\(number + 2)", "none on the empty page: \(words(second))")
        #expect(cover.page(at: 0).map(words)?.contains("Outside") == true)
    }

    @Test func singlePagesOfAnotherPrinter() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = await open(.ceweXL)
        model.export(to: files)
        #expect(await until { model.exporting == nil })
        #expect(model.problem == nil)
        try #require(model.saved.count == 2)
        let pages = try #require(PDFDocument(url: model.saved[0])), number = model.year.firstNumber
        #expect(pages.pageCount == 6, "an empty one before and after")
        let all = (0..<pages.pageCount).compactMap { pages.page(at: $0) }
        try #require(all.count == 6)
        #expect(all.allSatisfy { size($0) == [293, 296] })
        #expect(words(all[0]).isEmpty && words(all[5]).isEmpty && words(all[1]).contains("lake"))
        #expect(digits(all[1]) == "\(number)" && digits(all[2]) == "\(number + 1)", "\(words(all[1])), \(words(all[2]))")
    }

    @Test func aProofIsOneFile() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = await open(.ceweXL), url = folder.appending(path: "proof.pdf")
        model.exportProof(to: url)
        #expect(await until { model.exporting == nil })
        #expect(model.problem == nil && model.proof == url && model.saved.isEmpty)
        let file = try #require(PDFDocument(url: url))
        #expect(file.pageCount == 4, "the front, two double pages, the back")
        #expect(file.page(at: 0).map(words)?.contains("Outside") == true && file.page(at: 1).map(words)?.contains("lake") == true)
    }

    @Test func stoppedHalfwayThereIsNoFileAndNoMessage() async throws {
        defer { library.isHeld = false; try? FileManager.default.removeItem(at: folder) }
        let model = await open(.saal28)
        #expect(await until { !model.isLooking })
        let before = library.asked
        library.isHeld = true
        model.export(to: files)
        #expect(await until { library.asked > before })
        model.cancelExport()
        #expect(await until { model.exporting == nil })
        let left = (try? FileManager.default.contentsOfDirectory(atPath: files.path)) ?? []  // a folder that was made for the files goes with them
        #expect(model.problem == nil && model.saved.isEmpty && left.isEmpty, "\(left)")
        library.isHeld = false
        model.export(to: files)
        #expect(await until { model.exporting == nil })
        #expect(model.saved.count == 2 && model.canExport, "and it can be done again")
    }
}
