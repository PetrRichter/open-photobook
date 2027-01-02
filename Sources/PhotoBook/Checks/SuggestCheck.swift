#if CHECKS
import AppKit
import BookCore

/// Run with ./check.sh Suggest: towns and suggestions in the side bar, tried on the page, kept and undone. With the real model where there is one;
/// the check never depends on what it answers.
@MainActor func suggestCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage
    if model.year.month(7) == nil { model.fill(7) }
    await run.until("July is filled", within: 40) { model.fills.isEmpty }
    await run.settle()
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))  // so that SwiftUI names its controls
    guard let tools = stage.tools as? Tools else { return run.expect("the tools are there", false) }
    run.keepSmallPictures()
    await run.dark(false)
    let suggester = tools.suggester, before = model.year
    run.expect("the towns are in the app", suggester.towns != nil)
    print("Apple's model is there: \(PageFacts.hasModel(for: appLanguage))")
    let spread = model.year.spreads.first { $0.month == 7 && $0.left!.placed.count > 2 && $0.right!.placed.count > 1 }!, left = spread.left!, right = spread.right!, title = Field.title(left.id)
    stage.show(.canvas); stage.fly(to: .spread(spread.id)); await run.settle()
    stage.select(nil, page: left.id); tools.show(.text); await run.settle(); tools.choose(.title)
    await run.until("the place is found", within: 5) { suggester.place != nil }; await run.wait(0.4); run.shot("1-title")

    // A title: thinking, offers, one tried on, others, one kept.
    var most = 0.0, last = CACurrentMediaTime()
    let watch = Task { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(4)); let now = CACurrentMediaTime(); most = max(most, now - last); last = now } }
    // The model's answer, or that there is no model, is held back until the sign was looked for: how long a thought takes says nothing about whether it shows.
    let write = suggester.write
    var isAsked = false, isHeld = true
    suggester.write = { facts in
        isAsked = true
        while isHeld, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
        return await write(facts)
    }
    await run.press(control: "Suggest"); await run.until("the model is asked", within: 20) { isAsked }; await run.wait(0.1); let slow = most
    await run.expectSoon("it shows that it thinks") { suggester.isThinking && run.control("Thinking…") != nil }
    run.expect("one idea is there at once", suggester.offers.count == 1)
    run.shot("2-thinking")
    isHeld = false; suggester.write = write
    let start = CACurrentMediaTime(); most = 0; last = start
    await run.until("there are offers", within: 20) { !suggester.isThinking }
    watch.cancel()
    print(String(format: "offers after %.1f s; the window waited %.0f ms at most", CACurrentMediaTime() - start, max(slow, most) * 1000))
    run.quick("the window never waits", max(slow, most) * 1000, under: 120)
    await run.wait(0.5); run.shot("3-offers"); print(suggester.offers)
    run.expect("there are three", suggester.offers.count == 3)
    guard let second = suggester.offers.dropFirst().first else { return }
    tools.hover(.words(title, second), true); await run.wait(0.12); run.shot("4-on-its-way"); await run.settle(); run.shot("4b-tried")
    run.expect("an offer is only tried on", model.year.isLike(before))
    tools.hover(.words(title, second), false); await run.settle()
    let first = suggester.offers
    await run.press(control: "More"); await run.until("there are others", within: 20) { !suggester.isThinking }; await run.wait(0.4); run.shot("5-more"); print(suggester.offers)
    run.expect("the first ones stay, and none comes twice", Array(suggester.offers.prefix(first.count)) == first && Set(suggester.offers).count == suggester.offers.count && suggester.offers.count > first.count)
    // To the end, with the line that says how there would be more. Apple's model has 29 ideas one time and more than 37 another.
    let ask = suggester.askMissing
    suggester.askMissing = { _ in .switchedOff }
    for _ in 0..<40 where !suggester.isAtEnd { await run.press(control: "More"); await run.until("it has thought", within: 20) { !suggester.isThinking }; await run.wait(0.3) }
    run.expect("the end is reached", suggester.isAtEnd); run.shot("5b-the-end"); print(suggester.offers)
    suggester.askMissing = ask
    if let one = suggester.offers.first {
        await run.press(control: one); await run.settle(); await run.wait(0.3); run.shot("6-kept")
        run.expect("a click keeps it", model.year.page(left.id)?.title == one && tools.isChosen(.words(title, one)))
        model.undo(); await run.settle(); run.expect("undone in one step", model.year.isLike(before))
    }
    await run.press(control: "Close Suggestions"); await run.wait(0.4); run.expect("closed", suggester.field == nil)
    await run.press(control: "Add Place"); await run.settle(); run.shot("7-place")
    run.expect("the town is at the end of the title", model.year.page(left.id)!.title.hasPrefix(left.title) && model.year.page(left.id)!.title.count > left.title.count)
    model.undo(); await run.settle()

    // A text, and the caption of the selected photo, while it is typed.
    tools.choose(.text); await run.wait(0.3); await run.press(control: "Suggest"); await run.until("offers for the text", within: 20) { suggester.field == .text(left.id) && !suggester.isThinking }; await run.wait(0.4); print(suggester.offers)
    if let words = suggester.offers.last { tools.hover(.words(.text(left.id), words), true); await run.settle(); run.shot("8-text"); tools.hover(.words(.text(left.id), words), false) }
    run.expect("offers for a text", !suggester.offers.isEmpty)
    tools.show(nil); await run.settle()
    let photo = right.placed[1], caption = Field.caption(right.id, photo.id)
    stage.select(stage.scene.photos.first { $0.photo.id == photo.id && $0.home == .page(right.id) }!.id, page: right.id); tools.show(.text); await run.settle()
    run.expect("the caption of the selected photo is meant", tools.field == caption)
    tools.type(caption); await run.settle()
    await run.press(control: "Suggest"); await run.until("offers for the caption", within: 20) { suggester.field == caption && !suggester.isThinking }; await run.wait(0.4); print(suggester.offers); run.shot("9-caption")
    if let words = suggester.offers.last {
        tools.hover(.words(caption, words), true); await run.settle(); run.shot("10-caption-tried"); tools.hover(.words(caption, words), false)
        await run.press(control: words); await run.settle(); await run.wait(0.3); run.shot("11-caption-kept")
        run.expect("the caption is kept while it is typed", model.year.page(right.id)?.placed.first { $0.id == photo.id }?.caption == words && tools.typing == caption)
        await run.dark(true); run.shot("12-dark"); await run.dark(false)
    }
    // Another page: what was thought about this one is gone.
    await run.press(control: "More"); tools.endTyping(); stage.select(nil, page: left.id); await run.wait(0.3)
    run.expect("another page stops it", suggester.field == nil)
    await run.wait(2); run.expect("and nothing comes later", suggester.offers.isEmpty)
    while !model.year.isLike(before), model.canUndo { model.undo() }
    await run.settle()

    // The cover, in a small window.
    run.window?.setContentSize(CGSize(width: 900, height: 600)); await run.settle()
    stage.fly(to: .spread(model.year.spreads[0].id)); await run.settle(); tools.select(.front); tools.choose(.subtitle); if tools.open != .text { tools.show(.text) }; await run.settle()
    await run.press(control: "Suggest"); await run.until("offers for the cover", within: 20) { suggester.field == .subtitle && !suggester.isThinking }; await run.wait(0.4); run.shot("13-small-cover"); print(suggester.offers)
    stage.fly(to: .spread(spread.id)); await run.settle(); stage.select(nil, page: right.id); tools.choose(.captions); await run.settle()
    await run.press(control: "Suggest"); await run.until("offers in a small window", within: 20) { suggester.field?.part == .captions && !suggester.isThinking }; await run.wait(0.4); run.shot("14-small-captions")
    Reading.shared.isLarge = true; tools.choose(.title); await run.settle(); await run.press(control: "Suggest"); await run.until("offers in large letters", within: 20) { suggester.field?.part == .title && !suggester.isThinking }; await run.wait(0.4); run.shot("15-large")
    tools.hover(.words(.title(right.id), suggester.offers.last ?? ""), true); await run.settle(); await run.dark(true); run.shot("16-large-dark"); await run.dark(false); tools.hover(.words(.title(right.id), suggester.offers.last ?? ""), false); Reading.shared.isLarge = false
    run.expect("the book is as before", model.year.isLike(before))
    run.expect("no problem came up", model.problem == nil)
}
#endif
