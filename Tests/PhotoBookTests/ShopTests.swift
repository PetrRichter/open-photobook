import AppKit
import BookCore
import CoreGraphics
import Foundation
@testable import PhotoBook
import Testing

private final class NoLibrary: PhotoLibrary {
    func authorize() async -> Bool { true }
    func albums() async -> [Album] { [] }
    func photos(in album: String?) async -> [Photo] { [] }
    func photos(from: Date, to: Date) async -> [Photo] { [] }
    func years() async -> [Int] { [2025] }
    func image(_ id: String, pixels: Int) async throws -> CGImage { throw LibraryError(errorDescription: "none") }
    func quick(_ id: String, pixels: Int) async -> CGImage? { nil }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    func find(_ photos: [Photo]) async -> [String: Photo]? { nil }
    func edited() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

/// The App Store, as a test wants it.
@MainActor private final class Till: Cashier {
    var owned = false, answer = Purchase.bought, error: (any Error)?
    func price() async throws -> String { if let error { throw error }; return "€9.99" }
    var meanwhile: (() -> Void)?
    func buy() async throws -> Purchase { meanwhile?(); if let error { throw error }; if answer == .bought { owned = true }; return answer }
    func restore() async throws { if let error { throw error } }
    func owns() async -> Bool { owned }
    func watch(_ changed: @escaping @MainActor () async -> Void) { self.changed = changed }
    var changed: (@MainActor () async -> Void)?
}

@MainActor private final class Desk {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), model: BookModel, stage: Stage, tools: Tools, cashier = Till()
    var shop: Shop { stage.shop }
    var page: UUID { model.year.month(7)!.pages[0].id }
    init(sells: Bool = true, isOnline: Bool = true) async {
        if !isOnline { cashier.error = LibraryError(errorDescription: "no connection") }
        model = BookModel(library: NoLibrary(), store: BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) }, layouter: TreeLayouter())
        await model.start()
        var book = MonthBook(year: model.year.year, month: 7), a = Page(photos: []); a.title = "Lake"; a.fitAtOnce(); book.pages = [a]
        model.edit { $0.put(book); return [] }
        stage = Stage(model: model, cashier: sells ? cashier : nil)
        stage.view.setFrameSize(CGSize(width: 1440, height: 900))
        tools = Tools(model: model, stage: stage); tools.start(); stage.refresh()
        stage.fly(to: .spread(model.year.spreads.first { $0.month == 7 }!.id))
        for _ in 0..<600 { _ = stage.view.step(1 / 60) }
        stage.select(nil, page: page)
        await shop.look()
    }
    func makeTrip(_ name: String) { _ = model.make(name, [OwnBook.Chapter(name: "Days", album: nil, from: .distantPast, to: .now)]) }
    var look: Look? { model.year.page(page)?.appearance }
    deinit { try? FileManager.default.removeItem(at: folder) }
}

@MainActor @Suite(.serialized) struct ShopTests {
    @Test func withoutAShopNothingIsLocked() async {
        let desk = await Desk(sells: false)
        desk.makeTrip("One"); desk.stage.shelf.open()
        #expect(desk.stage.shelf.isOpen && !desk.shop.isOpen && !desk.shop.isSelling)
        desk.tools.keep(.look(.forest))
        #expect(desk.look == .forest)
    }

    @Test func theSecondBookAsksAndGoesOnAfterThePurchase() async {
        let desk = await Desk(), shelf = desk.stage.shelf
        shelf.open(); #expect(shelf.isOpen && !desk.shop.isOpen); shelf.close()
        desk.makeTrip("One")
        #expect(shelf.isNewLocked)
        shelf.open()
        #expect(!shelf.isOpen && desk.shop.isOpen && desk.shop.reason == BookShelf.oneIsFree, "and why, or it looks as if the app were blocked")
        await desk.shop.look(); #expect(desk.shop.price == "€9.99")
        await desk.shop.buy()
        #expect(shelf.isOpen && !desk.shop.isOpen && !desk.shop.isSelling && !shelf.isNewLocked, "what was wanted goes on by itself")
    }

    /// Coming back while the old one was still leaving, the form for a new book now and then stayed out of the window, as the print panel did. The offer goes the same way.
    @Test(.timeLimit(.minutes(5))) func theFormAndTheOfferComeBackOnceTheOldOneHasLeft() async {
        let desk = await Desk(), shelf = desk.stage.shelf, shop = desk.shop
        shelf.open(); let first = shelf.door.openings
        #expect(shelf.isOpen && shelf.door.shown != nil)
        // All books take the place of the form: for a moment both are there, and then one of them still is.
        shelf.door.came(first); shelf.showAll(); shelf.door.came(first); shelf.door.left(first)
        shelf.close(); shelf.open()
        #expect(shelf.hasForm && shelf.door.shown == nil, "open, and waiting")
        shelf.door.left(first)
        for _ in 0..<1000 where shelf.door.shown == nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(shelf.door.shown != nil && shelf.door.openings == first + 1)
        shelf.close()
        #expect(!shelf.isOpen && shelf.door.shown == nil)

        shop.offer(); shop.door.came(shop.door.openings); shop.close(); shop.offer()
        #expect(shop.isOpen && shop.door.shown == nil)
        // Without a word of the old one it comes all the same after a while.
        for _ in 0..<1000 where shop.door.shown == nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(shop.door.shown != nil)
        desk.stage.closePanels()  // the desk has to last until here
    }

    @Test func whatIsLockedSaysSoEverywhereUntilItIsBought() async {
        let desk = await Desk(), tools = desk.tools, shelf = desk.stage.shelf
        func spoken() -> [String] {
            func all(_ parent: Spoken) -> [Spoken] { [parent] + (parent.accessibilityChildren() ?? []).compactMap { $0 as? Spoken }.flatMap { all($0) } }
            let elements: [Spoken] = (desk.stage.view.accessibilityChildren() ?? []).compactMap { $0 as? Spoken }.flatMap { all($0) }
            return elements.first { $0.key == .page(desk.page) }?.accessibilityCustomActions()?.map(\.name) ?? []
        }
        #expect(tools.hasLockedWords && !shelf.isNewLocked)
        #expect(spoken().contains("Add Note, an extra"))
        await desk.shop.buy()
        #expect(!tools.hasLockedWords && spoken().contains("Add Note"))
        #expect(asExtra("Warm", true) == "Warm, an extra" && asExtra("Warm", false) == "Warm")
    }

    @Test func aNoteIsOfferedGoesOnAfterThePurchaseAndIsNeverLocked() async {
        let desk = await Desk(), tools = desk.tools, before = desk.model.year
        tools.addNote()
        #expect(desk.shop.isOpen && tools.typing == nil && tools.held == nil && desk.model.year == before)
        await desk.shop.buy()
        #expect(tools.typing?.part == .notes); tools.typed("Lunch"); tools.endTyping()
        desk.cashier.owned = false; await desk.cashier.changed?()
        let field = tools.notes(of: desk.page)[0]
        tools.type(field); #expect(desk.shop.isSelling && tools.typing == field, "paid back: what is there can be changed"); tools.typed("Supper"); tools.endTyping()
        #expect(desk.model.year.page(desk.page)?.notes?.first?.text == "Supper")
    }

    @Test func aLookIsTriedOnForFreeAndKeptAfterThePurchase() async {
        let desk = await Desk()
        desk.tools.hover(.look(.warm), true)
        #expect(desk.tools.tried == .look(.warm))
        let before = desk.model.year
        desk.tools.keep(.look(.warm))
        #expect(desk.model.year == before && desk.shop.isOpen && desk.tools.tried == nil)
        await desk.shop.buy()
        #expect(desk.look == .warm && !desk.shop.isOpen)
        desk.cashier.owned = false; await desk.cashier.changed?()
        #expect(desk.shop.isSelling && desk.look == .warm, "paid back: locked again, the book stays")
        desk.tools.keep(.look(.white)); desk.tools.keep(.look(.sky))
        #expect(desk.look == .white && desk.shop.isOpen)
    }

    @Test func nothingHappensWithoutAPurchase() async {
        let desk = await Desk(), shop = desk.shop
        desk.tools.keep(.look(.warm))
        desk.cashier.answer = .cancelled; await shop.buy()
        #expect(shop.isOpen && shop.note == nil && shop.isSelling && desk.look == .white)
        desk.cashier.answer = .waiting; await shop.buy()
        #expect(shop.isOpen && shop.note != nil && shop.isSelling)
        desk.cashier.owned = true; await desk.cashier.changed?()
        #expect(desk.look == .warm && !shop.isOpen, "a parent said yes later")
    }

    @Test func aClosedOfferIsForgotten() async {
        let desk = await Desk()
        desk.tools.keep(.look(.warm)); desk.shop.close(); desk.shop.offer()
        await desk.shop.buy()
        #expect(desk.look == .white && !desk.shop.isSelling)
    }

    @Test func restoringSaysWhatItFound() async {
        let desk = await Desk(), shop = desk.shop
        shop.offer(); await shop.restore()
        #expect(shop.note != nil && shop.isOpen)
        desk.cashier.error = LibraryError(errorDescription: "no connection"); await shop.buy()
        #expect(shop.note?.contains("no connection") == true && !shop.isBusy)
        desk.cashier.error = nil; desk.cashier.owned = true; await shop.restore()
        #expect(shop.isThanking && !shop.isSelling, "nothing was wanted that would show that it worked")
        shop.close()
        #expect(!shop.isOpen && !shop.isThanking)
        await shop.look()
        #expect(!shop.isOpen)
    }

    @Test func aPriceThatDoesNotComeIsSaidAndAskedForAgain() async {
        let desk = await Desk(isOnline: false), shop = desk.shop
        #expect(shop.lacksPrice && shop.price == nil && !shop.isLoading)
        desk.cashier.error = nil
        await shop.look()
        #expect(!shop.lacksPrice && shop.price == "€9.99" && shop.isSelling)
        desk.tools.keep(.look(.warm))
        #expect(shop.isOpen && shop.reason == nil)
    }

    /// Escape while the App Store still works on it.
    @Test func aPurchaseThatIsOnItsWayKeepsWhatWasWanted() async {
        let desk = await Desk(), shop = desk.shop
        desk.cashier.meanwhile = { shop.close() }
        desk.tools.keep(.look(.warm)); await shop.buy()
        #expect(desk.look == .warm && !shop.isOpen)
        desk.cashier.owned = false; await desk.cashier.changed?()
        desk.cashier.answer = .cancelled
        desk.tools.keep(.look(.sky)); await shop.buy()
        desk.cashier.meanwhile = nil; desk.cashier.owned = true; await desk.cashier.changed?()
        #expect(desk.look == .warm, "but not after it was cancelled")
    }
}
