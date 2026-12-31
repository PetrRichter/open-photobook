#if CHECKS
import AppKit
import BookCore

/// Stands in for the App Store: sells at once, to nobody.
@MainActor final class PretendCashier: Cashier {
    static var owned = false
    /// The check of the offer begins without a connection.
    static var isOffline = ProcessInfo.processInfo.environment["PB_ONLY"] == "Shop"
    func price() async throws -> String { if Self.isOffline { throw LibraryError(errorDescription: "offline") }; return "€14.99" }
    func buy() async throws -> Purchase { Self.owned = true; return .bought }
    func restore() async throws {}
    func owns() async -> Bool { Self.owned }
    func watch(_ changed: @escaping @MainActor () async -> Void) {}
}

/// Run with ./check.sh Shop: the offer as someone meets it in the App Store version, with a look and with a second book, and what goes on after it.
@MainActor func shopCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage, shop = stage.shop, shelf = stage.shelf
    // The looks' small squares, at the page and in the offer.
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
    run.keepSmallPictures()
    let besideThePage = run.smallPictures
    run.smallPictures = {
        let middle = CGPoint(x: stage.window.width / 2, y: stage.window.height / 2)
        guard shop.isOpen else { return besideThePage() }
        // The squares are left out beside a reason and in the thanks: there the title stands in their place.
        let squares = CGRect(x: middle.x - 110, y: middle.y - 194, width: 220, height: 78), hasSquares = shop.reason == nil && !shop.isThanking
        // The white words on the blue button, wherever it stands; in dark mode the ink is as light as they are.
        let words = run.controls { ["Done", "Try Again"].contains($0) || $0.hasPrefix("Unlock") }.filter { abs($0.midX - middle.x) < 4 }.map { $0.insetBy(dx: 20, dy: 2) }
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return (hasSquares ? [squares] : []) + (isDark ? [] : words)
    }
    await run.settle()
    shop.offer(); await run.until("it says that the price did not come") { shop.lacksPrice && !shop.isLoading }
    await run.wait(0.4); run.expect("the button tries again", run.control("Try Again") != nil); run.shot("00-no-price")
    PretendCashier.isOffline = false
    await run.press(control: "Try Again")
    await run.until("the price is known") { shop.price != nil }
    run.expect("nothing was bought by that", shop.isOpen && shop.isSelling && !shop.lacksPrice); shop.close(); await run.wait(0.3)
    model.fill(7)
    await run.until("July is filled", within: 30) { model.fills.isEmpty }; await run.settle()
    guard let tools = stage.tools as? Tools, let spread = model.year.spreads.first(where: { $0.month == 7 }), let page = spread.left?.id ?? spread.right?.id else { return run.expect("July has pages", false) }
    stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(nil, page: page); tools.show(.colours); await run.settle(); await run.wait(0.4)
    run.shot("01-locks"); await run.dark(true); run.shot("01-locks-dark"); await run.dark(false)
    tools.hover(.look(.forest), true); await run.settle(); run.shot("02-tried-on")
    tools.keep(.look(.forest)); await run.wait(0.5)
    run.expect("the look is offered, not taken", shop.isOpen && model.year.page(page)?.appearance == .white)
    run.shot("03-offer"); await run.dark(true); run.shot("03-offer-dark"); await run.dark(false)
    await shop.restore(); await run.wait(0.4); run.shot("04-nothing-to-restore")
    run.press("\u{1b}", code: 53); await run.wait(0.4)
    run.expect("Escape closes the offer", !shop.isOpen)

    // It waits until the one before has left the window, and a click must not come sooner.
    tools.keep(.look(.forest)); await run.until("the offer is there again") { shop.door.shown != nil }; await run.wait(0.4)
    // Beside the panel: the page under it must not take the click.
    run.realClick(CGPoint(x: 200, y: 450)); await run.wait(0.4)
    run.expect("a click beside it only closes the offer", !shop.isOpen && stage.focused.page == page)

    if let photo = model.year.page(page)?.placed.first {
        tools.show(.text); tools.choose(.captions); await run.settle(); await run.wait(0.4); run.shot("04b-captions")
        tools.type(.caption(page, photo.id)); await run.wait(0.4)
        run.expect("words under a photo are offered, not taken", shop.isOpen && tools.typing == nil)
        run.press("\u{1b}", code: 53); await run.wait(0.4); tools.show(nil); await run.settle()
        // The bar at the photo has the locks too, and says so.
        stage.select(stage.scene.photos.first { $0.photo.id == photo.id && $0.home == .page(page) }?.id, page: page); await run.wait(0.4)
        run.expect("Caption and Note at the photo say that they are extras", run.control("Add Caption, an extra") != nil && run.control("Add Note on Photo, an extra") != nil)
        run.shot("04a-photo-bar"); await run.dark(true); run.shot("04a-photo-bar-dark"); await run.dark(false)
        stage.select(nil, page: page); await run.settle()
    }

    shelf.open(); await run.wait(0.4)
    run.expect("the first book is free", shelf.isOpen && !shop.isOpen)
    shelf.kind = .dates; shelf.from = Calendar.current.date(from: DateComponents(year: 2025, month: 7, day: 1))!; shelf.to = Calendar.current.date(from: DateComponents(year: 2025, month: 7, day: 24))!
    await run.until("the photos are counted") { shelf.canMake }
    shelf.make(); await run.until("the book is open") { model.year.own != nil && model.canChange }; await run.settle()
    shelf.toggle(); await run.wait(0.8)
    run.expect("the card for a new book says that it is an extra", run.control("New Book, an extra") != nil)
    await run.real("04c-shelf"); shelf.close(); await run.wait(0.4)
    shelf.open(); await run.wait(0.4)
    run.expect("the second book is offered", !shelf.isOpen && shop.isOpen && shop.reason != nil)
    await run.expectSoon("the form of the book that was made is gone") { run.control("Make Book") == nil }
    run.shot("05-second-book"); await run.dark(true); run.shot("05-second-book-dark"); await run.real("05b-second-book-real-dark"); await run.dark(false); await run.real("05b-second-book-real")
    await shop.buy(); await run.wait(0.5)
    run.expect("after the purchase the new book goes on by itself", shelf.isOpen && !shop.isOpen && !shop.isSelling)
    await run.expectSoon("and its form is there") { run.control("Make Book") != nil }
    run.shot("06-bought"); await run.real("06b-bought-real")
    // Closed and opened again at once, and closed while it still comes.
    shelf.close(); shelf.open(); await run.wait(1.5)  // by then the old one has left
    await run.expectSoon("opened again at once, the form is there") { shelf.isOpen && run.control("Make Book") != nil }; await run.real("06c-opened-at-once")
    shelf.close(); await run.wait(0.08); shelf.open(); await run.wait(1.5)
    await run.expectSoon("opened again while it was still leaving, the form is there") { shelf.isOpen && run.control("Make Book") != nil }
    shelf.close(); await run.wait(0.8); shelf.open(); await run.until("the form is on its way") { shelf.door.shown != nil }; await run.wait(0.1); shelf.close()
    await run.expectSoon("closed while it was still coming, it is gone") { run.control("Make Book") == nil }
    await run.wait(1); await run.real("07-closed-again")
    // Bought from the menu, where nothing else was wanted.
    PretendCashier.owned = false; await shop.look(); shop.offer(); await shop.buy(); await run.wait(0.4)
    run.expect("then the panel itself says thank you", shop.isThanking && run.control("Done") != nil); run.shot("07-thank-you"); await run.dark(true); run.shot("07-thank-you-dark"); await run.dark(false)
    shop.close(); await run.wait(0.4); run.expect("and closes", !shop.isOpen)
}
#endif
