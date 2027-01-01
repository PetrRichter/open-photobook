#if CHECKS
import AppKit
import BookCore

/// Someone's first time. Run with PB_DEMO=<folder> ./check.sh Intro, for a few photos, a full year, or none in an empty folder.
@MainActor func introCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage, view = stage.view, intro = stage.intro, library = model.library as! FolderLibrary
    /// Through the app, the way a hand's click arrives.
    func realKey(_ key: String, _ code: UInt16) {
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: run.window?.windowNumber ?? 0, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code) { NSApp.sendEvent(event) }
    }

    await run.dark(false)

    // Before macOS asks for anything.
    run.expect("the intro comes first, and nobody has asked for the photos", intro.scene == .first && model.access == nil)
    await run.until("the grey photos lie there") { view.hasScatter }
    await run.frames("the intro") { await run.wait(2.2) }
    run.shot("01-intro")
    await run.dark(true); run.shot("01-intro-dark"); await run.dark(false)
    run.window?.setContentSize(CGSize(width: 820, height: 560)); await run.wait(0.5); run.shot("02-intro-small")
    run.window?.setContentSize(CGSize(width: 1440, height: 900)); await run.wait(0.3)
    run.press("\u{1b}", code: 53)
    run.expect("Escape does not skip it", intro.scene == .first && model.access == nil)

    // No, then yes.
    library.isAllowed = false
    run.press("\r", code: 36); await run.wait(0.9)
    run.expect("the four views are explained, and still nobody has asked", intro.scene == .views && model.access == nil)
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))  // so that SwiftUI names its controls
    await run.expectSoon("the buttons say where the photos come from") { run.control("Use Apple Photos") != nil && run.control("Use a Folder Instead…") != nil }
    run.shot("02-views"); await run.dark(true); run.shot("02-views-dark"); await run.dark(false)
    run.window?.setContentSize(CGSize(width: 820, height: 560)); await run.wait(0.5); run.shot("02-views-small")
    run.window?.setContentSize(CGSize(width: 1440, height: 900)); await run.wait(0.3)
    run.press("\r", code: 36)
    await run.until("no access is explained") { intro.scene == .noAccess }
    await run.wait(0.8); run.expect("the grey photos stay", view.hasScatter); run.shot("03-no-access"); await run.dark(true); run.shot("03-no-access-dark"); await run.dark(false)
    library.isAllowed = true
    if (await library.albums()).isEmpty {
        await intro.lookAgain()
        await run.wait(0.8)
        run.expect("no photos are explained", intro.scene == .noPhotos)
        run.shot("04-no-photos"); await run.dark(true); run.shot("04-no-photos-dark"); await run.dark(false)
        return
    }
    // The photos stand as grey paper, then the colour comes from the middle.
    let start = CACurrentMediaTime()
    await run.frames("the opening") {
        await intro.lookAgain()
        await run.until("the opening begins") { view.isOpening }
        await run.until("the wave is drawn") { view.wave?.time ?? 9 > 0.03 }
        run.expect("the grey photos of the intro are now photos of the book, still at their old places", !view.hasScatter && view.comingOver.count == min(Scatter.tiles.count, view.standing.0 + view.standing.1) && view.comingOver.max() ?? 0 > 1.3)
        await run.until("the wave starts") { view.wave?.time ?? 9 > 0.5 }
        print("   \(view.arrivals) pictures are there as the wave starts")
        await run.until("the wave is half way") { view.wave?.time ?? 9 > 1 }
        run.expect("half way some have their colour and some are still grey", view.standing.1 > 0 && (view.standing.0 > 0 || view.hasPapers))
        await run.until("the opening is over") { !view.isOpening }
        print(String(format: "   over after %.1f s, late photos: %d", CACurrentMediaTime() - start, view.standing.0))
        await run.until("the late ones join") { view.standing.0 == 0 }
        print(String(format: "   all have their colour after %.1f s", CACurrentMediaTime() - start))
    }
    await run.settle()
    run.expect("all have their colour, the book is in sight", view.standing.0 == 0 && intro.scene == nil && stage.isHome)
    run.expect("it is remembered", Intro(stage).scene == nil)

    // The hint, unless there is no month to make pages of.
    if let month = model.loose.filter({ model.canFill($0.key) }).max(by: { $0.value.count < $1.value.count })?.key {
        if let hint = view.frame(ofPin: "hint") {
            let button = model.year.numbers.compactMap { view.frame(ofPin: "make \($0)") }.min { abs($0.midY - hint.minY) + abs($0.maxX - hint.maxX) < abs($1.midY - hint.minY) + abs($1.maxX - hint.maxX) }
            run.expect("the hint hangs under Make pages, in the window", button.map { hint.minY < $0.maxY + 12 && hint.minX < $0.midX && hint.maxX > $0.midX } == true && view.bounds.contains(hint))
        } else { run.expect("the hint is there", false) }
        run.shot("05-hint"); await run.dark(true); run.shot("05-hint-dark"); await run.dark(false)
        model.fill(month)
        await run.until("no hint while pages are made") { view.frame(ofPin: "hint") == nil }
        model.cancelFill(month)
        await run.until("the hint comes back when that is stopped", within: 2) { view.frame(ofPin: "hint") != nil }
        run.press("\u{1b}", code: 53); await run.wait(0.1)
        run.expect("Escape closes the hint, for good", view.frame(ofPin: "hint") == nil && UserDefaults.standard.bool(forKey: Intro.hinted))
    } else { run.expect("no hint without a Make pages", view.frame(ofPin: "hint") == nil) }

    // Again from the Help menu: the wave picture by picture, with all photos there.
    func again() async { intro.open(); await run.wait(2.4); run.press("\r", code: 36); run.press("\r", code: 36); await run.until("the opening plays again") { view.isOpening } }
    await again()
    for (i, time) in [0.02, 0.25, 0.45, 0.65, 0.85, 1.05, 1.3].enumerated() { await run.until("the wave runs") { view.wave?.time ?? 9 >= time }; run.shot("06-wave-\(i + 1)") }
    await run.dark(true); intro.open(); await run.wait(2.4); run.press("\u{1b}", code: 53)
    await run.until("Escape closes it when it is seen again") { view.isOpening }
    await run.until("the wave runs") { view.wave?.time ?? 9 >= 0.9 }; run.shot("06-wave-dark")
    realKey("x", 7)
    run.expect("any key ends the opening at once", !view.isOpening && view.standing.0 == 0 && view.comingOver.isEmpty)
    await run.dark(false)
    stage.isCalm = true; intro.open(); await run.wait(0.6); run.press("\r", code: 36); run.press("\r", code: 36); await run.wait(0.1)
    run.expect("less motion: no wave", !view.isOpening && view.standing.0 == 0)
    stage.isCalm = false; await run.settle(); run.shot("07-at-rest")
}
#endif
