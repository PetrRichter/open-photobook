import AppKit
import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// A year with a July folder, two albums that share a photo, and photos of 2023 that are in no album.
private final class TripLibrary: PhotoLibrary, @unchecked Sendable {
    static func photo(_ id: String, _ year: Int, _ month: Int, _ day: Int) -> Photo {
        Photo(id: id, width: 4, height: 3, date: Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12))!)
    }
    let photos = [
        "lake": [photo("l1", 2025, 7, 1), photo("l2", 2025, 7, 2), photo("both", 2025, 7, 3)], "sea": [photo("both", 2025, 7, 3), photo("s1", 2025, 7, 4)],
        "none": [photo("n1", 2023, 3, 1), photo("n2", 2023, 5, 1), photo("n3", 2023, 5, 31)],
    ]
    func authorize() async -> Bool { true }
    func albums() async -> [Album] {
        [Album(id: "2025", name: "2025", children: [Album(id: "7", name: "7-July", children: [Album(id: "lake", name: "Lake", children: nil), Album(id: "sea", name: "Sea", children: nil)])])]
    }
    /// The next listing waits until `isHeld` is false again.
    var isHeld = false, holdsNext = false
    func photos(in album: String?) async -> [Photo] {
        if holdsNext { holdsNext = false; isHeld = true; while !Task.isCancelled, isHeld { try? await Task.sleep(for: .milliseconds(5)) } }
        return album.map { photos[$0] ?? [] } ?? photos.values.flatMap { $0 }
    }
    func photos(from: Date, to: Date) async -> [Photo] { photos.values.flatMap { $0 }.filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] { [2023, 2025] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

@MainActor private final class Desk {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), model: BookModel, store: BookStore, library = TripLibrary()
    init() async {
        store = BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) }
        model = BookModel(library: library, store: store, layouter: Grid())
        await model.start()
        await model.open(2025)
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func makeTrip() async -> Int {
        let number = model.make("Trip", [OwnBook.Chapter(name: "Lake", album: "lake"), OwnBook.Chapter(name: "Sea", album: "sea")])!
        await model.open(number)
        return number
    }
}

/// A wait that never ends stops here, not when the whole run is given up. Not sooner: at GitHub a test takes 90 s when all others want the main actor too.
@MainActor @Suite(.serialized, .timeLimit(.minutes(5))) struct OwnBooksInTheApp {
    @Test func booksFromAnotherFolderAppearAtOnce() async throws {
        let desk = await Desk(), model = desk.model, other = await Desk(), trip = await other.makeTrip()
        other.model.edit { $0.cover.subtitle = "Theirs"; return [] }
        await other.model.open(2025); other.model.edit { $0.cover.title = "Their year"; return [] }
        try other.store.save(Cover(year: 2019, months: []))
        model.edit { $0.cover.title = "Mine"; return [] }

        let found = model.books(in: other.folder).books
        #expect(found.map(\.name) == ["2025", "2019", "Trip"] && found.map(\.state) == [.differs, .new, .new])
        #expect(model.bring(found.filter { $0.state == .new }) == 2019)
        #expect(model.year.cover.title == "Mine" && model.canUndo && model.years == [2025, 2023, 2019] && model.books.map(\.number) == [trip])
        #expect(model.bring(found.filter { $0.state == .differs }) == 2025)
        #expect(model.year.cover.title == "Their year" && !model.canUndo, "the open book is the new one, and undo knows nothing of the old")
        #expect(model.loose[7]?.count == 4)
        model.edit { $0.cover.subtitle = "Now"; return [] }
        #expect(desk.store.load(year: 2025).cover.title == "Their year", "an old copy never wins")
        await model.open(trip)
        #expect(model.year.cover.subtitle == "Theirs" && model.loose[1]?.count == 3)
    }

    @Test func theSpineGoesAlongWithATitleTypedOnTheCover() async {
        let desk = await Desk(), model = desk.model
        _ = await desk.makeTrip()
        let stage = Stage(model: model), tools = Tools(model: model, stage: stage)
        stage.view.setFrameSize(CGSize(width: 1440, height: 900))
        tools.start(); stage.refresh()
        tools.type(.coverTitle); tools.typed("Our Trip"); tools.endTyping()
        #expect(model.year.cover.title == "Our Trip" && model.year.cover.spine == "Our Trip")
        model.undo()
        #expect(model.year.cover.title == "Trip" && model.year.cover.spine == "Trip", "one step takes both back")
        tools.keep(.words(.coverTitle, "Alps"))
        #expect(model.year.cover.title == "Alps" && model.year.cover.spine == "Alps", "also when it was suggested")
    }

    @Test func aYearWithoutMonthFoldersComesFromTheLibrary() async {
        let desk = await Desk(), model = desk.model
        #expect(model.years == [2025, 2023])
        #expect(model.loose[7]?.count == 4 && model.loose.count == 1, "what lies in a month folder does not come by date again")
        await model.open(2023)
        #expect(model.loose.mapValues { $0.map(\.id) } == [3: ["n1"], 5: ["n2", "n3"]])
        #expect(model.canFill(5) && !model.canFill(4))
        model.fill(5)
        while !Task.isCancelled, model.isFilling(5) { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(model.year.month(5)?.pages.first?.title == "May 2023" && model.year.pages.flatMap(\.placed).count == 2)
    }

    @Test func aBookOfAlbumsIsFilledAndSaved() async throws {
        let desk = await Desk(), model = desk.model, number = await desk.makeTrip()
        #expect(model.year.title == "Trip" && model.year.cover.title == "Trip" && model.books.map(\.number) == [number] && model.years == [2025, 2023])
        #expect(model.loose.mapValues { $0.map(\.id) } == [1: ["l1", "l2", "both"], 2: ["s1"]], "a photo two albums share is there once")
        model.fill(2)
        while !Task.isCancelled, model.isFilling(2) { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(model.loose[1]?.map(\.id) == ["l1", "l2"], "and goes to the chapter that is filled first")
        model.fill(1)
        while !Task.isCancelled, model.isFilling(1) || model.isArranging { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(Set(model.year.pages.flatMap(\.placed).map(\.id)) == ["l1", "l2", "both", "s1"])
        #expect(desk.store.load(year: number, own: model.year.own) == model.year)
        #expect(desk.store.saved().isEmpty, "no year was touched")
    }

    @Test func changingBetweenAYearAndABookKeepsBoth() async {
        let desk = await Desk(), model = desk.model
        model.edit { $0.cover.title = "Year"; return [] }
        let number = await desk.makeTrip()
        model.edit { $0.cover.subtitle = "Book"; return [] }
        await model.open(2025)
        #expect(model.year.own == nil && model.year.cover.title == "Year" && model.canUndo && model.loose[7]?.count == 4)
        model.edit { $0.cover.title = "Newer"; return [] }
        await model.open(number)
        #expect(model.year.title == "Trip" && model.year.cover.subtitle == "Book" && model.canUndo)
        model.edit { $0.rename(to: "Alps"); return [] }
        #expect(model.books.map(\.name) == ["Alps"])
        await model.open(2025)
        #expect(model.year.cover.title == "Newer")
        await model.open(number)
        #expect(model.year.title == "Alps" && model.year.cover.title == "Alps")
        model.undo()
        #expect(model.books.map(\.name) == ["Trip"] && desk.store.ownBooks().books.map(\.name) == ["Trip"])
        #expect(desk.store.load(year: 2025).cover.title == "Newer")
    }

    @Test func aDeletedBookComesBackAsItWas() async throws {
        let desk = await Desk(), model = desk.model, number = await desk.makeTrip()
        // A change that could not be saved must come back too.
        let file = desk.folder.appending(path: "Book \(number)/\(number) cover.json")
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        model.edit { $0.cover.subtitle = "Not saved"; return [] }
        #expect(model.problem != nil)
        await model.delete()
        #expect(model.year.year == 2025 && model.books.isEmpty && desk.store.ownBooks().books.isEmpty && model.canBringBack?.name == "Trip")
        model.edit { $0.cover.title = "Year"; return [] }
        #expect(desk.store.ownBooks().unreadable.isEmpty && desk.store.ownBooks().books.isEmpty, "saving the year does not write the deleted book again")
        #expect(model.bringBack() == number && model.canBringBack == nil)
        try FileManager.default.removeItem(at: file)
        await model.open(number)
        #expect(model.year.cover.subtitle == "Not saved" && model.canUndo && model.books.map(\.name) == ["Trip"])
        model.edit { $0.cover.text = "x"; return [] }
        #expect(try desk.store.cover(year: number)?.subtitle == "Not saved")
        await model.open(2025)
        #expect(model.year.cover.title == "Year" && !model.canDelete, "a year cannot be deleted")
        await model.delete()
        #expect(model.year.year == 2025)
    }

    /// Clicked twice while it is slow, then deleted: the second click must not open it again.
    @Test func aBookDeletedWhileItOpensStaysDeleted() async throws {
        let desk = await Desk(), model = desk.model
        let number = try #require(model.make("Trip", [OwnBook.Chapter(name: "Lake", album: "lake")]))
        desk.library.holdsNext = true
        let second = Task { await model.open(number) }
        while !Task.isCancelled, !desk.library.isHeld { try? await Task.sleep(for: .milliseconds(5)) }
        await model.open(number)
        await model.delete()
        desk.library.isHeld = false
        await second.value
        #expect(model.year.year == 2025)
        model.edit { $0.cover.title = "Year"; return [] }
        #expect(desk.store.ownBooks().books.isEmpty)
    }

    @Test func theSheetMakesABook() async {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), shelf = stage.shelf
        Self.stages.append(stage)
        shelf.open()
        await shelf.count()
        #expect(shelf.isOpen && !shelf.canMake)
        let july = model.folders[0].children![0]
        shelf.pick(july); await shelf.count()
        #expect(shelf.hasAll(model.folders[0]) && shelf.plan?.name == "2025" && shelf.plan?.chapters.map(\.name) == ["Lake", "Sea"] && shelf.plan?.photos == 4)
        shelf.pick(july.children![1]); await shelf.count()
        #expect(shelf.has(july) && !shelf.hasAll(july) && shelf.plan?.name == "Lake" && shelf.plan?.chapters.map(\.name) == ["1 July", "2 July", "3 July"])
        shelf.kind = .dates
        shelf.to = TripLibrary.photo("", 2023, 3, 1).date; shelf.from = TripLibrary.photo("", 2023, 5, 31).date
        await shelf.count()
        #expect(shelf.plan?.name == "1 March – 31 May 2023" && shelf.plan?.photos == 3, "whole days, in whichever order they are given")
        shelf.make()
        while !Task.isCancelled, model.year.own == nil { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(model.year.title == "1 March – 31 May 2023" && model.loose.count == 3 && !shelf.isOpen)
        #expect(Calendar.current.isDateInToday(shelf.to) && shelf.from < shelf.to && shelf.from > .now.addingTimeInterval(-9 * 86_400), "the next book does not begin with these days")
    }

    /// The print check looks through a book in the background, and needs its stage until it is done.
    private static var stages: [Stage] = []
    @Test func aNewBookHasTheChosenShape() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), shelf = stage.shelf
        Self.stages.append(stage)
        func make(_ shape: PrintProduct.Shape) async throws -> Int {
            shelf.open(); shelf.pick(model.folders[0].children![0]); shelf.shape = shape
            await shelf.count(); shelf.make()
            let before = model.year.year
            while model.year.year == before { try await Task.sleep(for: .milliseconds(5)) }
            return model.year.year
        }
        let square = try await make(.square)
        #expect(try model.year.cover.product == nil && model.year.cover.leavesPrinterOpen && desk.store.cover(year: square)?.front?.photo.id == "l1", "the photo from the form is on its cover")

        let tall = try await make(.portrait)
        #expect(tall != square && model.year.cover.format.product == .saal21x28 && model.year.cover.leavesPrinterOpen && !model.canUndo && shelf.shape == .square)
        #expect(desk.store.load(year: tall, own: model.year.own) == model.year)
        model.fill(1)
        while model.isFilling(1) || model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!model.year.pages.isEmpty && model.year.pages.allSatisfy { $0.height == model.year.pageHeight && !$0.needsLayout })
        #expect(model.year.cover.front?.photo.id == "l1", "the first fill leaves the cover as it was seen")
    }

    @Test func aNewBookStartsFromWhatCanBePrinted() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), shelf = stage.shelf
        Self.stages.append(stage)
        let name = UUID().uuidString, settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        shelf.settings = settings
        #expect(shelf.size == nil && shelf.product == .saal28, "nothing is decided")
        shelf.open(); shelf.pick(model.folders[0].children![0]); await shelf.count()
        let plan = shelf.plan
        shelf.chooseSize(); #expect(shelf.isChoosingSize)
        shelf.choose(.ceweXL)
        #expect(!shelf.isChoosingSize && shelf.shape == .square && shelf.product == .ceweXL && shelf.draft.cover.format == PrintFormat(.ceweXL))
        await shelf.count(); #expect(shelf.plan?.choice == plan?.choice && shelf.canMake)
        shelf.choose(.landscape)
        #expect(shelf.size == .ceweLandscape, "the same printer's book of another shape")
        shelf.choose(.square); #expect(shelf.size == .ceweXL, "and back to the size it was")
        shelf.choose(.ceweSquare); shelf.choose(.portrait); shelf.choose(.square); #expect(shelf.size == .ceweSquare)
        shelf.decideLater(.portrait)
        #expect(shelf.size == nil && shelf.product == .saal21x28)
        shelf.length = 26; await shelf.countWish()
        #expect(shelf.likely == Likely(pages: 6, left: 0), "three days of one photo each do not come to it")
        shelf.choose(.ceweLandscape); shelf.make()
        while model.year.own == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.year.cover.length == 26 && shelf.length == nil)
        #expect(model.year.cover.format == PrintFormat(.ceweLandscape) && !model.year.cover.leavesPrinterOpen && !model.canUndo && shelf.size == nil && shelf.shape == .square)
        #expect(desk.store.load(year: model.year.year, own: model.year.own) == model.year, "with CEWE's own height, also after a new start")
        model.fill(1)
        while model.isFilling(1) || model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.year.pages.allSatisfy { abs($0.tall - 205) < 1e-9 && !$0.needsLayout })
        shelf.open()
        #expect(shelf.size == .ceweLandscape && shelf.shape == .landscape, "the next one begins like the last")
        shelf.close()
    }

    @Test func aPrinterCanBeLeftOpenAndChosen() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), print = stage.desk
        Self.stages.append(stage)
        #expect(print.lacksPrinter && print.product == .saal28)
        print.pick(.saal28)
        #expect(!print.lacksPrinter && model.canUndo && model.year.cover.product == nil, "Saal's first size is a choice like any other")
        print.choose(.saal28x19, forNow: true)
        #expect(print.lacksPrinter && print.product == .saal28x19)
        print.choose(.portrait)
        #expect(print.lacksPrinter && print.product == .saal21x28, "another shape decides nothing")
        print.pick(.saal21x28)
        #expect(!print.lacksPrinter)
        let before = model.year
        print.pick(.saal21x28)
        #expect(model.year == before)
    }

    @Test func afterAQuestionTheBookFromBeforeOpensAgain() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), shelf = stage.shelf
        Self.stages.append(stage)
        _ = await desk.makeTrip()
        let trip = try #require(model.year.own)
        await model.open(2025)
        func until(_ isDone: () -> Bool) async throws { while !isDone() { try await Task.sleep(for: .milliseconds(5)) } }
        shelf.ask(toRename: trip); try await until { shelf.isRenaming }
        #expect(model.year.year == trip.number && shelf.newName == "Trip")
        shelf.newName = "  "; #expect(shelf.lacksName)
        shelf.isRenaming = false; shelf.goHome(); try await until { model.year.year == 2025 }
        #expect(model.books.map(\.name) == ["Trip"])

        shelf.ask(toRename: trip); try await until { shelf.isRenaming }
        shelf.newName = "Alps"; shelf.isRenaming = false; shelf.rename(); try await until { model.year.year == 2025 }
        #expect(model.books.map(\.name) == ["Alps"])

        await model.open(2023)
        shelf.ask(toDelete: trip); try await until { shelf.isDeleting }
        shelf.isDeleting = false; shelf.delete(); try await until { model.books.isEmpty }
        #expect(model.year.year == 2023, "not the newest year")
    }

    @Test func theShelfFoldsAwayWhenBooksWereBroughtIn() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), shelf = stage.shelf
        Self.stages.append(stage)
        shelf.toggle(); #expect(shelf.isOpen)
        let other = BookStore(folder: desk.folder.appending(path: "Other/PhotoBook")) { try FileManager.default.removeItem(at: $0) }
        try other.save(Cover(year: 2019, months: []))
        shelf.bringIn(from: other.folder)
        while model.year.year != 2019 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!shelf.isOpen, "it would show the years from before")
    }

    @Test func chaptersAreAddedInTheShelf() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), shelf = stage.shelf
        Self.stages.append(stage)
        let number = try #require(model.make("Trip", [OwnBook.Chapter(name: "Sea", album: "sea")]))
        await model.open(number)
        shelf.showChapters()
        #expect(shelf.isOpen && shelf.showsChapters)
        shelf.addChapters()
        #expect(shelf.use == .newChapters && shelf.kind == .albums && shelf.picked.isEmpty && !shelf.hasForm)
        let july = model.folders[0].children![0]
        let lake = july.children![0], sea = july.children![1]
        #expect(shelf.isChapter(sea) && !shelf.isChapter(lake) && !shelf.isChapter(july))
        shelf.pick(sea); await shelf.count()
        #expect(shelf.plan?.chapters.map(\.name) == ["Sea"] && shelf.plan?.photos == 0, "its photos are in the book already")
        #expect(shelf.isAllTaken && !shelf.canMake, "a chapter without photos would be seen nowhere")
        shelf.usePhotos(); #expect(model.year.numbers == 1...1 && shelf.use == .newChapters)
        shelf.pick(sea); shelf.pick(lake); await shelf.count()
        #expect(shelf.plan?.chapters.map(\.name) == ["Lake"], "one album is one chapter beside others")
        #expect(shelf.plan?.photos == 2, "the third is also in the album of the first chapter")
        #expect(shelf.canMake && !shelf.isAllTaken)
        shelf.usePhotos()
        #expect(shelf.showsChapters && model.year.own?.chapters.map(\.name) == ["Sea", "Lake"] && model.canUndo)

        shelf.choosePhotos(for: 1); shelf.pick(july)
        #expect(shelf.takesOne && shelf.picked.isEmpty, "a chapter takes one album, not a folder")
        shelf.kind = .dates; shelf.from = TripLibrary.photo("", 2023, 3, 1).date; shelf.to = TripLibrary.photo("", 2023, 5, 31).date
        await shelf.count()
        #expect(shelf.plan?.chapters.count == 1 && shelf.plan?.photos == 3)
        shelf.usePhotos()
        #expect(model.year.name(1) == "Sea" && model.year.own?.chapters[0].album == nil)
        shelf.ask(toRenameChapter: 2); shelf.newName = "The Lake"; shelf.renameChapter()
        #expect(model.year.name(2) == "The Lake")
        shelf.close()
        while model.loose[1]?.count != 3 { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func albumsAreFoundInsideClosedFolders() {
        func album(_ name: String, _ children: [Album]? = nil) -> Album { Album(id: name, name: name, children: children) }
        let all = [album("2025", [album("7-July", [album("Lake"), album("Sea")]), album("Černá hora")]), album("Lakeside")]
        func rows(_ words: String, _ open: Set<String> = []) -> [String] {
            rowsInSight(all, words, name: \.name, inside: { $0.children ?? [] }, isUnfolded: { open.contains($0.id) }).map { "\($0.depth) \($0.item.name)" }
        }
        #expect(rows("") == ["0 2025", "0 Lakeside"] && rows("", ["2025"]) == ["0 2025", "1 7-July", "1 Černá hora", "0 Lakeside"])
        #expect(rows("lake") == ["0 2025", "1 7-July", "2 Lake", "0 Lakeside"])
        #expect(rows("cerna") == ["0 2025", "1 Černá hora"] && rows("july") == ["0 2025", "1 7-July"] && rows("x").isEmpty)
    }

    @Test func aYearGetsItsSizeBeforeItsFirstPage() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), print = stage.desk
        Self.stages.append(stage)
        #expect(model.year.own == nil && model.year.pages.isEmpty)
        print.toggleSizes(); print.pick(.ceweCompact)
        #expect(print.panel == .sizes && print.product == .ceweCompact && model.canUndo, "the list stays: there are no pages to check yet")
        model.fill(7)
        while model.isFilling(7) || model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!model.year.pages.isEmpty && model.year.pages.allSatisfy { $0.height == model.year.pageHeight && !$0.needsLayout })
        print.pick(.ceweSquare)
        #expect(print.panel == .problems && print.product == .ceweSquare)
    }

    @Test func monthsWithoutPagesAreNamedBeforeSaving() async throws {
        let desk = await Desk(), model = desk.model
        await model.open(2023)
        let stage = Stage(model: model), print = stage.desk
        Self.stages.append(stage)
        model.fill(3)
        while model.isFilling(3) || model.isArranging || print.problems.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.empty == [5], "May has photos and no pages")
        for problem in print.worthALook { print.accept(problem) }
        #expect(print.worthALook.isEmpty && print.hasNews, "nothing else is left to look at")
        print.toggle()
        #expect(print.panel == .problems && !print.hasNews, "it is said once")
        #expect(PrintPanel.missing(11, ofOwnBook: false).hasPrefix("11 months") && PrintPanel.missing(2, ofOwnBook: true).hasPrefix("2 chapters"))
    }

    @Test func theNumberOfPagesToOrderCountsTheEmptyOnes() {
        #expect(PrintPanel.count(.ceweXL, pages: 32) == "Number of pages: 34 (your 32 and an empty one at each end)")
        #expect(PrintPanel.count(.saal28, pages: 26) == "Number of pages: 26", "Saal's file has none")
    }

    @Test func sizesTypedLongAgoAreLeftBehindByChoosingAgain() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), print = stage.desk
        Self.stages.append(stage)
        _ = await desk.makeTrip()
        let typed = TemplateSizes(pages: 32, side: 206, height: 284, coverWidth: 430, coverHeight: 292, spine: 14, coverBleed: 12)
        model.edit { $0.cover.product = PrintProduct.cewePortrait.id; return $0.setSizes(nil) }
        #expect(print.format.isTyped)
        print.setSizes(typed); #expect(model.year.cover.template == typed)
        print.setSizes(nil)
        #expect(print.format.lacksSizes(pages: 32) && abs(model.year.tall - 284.0 / 206) < 1e-9, "what cannot be right prints nothing and moves nothing")
        print.choose(.cewePortrait)
        #expect(!print.format.isTyped && model.year.cover.template == nil)
    }

    @Test func anotherShapeIsOneStep() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), print = stage.desk
        Self.stages.append(stage)
        _ = await desk.makeTrip()
        model.fill(1)
        while model.isFilling(1) || model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        let square = model.year
        print.choose(.landscape)
        while model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        #expect(print.product == .saal28x19 && model.year.pages.allSatisfy { $0.tall < PageSize.trim && !$0.needsLayout })
        #expect(model.year.pages.map { $0.placed.map(\.id) } == square.pages.map { $0.placed.map(\.id) })
        model.undo()
        while model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.year == square && print.product == .saal28)
        // Another book of the same printer.
        print.choose(.ceweXL); print.choose(.portrait)
        #expect(print.product == .cewePortrait)
    }

    @Test func goingBackToAVersionIsOneStep() async throws {
        let desk = await Desk(), model = desk.model, trip = await desk.makeTrip()
        func filled() async throws { model.fill(1); while model.isFilling(1) || model.isArranging { try await Task.sleep(for: .milliseconds(5)) } }
        #expect(!model.canKeepVersion, "nothing there yet")
        try await filled()
        #expect(model.versions.isEmpty, "the first pages replace nothing")
        let old = model.year
        model.keepVersion()
        let version = try #require(model.versions.first)
        #expect(version.pages == old.pages.count && version.name == nil && !version.isAutomatic)

        try await filled()
        #expect(model.versions == [version], "the one kept by hand is the same, so no other is needed")
        model.edit { $0.rename(to: "Alps"); return [] }
        model.edit { $0.choose(.saal28x19) }
        while model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.versions.filter(\.isAutomatic).count == 1, "kept before another shape")
        let bold = model.year

        model.goBack(to: version)
        #expect(model.year == old && model.books.map(\.name) == ["Trip"] && model.versions.count == 3 && model.versions[0].name != nil)
        #expect(desk.store.load(year: trip, own: desk.store.ownBooks().books.first) == old)
        model.undo()
        #expect(model.year == bold && model.books.map(\.name) == ["Alps"])
        #expect(desk.store.load(year: trip, own: desk.store.ownBooks().books.first) == bold)
        model.redo()
        #expect(model.year == old)

        await model.open(2025); model.edit { $0.cover.title = "Year"; return [] }
        #expect(model.versions.isEmpty, "a year has its own")
        await model.open(trip)
        #expect(model.year == old && model.canUndo, "no copy from before wins")
    }

    @Test func anotherShapeKeepsAVersion() async throws {
        let desk = await Desk(), model = desk.model
        _ = await desk.makeTrip()
        model.edit { $0.choose(.saal28x19) }; model.edit { $0.choose(.saal28) }
        #expect(model.versions.isEmpty, "without pages nothing can be lost")
        model.fill(1)
        while model.isFilling(1) || model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        let square = model.year
        model.edit { $0.choose(.saal28x19) }
        let version = try #require(model.versions.first)
        #expect(version.isAutomatic && model.versions.count == 1)
        model.goBack(to: version)
        #expect(model.year == square)
        model.rename(version, to: "Square"); model.delete(model.versions[0])
        #expect(model.versions.map(\.name) == ["Square"])
    }

    @Test func aVersionMendsAFileThatCannotBeRead() async throws {
        let desk = await Desk(), first = desk.model
        first.fill(7)
        while first.isFilling(7) || first.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        first.keepVersion()
        let old = first.year
        try Data("{broken".utf8).write(to: desk.folder.appending(path: "2025-07.json"))
        let model = BookModel(library: desk.library, store: desk.store, layouter: Grid())
        await model.start(); await model.open(2025)
        #expect(model.year.unreadable == [.month(7)])
        let version = try #require(model.versions.first)
        model.goBack(to: version)
        #expect(model.year == old && !model.canUndo, "undo could not write the broken file again")
    }

    /// Waits until this chapter has its pages.
    private func fill(_ month: Int, _ model: BookModel) async throws {
        model.fill(month)
        while model.isFilling(month) || model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
    }
    private func nameFirstPage(_ name: String, _ model: BookModel) {
        model.edit { year in
            guard var page = year.month(1)?.pages.first else { return [] }
            page.title = name; year.put(page)
            return []
        }
    }

    @Test func handworkIsKeptEachTimePagesAreMadeAgain() async throws {
        let desk = await Desk(), model = desk.model, trip = await desk.makeTrip()
        try await fill(1, model)
        for name in ["Morning", "Evening"] { nameFirstPage(name, model); try await fill(1, model) }
        let kept = model.versions
        try #require(kept.count == 2)
        #expect(kept.allSatisfy { $0.isAutomatic })
        model.goBack(to: kept[0])
        #expect(model.year.month(1)?.pages.first?.title == "Evening")
        #expect(try desk.store.previous(year: trip, month: 1) != nil)
    }

    @Test func thePagesFromBeforeAndThoseOfNowChangePlaces() async throws {
        let desk = await Desk(), first = desk.model, trip = await desk.makeTrip()
        #expect(!first.hasPrevious(1))
        try await fill(1, first); try await fill(1, first)
        #expect(first.hasPrevious(1))
        nameFirstPage("By hand", first)
        first.bringBackPrevious(1)
        #expect(first.year.month(1)?.pages.first?.title != "By hand")
        // Undo is gone after a restart.
        let model = BookModel(library: desk.library, store: desk.store, layouter: Grid())
        await model.start(); await model.open(trip)
        model.bringBackPrevious(1)
        #expect(model.year.month(1)?.pages.first?.title == "By hand")
    }

    @Test func aTrayDoesNotTakeThePlaceOfPages() async throws {
        let desk = await Desk(), model = desk.model, trip = await desk.makeTrip()
        try await fill(1, model); try await fill(1, model)
        model.edit { year in
            year.edit(month: 1) { book in book.aside += book.pages.flatMap(\.placed).map(\.photo); book.pages = [] }
            return []
        }
        #expect(model.year.month(1)?.pages.isEmpty == true)
        try await fill(1, model)
        #expect(try desk.store.previous(year: trip, month: 1)?.pages.isEmpty == false && model.hasPrevious(1))
        // One saved before this rule.
        try desk.store.savePrevious(MonthBook(year: trip, month: 2))
        #expect(!model.hasPrevious(2))
    }

    @Test func aLookForTheWholeBookKeepsAVersionOnce() async throws {
        let desk = await Desk(), model = desk.model
        var july = MonthBook(year: 2025, month: 7)
        july.pages = (0..<12).map { Page(photos: [TripLibrary.photo("p\($0)", 2025, 7, 1)]) }
        let book = july
        model.edit { $0.put(book) }
        while model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.versions.isEmpty)
        model.edit { $0.setLook(.night, on: .month(7)) }
        #expect(model.versions.count == 1)
        model.edit { $0.setLook(.white, on: .month(7)) }
        #expect(model.versions.count == 1, "trying one after the other")
        model.edit { $0.cover.title = "Mine"; return [] }
        model.edit { $0.setLook(.night, on: .month(7)) }
        #expect(model.versions.count == 2)
        #expect(desk.store.versions(of: 2025) == model.versions)
    }

    @Test func aCoverThatCannotBeReadStaysAsItIs() async throws {
        let desk = await Desk(), first = desk.model
        try await fill(7, first)
        first.keepVersion()
        let old = first.year
        let broken = Data("{broken".utf8), file = desk.folder.appending(path: "2025 cover.json")
        try broken.write(to: file)
        let model = BookModel(library: desk.library, store: desk.store, layouter: Grid())
        await model.start(); await model.open(2025)
        #expect(model.year.unreadable == [.cover] && model.problem?.contains("Versions") == true, "it says what helps")
        model.problem = nil
        let title = model.year.cover.title
        model.edit { $0.cover.title = "Typed"; return [] }
        #expect(model.year.cover.title == title && !model.isUnsaved && !model.canUndo && model.problem != nil)
        #expect(try Data(contentsOf: file) == broken)
        let version = try #require(model.versions.first)
        model.goBack(to: version)
        #expect(model.year == old)
    }

    @Test func whatIsNotSavedIsSaidOnceAndHoldsQuitting() async throws {
        let desk = await Desk(), model = desk.model, file = desk.folder.appending(path: "2025 cover.json")
        #expect(model.lossAtQuitting() == nil)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        model.edit { $0.cover.title = "A"; return [] }
        #expect(model.problem != nil && model.isUnsaved)
        model.problem = nil
        model.edit { $0.cover.title = "AB"; return [] }
        #expect(model.problem == nil, "not after every letter")
        #expect(model.lossAtQuitting() == .changes && model.problem == nil)
        #expect(!model.saveAll() && model.problem != nil, "who asks gets an answer")
        try FileManager.default.removeItem(at: file)
        #expect(model.lossAtQuitting() == nil && !model.isUnsaved, "it is tried once more")
        #expect(try desk.store.cover(year: 2025)?.title == "AB")

        desk.library.holdsNext = true
        model.fill(7)
        #expect(model.lossAtQuitting() == .pages)
        while !desk.library.isHeld { try await Task.sleep(for: .milliseconds(5)) }
        desk.library.isHeld = false
        while model.isFilling(7) || model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.lossAtQuitting() == nil)
    }

    @Test func whatIsPrintedIsKeptWhenItWorked() async throws {
        let desk = await Desk(), model = desk.model, files = desk.folder.appending(path: "files")
        model.patience = .milliseconds(1)
        var may = MonthBook(year: 2025, month: 5)
        may.pages = [Page(title: "Only words")]
        let words = may
        model.edit { $0.put(words) }
        func export() async throws { model.export(to: files); while model.exporting != nil { try await Task.sleep(for: .milliseconds(5)) } }
        try await export(); try await export()
        #expect(model.saved.count == 2 && model.versions.count == 1 && model.versions.first?.isAutomatic == false)
        try await fill(7, model)
        model.problem = nil
        try await export()
        #expect(model.problem != nil && model.saved.isEmpty, "the photos cannot be loaded")
        #expect(model.versions.filter { !$0.isAutomatic }.count == 1)
    }

    @Test func aYearWithOnlyACoverStaysOnTheShelf() async throws {
        let desk = await Desk()
        try desk.store.save(Cover(year: 2019, months: []))
        let model = BookModel(library: desk.library, store: desk.store, layouter: Grid())
        await model.start()
        #expect(model.years == [2025, 2023, 2019])
        #expect(desk.store.covers() == [2019])
    }

    @Test func aVersionKeptFromTheMenuIsShown() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), shelf = stage.shelf
        Self.stages.append(stage)
        model.fill(7)
        while model.isFilling(7) || model.isArranging { try await Task.sleep(for: .milliseconds(5)) }
        shelf.keepVersion()
        #expect(shelf.isOpen && shelf.showsVersions && shelf.versions.count == 1)
        shelf.keepVersion()
        #expect(shelf.versions.count == 1, "Command-S once more, and nothing has changed since")
        model.edit { $0.cover.subtitle = "Anna"; return [] }
        shelf.keepVersion()
        #expect(shelf.versions.count == 2)
        shelf.ask(toDelete: shelf.versions[0]); shelf.deleteVersion()
        shelf.ask(toRename: shelf.versions[0]); shelf.newName = "Good"; shelf.renameVersion()
        #expect(shelf.versions.map(\.name) == ["Good"])
        shelf.showAll()
        #expect(shelf.isOpen && !shelf.showsVersions)
    }

    @Test func aQuestionFromTheMenuKeepsCommandsOffThePages() async throws {
        let desk = await Desk(), model = desk.model, stage = Stage(model: model), shelf = stage.shelf
        Self.stages.append(stage)
        _ = await desk.makeTrip()
        #expect(!stage.bookWaits)
        let trip = try #require(model.year.own)
        shelf.ask(toRename: trip)
        #expect(shelf.isRenaming && !shelf.isOpen && stage.bookWaits, "Command-Delete is for the name")
        shelf.isRenaming = false
        #expect(!stage.bookWaits)
    }
}

@MainActor private func demoBook(_ chapters: Int) async throws -> (YearBook, [Int: [Photo]]) {
    let own = OwnBook(number: 20_000, name: "Trip", chapters: (1...chapters).map { OwnBook.Chapter(name: $0 == 1 ? "A very long name of an album about the coast" : "\($0) July", album: "\($0)") })
    var book = YearBook(cover: Cover(year: own.number, name: own.name), own: own), loose: [Int: [Photo]] = [:]
    for n in 1...chapters {
        let count = n % 3 == 0 ? 4 : 17
        let photos: [Photo] = (0..<count).map { i in
            let isTall = i % 3 == 0, seconds = 1_750_000_000 + Double(n * 86400 + i)
            return Photo(id: "\(n)-\(i)", width: isTall ? 3000 : 4000, height: isTall ? 4000 : 3000, date: Date(timeIntervalSince1970: seconds))
        }
        if n % 4 == 2 { loose[n] = photos; continue }
        var new = book.fill(month: n, from: [Source(name: own.chapters[n - 1].name, photos: photos)], quality: [:]) { _, _ in nil }.book
        for i in new.pages.indices { new.pages[i] = try await new.pages[i].laidOut(by: Grid()) }
        book.put(new)
    }
    return (book, loose)
}

@MainActor @Suite struct ViewsOfOwnBooks {
    private static let size = CGSize(width: 1440, height: 900)

    @Test(arguments: [1, 3, 14]) func everyViewShowsAllChapters(_ chapters: Int) async throws {
        let (book, loose) = try await demoBook(chapters), wanted = Set(book.pages.flatMap(\.placed).map(\.id) + loose.values.flatMap { $0 }.map(\.id))
        for kind in ViewKind.allCases {
            let view = kind.makePlacement(), focus = Focused(spread: book.spreads[1].id, isClose: true)
            let scene = view.scene(book, loose: loose, camera: view.camera(for: .all, book, loose: loose, size: Self.size, from: Camera(morph: 1)), size: Self.size, focus: focus)
            let inside = scene.photos.filter { if case .cover = $0.home { false } else { !$0.id.isInGrid } }
            #expect(Set(inside.map(\.photo.id)) == wanted && inside.count == wanted.count, "\(kind)")
            #expect(scene.pages.count == book.pages.count + 1, "\(kind)")
        }
    }

    @Test(arguments: [1, 3, 14]) func namesOnTheWallsDoNotTouch(_ chapters: Int) async throws {
        let (book, loose) = try await demoBook(chapters)
        func rects(_ labels: [LabelSpot]) -> [CGRect] {
            labels.filter { $0.place.opacity > 0.3 }.map { label in
                var rect = label.place.rect
                rect.size.width = PagePainter.width(of: .label(label.text, detail: label.detail, weight: label.weight.rawValue, dark: false)) * rect.height
                return rect
            }
        }
        let canvas = CanvasPlacement(), camera = canvas.camera(for: .all, book, loose: loose, size: Self.size, from: Camera())
        for zoom in [camera.zoom, 1.0, 1.5] {
            var closer = camera; closer.zoom = zoom
            let names = rects(canvas.scene(book, loose: loose, camera: closer, size: Self.size, focus: Focused()).labels.filter { $0.weight == .bold })
            #expect(names.count == chapters)
            for i in names.indices { for j in names.indices where j > i { #expect(!names[i].intersects(names[j]), "\(chapters) at \(zoom)") } }
        }
        let flow = FlowPlacement(), wall = rects(flow.scene(book, loose: loose, camera: flow.camera(for: .all, book, loose: loose, size: Self.size, from: Camera(morph: -1)), size: Self.size, focus: Focused()).labels)
        #expect(wall.count == chapters)
        for i in wall.indices { for j in wall.indices where j > i { #expect(!wall[i].intersects(wall[j])) } }
    }
}
