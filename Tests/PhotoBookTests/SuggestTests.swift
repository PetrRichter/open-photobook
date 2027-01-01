import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

/// Photos from Zermatt, and one, "far", from the middle of the sea.
private final class MountainLibrary: PhotoLibrary {
    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [] }
    func photos(in album: String?) async -> [Photo] { [] }
    func photos(from: Date, to: Date) async -> [Photo] { [] }
    func years() async -> [Int] { [2025] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    /// How often Suggest looked at a photo; the pages ask for other sizes.
    nonisolated(unsafe) var looks = 0
    func quick(_ id: String, pixels: Int) async -> CGImage? { guard pixels == 600 else { return nil }; looks += 1; try? await Task.sleep(for: .milliseconds(30)); return nil }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { id == "far" ? (40, -40) : id == "none" ? nil : (46.02, 7.7486) }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
}
private final class Free: Cashier {
    func price() async throws -> String { "€1" }
    func buy() async throws -> Purchase { .cancelled }
    func restore() async throws {}
    func owns() async -> Bool { false }
    func watch(_ changed: @escaping @MainActor () async -> Void) {}
}

@MainActor private final class Desk {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), library = MountainLibrary(), model: BookModel, stage: Stage, tools: Tools
    var suggester: Suggester { tools.suggester }
    var left: UUID { model.year.month(7)!.pages[0].id }
    var right: UUID { model.year.month(7)!.pages[1].id }
    init(sells: Bool = false) async {
        model = BookModel(library: library, store: BookStore(folder: folder), layouter: TreeLayouter())
        await model.start()
        let noon = Calendar.current.date(from: DateComponents(year: 2025, month: 7, day: 23, hour: 12))!
        func photo(_ id: String) -> Photo { Photo(id: id, width: 4000, height: 3000, date: noon) }
        var book = MonthBook(year: model.year.year, month: 7), a = Page(photos: [photo("a"), photo("b")]), b = Page(photos: [photo("far")])
        a.template = LayoutTemplate.all(for: 2)[0].id; b.template = LayoutTemplate.all(for: 1)[0].id
        a.fitAtOnce(); b.fitAtOnce(); book.pages = [a, b]
        model.edit { $0.put(book); return [] }
        stage = Stage(model: model, cashier: sells ? Free() : nil)
        stage.view.setFrameSize(CGSize(width: 1440, height: 900))
        tools = Tools(model: model, stage: stage); tools.start(); stage.refresh()
        stage.fly(to: .spread(model.year.spreads.first { $0.month == 7 }!.id))
        for _ in 0..<600 { _ = stage.view.step(1 / 60) }
        stage.select(nil, page: left)
        await stage.shop.look()
        suggester.towns = Places(URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Places/places.bin").standardized)
        suggester.write = { _ in ["Up on the mountain", "The two of us"] }
    }
    func thought() async { while !Task.isCancelled, suggester.isThinking { try? await Task.sleep(for: .milliseconds(5)) } }
    deinit { try? FileManager.default.removeItem(at: folder) }
}

@MainActor @Suite(.serialized, .timeLimit(.minutes(5))) struct Suggesting {
    @Test func aPlainOneFirstThenTheModelsThenOthersUntilThereAreNoMore() async {
        let desk = await Desk(), suggester = desk.suggester, before = desk.model.year
        suggester.suggest(.title(desk.left)); #expect(suggester.isThinking && suggester.offers.isEmpty)
        await desk.thought()
        #expect(suggester.offers == ["Zermatt, July 2025", "Up on the mountain", "The two of us"])
        #expect(desk.stage.view.voice.said == "3 suggestions")
        let first = suggester.offers
        suggester.suggest(.title(desk.left)); #expect(suggester.offers == first && suggester.goal == 6, "what was offered stays while others are looked for")
        await desk.thought()
        for _ in 0..<20 where !suggester.isAtEnd { suggester.suggest(.title(desk.left)); await desk.thought() }
        let all = suggester.offers
        #expect(Array(all.prefix(3)) == first && all.contains("A day in Zermatt") && Set(all).count == all.count && suggester.isAtEnd)
        #expect(suggester.endText == "These were all for now." && desk.stage.view.voice.said == suggester.endText)
        #expect(desk.model.year == before, "nothing is written without a click")
    }

    @Test func withoutAModelTheFactsAreEnough() async {
        let desk = await Desk()
        desk.suggester.write = { _ in [] }
        desk.suggester.suggest(.caption(desk.left, "a")); await desk.thought()
        #expect(desk.suggester.offers == ["Zermatt, 23 July 2025", "Zermatt", "23 July 2025"])
    }

    @Test func whatThePageOrItsNeighboursSayAlreadyIsNotOfferedFirst() async {
        let desk = await Desk(), suggester = desk.suggester
        suggester.write = { _ in [] }
        // The page beside it has the same title already, so another one comes first. It can still be had.
        desk.tools.keep(.words(.title(desk.right), "Zermatt, July 2025"))
        suggester.suggest(.title(desk.left)); await desk.thought()
        #expect(suggester.offers.first == "A day in Zermatt" && !suggester.offers.contains("Zermatt, July 2025"))
        for _ in 0..<20 where !suggester.isAtEnd { suggester.suggest(.title(desk.left)); await desk.thought() }
        #expect(suggester.offers.last == "Zermatt, July 2025")
        // The title of the cover is no idea for the line below it.
        suggester.stop()
        suggester.suggest(.subtitle); await desk.thought()
        let idea = suggester.offers[0]
        suggester.stop(); desk.tools.keep(.words(.coverTitle, idea))
        suggester.suggest(.subtitle); await desk.thought()
        #expect(!suggester.offers.isEmpty && !suggester.offers.contains(idea))
    }

    @Test func theLastDayOfTheBookCountsForTheCover() async {
        let desk = await Desk()
        // 160 photos, the last five a day later than all others.
        desk.model.edit { year in
            var book = MonthBook(year: year.year, month: 8)
            book.pages = (0..<32).map { page in
                let photos = (0..<5).map { at -> Photo in
                    let day = page == 31 ? 9 : 3 + page * 6 / 31
                    let noon = Calendar.current.date(from: DateComponents(year: year.year, month: 8, day: day, hour: 12))!
                    return Photo(id: "p\(page)-\(at)", width: 4000, height: 3000, date: noon)
                }
                var new = Page(photos: photos)
                new.template = LayoutTemplate.all(for: 5)[0].id; new.fitAtOnce()
                return new
            }
            year.put(book)
            if var july = year.month(7) { july.pages = []; year.put(july) }
            return []
        }
        desk.suggester.write = { _ in [] }
        desk.suggester.suggest(.subtitle); await desk.thought()
        for _ in 0..<20 where !desk.suggester.isAtEnd { desk.suggester.suggest(.subtitle); await desk.thought() }
        #expect(desk.suggester.offers.contains("3–9 August 2025") && !desk.suggester.offers.contains("3–8 August 2025"), "\(desk.suggester.offers)")
    }

    @Test func aDateNobodyKnowsIsNotOffered() async {
        let desk = await Desk(), suggester = desk.suggester
        suggester.write = { _ in [] }; suggester.isDateKnown = { _ in false }
        suggester.suggest(.caption(desk.left, "a")); await desk.thought()
        #expect(suggester.offers == ["Zermatt"])
        suggester.stop(); suggester.towns = nil
        suggester.suggest(.caption(desk.left, "a")); await desk.thought()
        #expect(suggester.offers.isEmpty && suggester.isAtEnd && suggester.endText.hasPrefix("There is nothing to suggest yet"))
    }

    @Test func aBookOfOnesOwnWithoutPagesSaysWhatIsMissing() async throws {
        let desk = await Desk(), suggester = desk.suggester
        suggester.write = { _ in [] }
        let number = try #require(desk.model.make("Sicily", [OwnBook.Chapter(name: "Palermo", album: "palermo")]))
        await desk.model.open(number)
        #expect(desk.model.year.cover.title == "Sicily" && suggester.names(.subtitle) == ["Sicily"])
        // The only idea is its name, and that stands above already.
        suggester.suggest(.subtitle); await desk.thought()
        #expect(suggester.offers.isEmpty && suggester.isAtEnd && suggester.endText.hasPrefix("There is nothing to suggest yet"), "\(suggester.offers)")
    }

    @Test func itSaysWhyThereIsNoModel() async {
        let desk = await Desk(), suggester = desk.suggester
        suggester.askMissing = { _ in .switchedOff }
        #expect(suggester.missing == nil)
        suggester.suggest(.title(desk.left)); await desk.thought()
        #expect(suggester.missing == .switchedOff)
        suggester.stop(); #expect(suggester.missing == nil)
    }

    @Test func anOfferIsTriedOnAndKeptInOneStep() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year, title = Field.title(desk.left), choice = Choice.words(title, "Up on the mountain")
        func shown() -> [String] { for _ in 0..<600 { _ = desk.stage.view.step(1 / 60) }; return desk.stage.page(desk.left)!.words.compactMap { if case .text(let string, _, _, _, _) = $0 { string } else { nil } } }
        tools.type(title)  // also while an empty title waits for its first letter
        tools.hover(choice, true)
        #expect(shown() == ["Up on the mountain"])
        #expect(desk.model.year == before)
        tools.hover(choice, false)
        #expect(!shown().contains("Up on the mountain"))
        tools.keep(choice)
        #expect(desk.model.year.page(desk.left)?.title == "Up on the mountain" && tools.isChosen(choice))
        desk.model.undo()
        #expect(desk.model.year == before)
    }

    @Test func captionsAndTheCoverTakeWordsToo() async {
        let desk = await Desk(), tools = desk.tools
        tools.keep(.words(.caption(desk.left, "b"), "The two of us")); tools.keep(.words(.subtitle, "Zermatt"))
        #expect(desk.model.year.page(desk.left)?.placed.map(\.caption) == [nil, "The two of us"])
        #expect(desk.model.year.cover.subtitle == "Zermatt")
    }

    @Test func aNoteTakesTheTownAndWordsEvenBeforeItsFirstLetter() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year
        tools.addNote()
        let note = tools.note!
        await desk.suggester.findPlace(for: note)
        #expect(desk.suggester.withPlace(note) == "Zermatt")
        tools.hover(.words(note, "Zermatt"), true)
        #expect(tools.drawn(note)?.note.string == "Zermatt" && desk.model.year == before)
        tools.keep(.words(note, "Zermatt")); tools.endTyping()
        #expect(desk.model.year.page(note.page!)?.notes?.map(\.text) == ["Zermatt"] && tools.held == nil)
        desk.model.undo()
        #expect(desk.model.year == before)
    }

    @Test func aNoteOnAPhotoIsAboutThatPhoto() async {
        let desk = await Desk(), slot = desk.model.year.page(desk.left)!.placed[1].slot
        let note = Note(.plain, "Hi", x: slot.x + slot.width / 2 - 10, y: slot.y + slot.height / 2 - 4, width: 20)
        desk.model.edit { year in var page = year.page(desk.left)!; page.put(note); year.put(page); return [] }
        #expect(desk.suggester.photos(of: .note(desk.left, note.id)).map(\.id) == ["b"])
    }

    @Test func nothingComesAfterItWasStopped() async {
        let desk = await Desk(), suggester = desk.suggester
        suggester.write = { _ in try? await Task.sleep(for: .milliseconds(80)); return ["Up on the mountain"] }
        suggester.suggest(.title(desk.left)); try? await Task.sleep(for: .milliseconds(40))
        suggester.stop(); try? await Task.sleep(for: .milliseconds(120))
        #expect(suggester.offers.isEmpty && suggester.field == nil && !suggester.isThinking)
        // Another text takes over from one that is still thought about.
        suggester.suggest(.title(desk.left)); suggester.suggest(.text(desk.right)); await desk.thought()
        #expect(suggester.field == .text(desk.right) && !suggester.offers.contains { $0.contains("Zermatt") })
    }

    @Test func aPhotoIsLookedAtAgainWhenTheFirstLookWasStopped() async {
        let desk = await Desk(), caption = Field.caption(desk.left, "a")
        desk.suggester.suggest(caption)
        // Stopped as soon as the look has begun, however busy the Mac is: a fixed wait was too short on a slow one.
        for _ in 0..<2000 where desk.library.looks == 0 { try? await Task.sleep(for: .milliseconds(1)) }
        desk.suggester.stop(); try? await Task.sleep(for: .milliseconds(60))
        let before = desk.library.looks
        desk.suggester.suggest(caption); await desk.thought()
        #expect(before == 1 && desk.library.looks == 2)
        desk.suggester.stop(); desk.suggester.suggest(caption); await desk.thought()
        #expect(desk.library.looks == 2, "and only once when it was not")
    }

    @Test func aPlaceIsAddedOnce() async {
        let desk = await Desk(), title = Field.title(desk.left), caption = Field.caption(desk.right, "far")
        await desk.suggester.findPlace(for: title)
        #expect(desk.suggester.withPlace(title) == "Zermatt" && desk.suggester.withPlace(caption) == nil)
        desk.tools.keep(.words(title, "Our best days"))
        #expect(desk.suggester.withPlace(title) == "Our best days, Zermatt")
        desk.tools.keep(.words(title, "Our best days, Zermatt"))
        #expect(desk.suggester.withPlace(title) == nil)
        #expect(desk.suggester.hasPlace(title) && !desk.suggester.hasPlace(caption))
        desk.tools.keep(.words(title, "What a day!"))
        #expect(desk.suggester.withPlace(title) == "What a day! Zermatt" && !desk.suggester.hasPlace(title))
        desk.tools.keep(.words(title, "The zermatter inn"))
        #expect(desk.suggester.withPlace(title) == "The zermatter inn, Zermatt", "only the name itself is the place")
        await desk.suggester.findPlace(for: caption)
        #expect(desk.suggester.withPlace(caption) == nil, "the sea has no town")
    }

    @Test func theAlbumsNameIsKnownFromItsFirstPage() async {
        let desk = await Desk()
        desk.tools.keep(.words(.title(desk.left), "In the snow · 23 July"))
        #expect(desk.suggester.names(.text(desk.right)) == ["In the snow"] && desk.suggester.names(.coverTitle).isEmpty)
        // The camera roll comes behind the trips and is none.
        desk.tools.keep(.words(.title(desk.right), "Camera Roll"))
        #expect(desk.suggester.names(.text(desk.right)).isEmpty && desk.suggester.names(.text(desk.left)) == ["In the snow"])
    }

    @Test func suggestionsAreFreeButACaptionStaysAnExtra() async {
        let desk = await Desk(sells: true)
        #expect(desk.tools.isLocked(.words(.caption(desk.left, "a"), "Zermatt")) && !desk.tools.isLocked(.words(.title(desk.left), "Zermatt")))
        desk.tools.keep(.words(.caption(desk.left, "a"), "Zermatt"))
        #expect(desk.stage.shop.isOpen && desk.model.year.page(desk.left)?.placed[0].caption == nil)
    }
}
