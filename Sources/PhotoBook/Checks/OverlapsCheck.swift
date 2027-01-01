#if CHECKS
import AppKit
import BookCore

/// ./check.sh Overlaps: in every view and panel, in a normal and in the smallest window, nothing to click lies over something else to click, and the bar of a
/// photo not over the photos of the tray. What a real pointer does to a button (`pointed`) no check can see: macOS tells SwiftUI about it past the app.
@MainActor func overlapsCheck(_ run: CheckRun) async {
    let model = run.model, stage = run.stage
    if model.year.month(7) == nil { model.fill(7) }
    await run.until("July is filled", within: 45) { model.fills.isEmpty }
    await run.settle()
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
    run.keepSmallPictures()
    guard let tools = stage.tools as? Tools, let spread = model.year.spreads.first(where: { $0.month == 7 && $0.left?.placed.isEmpty == false && $0.right?.placed.isEmpty == false }) else { return run.expect("a double page with photos", false) }
    let part = ProcessInfo.processInfo.environment["PB_PART"] ?? "Views"
    for (size, name) in [(CGSize(width: 1440, height: 900), "a"), (CGSize(width: Reading.shared.leastWidth, height: 560), "b-small")] {
        run.window?.setContentSize(size); await run.settle()
        if part == "Views" { for kind in [ViewKind.canvas, .flow, .live, .book] {
            stage.show(kind); await run.settle()
            if kind == .book { stage.view.point(to: CGPoint(x: 330, y: stage.size.height - 16)); await run.until("the controls of Book are back") { !stage.isQuiet } }
            await run.look("\(name)-\(kind.name)")
        } }
        if part == "Tools" {
        stage.show(.canvas); stage.fly(to: .spread(spread.id)); await run.settle(); await run.look("\(name)-near")
        let page = spread.right!
        stage.select(stage.scene.photos.first { $0.home.page == page.id }?.id, page: page.id)
        for (i, tab) in Tools.Tab.allCases.enumerated() { tools.show(tab); await run.settle(); await run.until("the small pictures are there") { tools.hasAllThumbs }; await run.look("\(name)-tab\(i)") }
        tools.startCrop(); await run.settle(); await run.look("\(name)-crop"); tools.endCrop(keep: false)
        stage.fly(to: .spread(model.year.spreads[0].id)); await run.settle(); tools.select(.front)
        for (i, tab) in Tools.Tab.allCases.enumerated() { tools.show(tab); await run.settle(); await run.look("\(name)-cover\(i)") }
        tools.show(nil); stage.fly(to: .all); await run.settle()
        }
        guard part == "Panels" else { continue }
        stage.desk.toggle(); await run.settle(); await run.wait(0.5); await run.look("\(name)-print"); stage.desk.close(); await run.wait(0.5)
        stage.shelf.toggle(); await run.wait(1.5); await run.look("\(name)-shelf"); stage.shelf.toggle(); await run.wait(0.5)
        stage.wish.ask(.month(7)); await run.until("the month is counted") { stage.wish.likely != nil }; await run.wait(0.5); await run.look("\(name)-wish"); stage.wish.close(); await run.wait(0.5)
    }
    run.expect("no problem came up", model.problem == nil)
}

extension CheckRun {
    private struct Control { let name: String, role: String, rect: CGRect }
    /// What can be clicked, in the stage's points.
    private func clickable() -> [Control] {
        guard let window, let content = window.contentView else { return [] }
        func value(_ element: NSObject, _ key: String) -> Any? { element.responds(to: Selector((key))) ? element.value(forKey: key) : nil }
        var found: [Control] = []
        func search(_ element: Any, _ depth: Int, in seen: CGRect) {
            guard depth < 40, let element = element as? NSObject, !(element is StageView), !(element is NSScroller) else { return }
            let role = (value(element, "accessibilityRole") as? String) ?? ""
            guard let frame = value(element, "accessibilityFrame") as? CGRect else { return }
            let rect = stage.view.convert(window.convertFromScreen(frame), from: nil), shown = rect.intersection(seen)
            if ["AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXSlider", "AXTextField"].contains(role), !shown.isNull, shown.width > 1, shown.height > 1 {
                found.append(Control(name: (value(element, "accessibilityLabel") as? String) ?? "?", role: role, rect: shown))
            }
            // What a list has scrolled away is not there.
            (value(element, "accessibilityChildren") as? [Any])?.forEach { search($0, depth + 1, in: role == "AXScrollArea" ? shown : seen) }
        }
        search(content, 0, in: stage.view.bounds)
        return found
    }
    fileprivate func look(_ place: String) async {
        shot(place)
        let all = clickable()
        var over: [String] = []
        for (i, a) in all.enumerated() {
            for b in all[..<i] {
                let c = a.rect.intersection(b.rect)
                if !c.isNull, c.width > 3, c.height > 3, a.rect != b.rect { over.append("\(a.role) “\(a.name)” \(a.rect.integral) and \(b.role) “\(b.name)” \(b.rect.integral)") }
            }
        }
        over.forEach { print("  ", $0) }
        expect("\(place): \(all.count) things to click, none over another", over.isEmpty && all.count > 3)
        if let tools = stage.tools as? Tools, case .photo(let photo)? = tools.subject, let first = control("Replace"), let last = control("Take off the Page") {
            let bar = first.union(last), loose = tools.looseUnder(photo)
            expect("\(place): the photo's bar is clear of \(loose.count) photos in the tray", !loose.contains { $0.intersects(bar) })
        }
    }
}
#endif
